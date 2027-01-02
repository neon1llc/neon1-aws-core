// account/drift/index.mjs - Once a day, compares what AWS has now with what each product's last production apply left, and emails what is new.
//
// It runs inside AWS because a state file and a function's settings hold secrets, and a check needs both. Nothing outside AWS can start it with
// other instructions or take its role: it ignores its event, and its code changes only with this stack, by hand. It writes nothing but
// its own memory, its log, and the email, which name resources and settings and never a value.
//
// For each product it takes the state file, leaves out what it doesn't need to read back (SKIPPED), and has Terraform refresh the rest
// with ./reader, which holds no resources. What differs is told once, and again only if it goes further, or is put right and comes
// back. A product that can't be read is told on the second run in a row, and weekly while that lasts.

import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { chmodSync, cpSync, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { inflateRawSync } from "node:zlib";
import { GetObjectCommand, ListObjectsV2Command, PutObjectCommand, S3Client } from "@aws-sdk/client-s3";
import { PublishCommand, SNSClient } from "@aws-sdk/client-sns";
import { DescribeParametersCommand, SSMClient } from "@aws-sdk/client-ssm";

// Terraform's own checksum for this version, from its release page. The provider's are in reader/.terraform.lock.hcl
const TERRAFORM = { version: "1.16.0", sha256: "41d05b927aa174f15d1228c4eba832a323b716c68b415ef5a00179f46cc602d3" };

const { STATE_BUCKET, MEMORY_KEY, TOPIC_ARN, ACCOUNT_ID } = process.env;
const PRODUCTS = (process.env.PRODUCTS ?? "").split(",").filter(Boolean);
const WORK = "/tmp/drift";
// A run's time left, less what the email and the memory need. One slow product must not cost the others their reading
let left = () => 180_000;

const s3 = new S3Client({});
const sns = new SNSClient({});
const ssm = new SSMClient({});

// Never handed to Terraform. A stored secret is watched by its version, which AWS tells without its value (parameterDifferences), and a
// change to Google's sign-in is emailed as it happens (../records_keeper.tf)
const SKIPPED = ["aws_cognito_identity_provider", "aws_ssm_parameter"];

// Settings AWS changes by itself, or that only repeat another one. tags is in tags_all, which also counts the default tags
const ALWAYS_MOVING = {
  "*": ["tags"],
  aws_apigatewayv2_stage: ["deployment_id"],
  aws_cloudfront_distribution: ["etag", "in_progress_validation_batches", "last_modified_time", "status"],
  aws_cognito_user_pool: ["custom_domain", "domain", "estimated_number_of_users", "last_modified_date"],
  aws_iam_policy: ["attachment_count"],
  aws_lambda_event_source_mapping: ["last_modified", "last_processing_result"],
  aws_lambda_function: ["last_modified", "qualified_arn", "qualified_invoke_arn", "version"],
};

// What a product's own code tells Terraform to leave alone (its ignore_changes): 1NEON ships five functions' code outside Terraform, and
// its Stripe and Turnstile keys are set by hand
const LEFT_ALONE = [
  { stack: "1neon/prod", address: /aws_lambda_function\.(after_report|api|erased|trigger|worker)\b/, fields: ["code_sha256", "filename", "source_code_hash", "source_code_size"] },
  { stack: "1neon/prod", address: /aws_ssm_parameter\.(stripe_key|stripe_webhook|turnstile_secret)\b/, fields: ["version"] },
  { stack: "1neon/prod", address: /aws_pinpointsmsvoicev2_phone_number\./, fields: ["registration_id"] },
  { stack: "*", address: /aws_sesv2_configuration_set\./, fields: ["delivery_options"] },
];

// Settings a bucket or topic repeats from a resource of their own. They count only when the stack has no such resource, so a rule added
// by hand still shows
const REPEATS = {
  aws_s3_bucket: {
    cors_rule: "aws_s3_bucket_cors_configuration",
    lifecycle_rule: "aws_s3_bucket_lifecycle_configuration",
    object_lock_configuration: "aws_s3_bucket_object_lock_configuration",
    policy: "aws_s3_bucket_policy",
    server_side_encryption_configuration: "aws_s3_bucket_server_side_encryption_configuration",
    versioning: "aws_s3_bucket_versioning",
  },
  aws_sns_topic: { policy: "aws_sns_topic_policy" },
};

const isEmpty = (value) => value === undefined || value === null || value === "" || (typeof value === "object" && Object.keys(value).length === 0);

// Lists where the order decides what happens. AWS returns most others in any order
const ORDERED = ["ordered_cache_behavior"];

/**
 * One spelling for values that mean the same: key order, empty values, JSON text, and list order, unless `ordered`. In JSON text that
 * isn't a policy, such as a state machine's steps, order counts
 */
function plain(value, ordered = false) {
  if (typeof value === "string" && /^\s*[[{]/.test(value)) {
    try {
      const parsed = JSON.parse(value);
      return plain(parsed, !parsed.Statement);
    } catch {
      return value;
    }
  }
  if (Array.isArray(value)) {
    const list = value.map((one) => plain(one, ordered));
    return ordered ? list : list.sort((a, b) => (JSON.stringify(a) < JSON.stringify(b) ? -1 : 1));
  }
  if (value && typeof value === "object") {
    return Object.fromEntries(Object.keys(value).sort().filter((key) => !isEmpty(value[key])).map((key) => [key, plain(value[key], ordered)]));
  }
  return value;
}

/** A setting as text. In an ordered list only the order of its own entries counts */
function text(value, field) {
  if (isEmpty(value)) return "";
  return JSON.stringify(ORDERED.includes(field) ? value.map((one) => plain(one)) : plain(value));
}

/** A short stand-in for a value, so the memory can tell one change from the next without holding either */
const mark = (value, field) => createHash("sha256").update(text(value, field)).digest("hex").slice(0, 10);

/** Every resource in a stack, from the plan's refreshed state */
function resources(module) {
  return [...(module?.resources ?? []), ...(module?.child_modules ?? []).flatMap(resources)].filter((one) => one.mode === "managed");
}

/** A role's policies that the stack doesn't hold itself: what somebody attached by hand */
function strangers(field, list, role, all) {
  const own = all.filter((one) => one.values.role === role);
  const names = own.filter((one) => one.type === "aws_iam_role_policy").map((one) => one.values.name);
  const arns = own.filter((one) => one.type === "aws_iam_role_policy_attachment").map((one) => one.values.policy_arn);
  return (list ?? []).filter((one) => (field === "inline_policy" ? !isEmpty(one) && !names.includes(one.name) : !arns.includes(one)));
}

/**
 * What differs in one stack: each address with "gone", or its changed settings and a short mark of each new value
 * @param {string} stack @param {object} plan `terraform show -json` of its refresh-only plan
 */
export function differences(stack, plan) {
  const all = resources(plan.prior_state?.values?.root_module);
  const found = {};
  for (const { address, type, change } of plan.resource_drift ?? []) {
    if (change.actions.includes("delete")) {
      found[address] = { gone: "yes" };
      continue;
    }
    const before = change.before ?? {};
    const after = change.after ?? {};
    const skip = new Set([
      ...ALWAYS_MOVING["*"],
      ...(ALWAYS_MOVING[type] ?? []),
      ...LEFT_ALONE.filter((one) => ["*", stack].includes(one.stack) && one.address.test(address)).flatMap((one) => one.fields),
      ...Object.entries(REPEATS[type] ?? {}).filter(([, owner]) => all.some((one) => one.type === owner && [after.id, after.arn].includes(one.values.bucket ?? one.values.arn))).map(([field]) => field),
    ]);
    const marks = {};
    for (const field of Object.keys({ ...before, ...after })) {
      if (skip.has(field)) continue;
      let [was, is] = [before[field], after[field]];
      if (type === "aws_iam_role" && ["inline_policy", "managed_policy_arns"].includes(field)) {
        [was, is] = [was, is].map((list) => strangers(field, list, after.name, all));
      }
      // A setting a newer provider has just learned to read starts as null and arrives as off
      if (text(was, field) === text(is, field) || (isEmpty(was) && (is === false || is === 0))) continue;
      marks[field] = mark(is, field);
    }
    if (Object.keys(marks).length) found[address] = marks;
  }
  return found;
}

/** The part of `found` that the last run didn't have */
function unseen(found, last = {}) {
  return Object.fromEntries(Object.entries(found).filter(([address, marks]) => Object.entries(marks).some(([field, mark]) => last[address]?.[field] !== mark)));
}

/**
 * Settles one run against the last: what to tell, and what to remember
 * @param {Record<string, {failed: number, found: object}>} last @param {Record<string, {found?: object, error?: string}>} now
 */
export function settle(last, now) {
  const memory = {};
  const tell = [];
  for (const [stack, { found, error }] of Object.entries(now)) {
    const before = last[stack] ?? { failed: 0, found: {} };
    if (error) {
      memory[stack] = { failed: before.failed + 1, found: before.found };
      if (memory[stack].failed % 7 === 2) tell.push({ stack, error });
      continue;
    }
    memory[stack] = { failed: 0, found };
    const fresh = unseen(found, before.found);
    if (Object.keys(fresh).length) tell.push({ stack, found: fresh });
  }
  return { memory, tell };
}

// A product's deploy role can write its own state, so what a state names is kept to one short line each, and to so many lines
const clean = (words) => words.replace(/[^\x20-\x7e]+/g, " ").slice(0, 200);
const MOST_LINES = 40;

const line = ([address, marks]) => `- ${clean(address)}: ${marks.gone ? "gone from AWS" : `changed (${Object.keys(marks).join(", ")})`}`;

/** The email: each product with something new, and what to do about it */
export function email(tell) {
  const out = ["AWS no longer matches what the last production apply left. Each of these is told once."];
  for (const { stack, found, error } of tell) {
    const lines = error ? [`- can't be read, two days in a row or more: ${clean(error)}`] : Object.entries(found).map(line);
    out.push("", stack, ...lines.slice(0, MOST_LINES));
    if (lines.length > MOST_LINES) out.push(`- and ${lines.length - MOST_LINES} more, all in the log /aws/lambda/neon1-drift`);
  }
  out.push("", "If you made the change by hand, put it in the code or apply the product's stack to undo it. If nobody did, follow the incident response plan before changing anything.");
  return out.join("\n");
}

/** A state file cut down to what Terraform should read back: AWS resources, less SKIPPED, and no outputs */
export function scrub(state) {
  const kept = (state.resources ?? []).filter((one) => one.mode === "managed" && one.provider.includes('registry.terraform.io/hashicorp/aws"') && !SKIPPED.includes(one.type));
  return { ...state, outputs: {}, check_results: null, resources: kept };
}

/**
 * Stored parameters whose version or type isn't the one the last apply left, asked for without their values. One deleted and made again
 * starts over at version 1, so one written after the last apply saved its state (`saved`) counts as changed too
 */
async function parameterDifferences(stack, state, saved) {
  const held = (state.resources ?? []).filter((one) => one.mode === "managed" && one.type === "aws_ssm_parameter").flatMap((one) => one.instances.map(({ index_key: key, attributes }) => ({
    address: [one.module, one.type, one.name].filter(Boolean).join(".") + (key === undefined ? "" : `[${JSON.stringify(key)}]`), ...attributes,
  })));
  const live = new Map();
  for (let at = 0; at < held.length; at += 50) {
    let NextToken;
    do {
      const page = await ssm.send(new DescribeParametersCommand({ ParameterFilters: [{ Key: "Name", Option: "Equals", Values: held.slice(at, at + 50).map((one) => one.name) }], NextToken }));
      for (const one of page.Parameters ?? []) live.set(one.Name, one);
      NextToken = page.NextToken;
    } while (NextToken);
  }
  const found = {};
  for (const { address, name, version, type } of held) {
    const now = live.get(name);
    if (!now) {
      found[address] = { gone: "yes" };
      continue;
    }
    const alone = LEFT_ALONE.filter((one) => ["*", stack].includes(one.stack) && one.address.test(address)).flatMap((one) => one.fields);
    const marks = {};
    // S3 tells the time in whole seconds
    const later = saved && now.LastModifiedDate - saved >= 1000;
    if ((now.Version !== version || later) && !alone.includes("version")) marks.version = mark(`${now.Version} ${later ? now.LastModifiedDate.toISOString() : ""}`);
    if (now.Type !== type) marks.type = mark(now.Type);
    if (Object.keys(marks).length) found[address] = marks;
  }
  return found;
}

/** The one file in Terraform's download */
function unzip(zip) {
  const end = zip.lastIndexOf(Buffer.from("PK\x05\x06", "latin1"));
  let at = zip.readUInt32LE(end + 16);
  for (let left = zip.readUInt16LE(end + 10); left > 0; left--) {
    const [size, name, extra, comment] = [zip.readUInt32LE(at + 20), zip.readUInt16LE(at + 28), zip.readUInt16LE(at + 30), zip.readUInt16LE(at + 32)];
    if (zip.toString("utf8", at + 46, at + 46 + name) === "terraform") {
      const local = zip.readUInt32LE(at + 42);
      const start = local + 30 + zip.readUInt16LE(local + 26) + zip.readUInt16LE(local + 28);
      return inflateRawSync(zip.subarray(start, start + size));
    }
    at += 46 + name + extra + comment;
  }
  throw new Error("Terraform's download has no terraform in it");
}

/** Terraform and the provider, both held to a checksum kept here. Nothing of a product's is on disk yet */
async function install() {
  rmSync(WORK, { recursive: true, force: true });
  mkdirSync(WORK, { recursive: true });
  const { version, sha256 } = TERRAFORM;
  const answer = await fetch(`https://releases.hashicorp.com/terraform/${version}/terraform_${version}_linux_amd64.zip`, { signal: AbortSignal.timeout(60_000) });
  const zip = Buffer.from(await answer.arrayBuffer());
  if (createHash("sha256").update(zip).digest("hex") !== sha256) throw new Error("Terraform's download doesn't match its checksum");
  writeFileSync(join(WORK, "terraform"), unzip(zip));
  chmodSync(join(WORK, "terraform"), 0o755);
  cpSync(fileURLToPath(new URL("./reader", import.meta.url)), join(WORK, "reader"), { recursive: true });
  terraform("init", "-input=false", "-no-color", "-lockfile=readonly");
}

/** Runs Terraform with only what it needs from this function's settings */
function terraform(...list) {
  const passed = ["AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY", "AWS_SESSION_TOKEN", "AWS_REGION"];
  const env = { ...Object.fromEntries(passed.filter((name) => process.env[name]).map((name) => [name, process.env[name]])), HOME: WORK, PATH: "/usr/bin:/bin", CHECKPOINT_DISABLE: "1", TF_IN_AUTOMATION: "1", TF_VAR_expected_account_id: ACCOUNT_ID };
  return execFileSync(join(WORK, "terraform"), [`-chdir=${join(WORK, "reader")}`, ...list], { env, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"], maxBuffer: 2 ** 28, timeout: Math.min(180_000, Math.max(1, left())), killSignal: "SIGKILL" });
}

/** A state file's stamp, and whether an apply holds it now. Listing shows both without opening it */
async function stamp(stack) {
  const key = `${stack}/terraform.tfstate`;
  const { Contents = [] } = await s3.send(new ListObjectsV2Command({ Bucket: STATE_BUCKET, Prefix: key }));
  const state = Contents.find((one) => one.Key === key);
  return { tag: state?.ETag, saved: state?.LastModified, held: Contents.some((one) => one.Key === `${key}.tflock`) };
}

const fetched = async (Key) => (await s3.send(new GetObjectCommand({ Bucket: STATE_BUCKET, Key }))).Body.transformToString();

/** Reads one product. Only Terraform's error titles leave here: the rest of its output can hold values */
async function read(stack, again = true) {
  const files = { state: join(WORK, "state"), plan: join(WORK, "plan") };
  try {
    const before = await stamp(stack);
    if (before.held) return { error: "an apply holds its state" };
    const state = JSON.parse(await fetched(`${stack}/terraform.tfstate`));
    const kept = scrub(state);
    if (!kept.resources.length) return { error: "its state lists nothing" };
    writeFileSync(files.state, JSON.stringify(kept));
    terraform("plan", "-refresh-only", "-lock=false", "-input=false", "-no-color", `-state=${files.state}`, `-out=${files.plan}`);
    const found = { ...differences(stack, JSON.parse(terraform("show", "-json", files.plan))), ...(await parameterDifferences(stack, state, before.saved)) };
    // An apply changes AWS a moment before it saves its state, so one that ran meanwhile makes this reading worthless
    const after = await stamp(stack);
    if (after.tag !== before.tag || after.held) return again ? await read(stack, false) : { error: "applies kept changing it" };
    return { found };
  } catch (failure) {
    const titles = String(failure.stderr ?? "").match(/Error: .*/g);
    return { error: titles ? [...new Set(titles)].slice(0, 3).join("; ").slice(0, 300) : `${failure.name ?? "Error"} while reading it` };
  } finally {
    for (const file of Object.values(files)) rmSync(file, { force: true });
  }
}

/** What the last run saw. Only a missing file means there was none: any other fault stops the run, so nothing is told twice */
async function remembered() {
  try {
    return JSON.parse(await fetched(MEMORY_KEY));
  } catch (failure) {
    if (failure.name === "NoSuchKey") return {};
    throw failure;
  }
}

export async function handler(_event, context) {
  left = () => (context?.getRemainingTimeInMillis?.() ?? 210_000) - 30_000;
  try {
    const last = await remembered();
    await install();
    const now = {};
    for (const product of PRODUCTS) now[`${product}/prod`] = left() > 0 ? await read(`${product}/prod`) : { error: "no time was left to read it" };
    const { memory, tell } = settle(last, now);
    for (const [stack, { found, error }] of Object.entries(now)) console.log(JSON.stringify({ stack, differs: found && Object.entries(found).map(line), error }));
    // The email goes first: if keeping the memory then fails, a change is told twice, and never not at all
    if (tell.length) await sns.send(new PublishCommand({ TopicArn: TOPIC_ARN, Subject: "neon1: AWS differs from the code", Message: email(tell) }));
    await s3.send(new PutObjectCommand({ Bucket: STATE_BUCKET, Key: MEMORY_KEY, Body: JSON.stringify(memory), ContentType: "application/json" }));
    return { told: tell.length };
  } finally {
    rmSync(WORK, { recursive: true, force: true });
  }
}
