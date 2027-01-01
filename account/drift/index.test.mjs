// account/drift/index.test.mjs - The daily check tells a change once, stays quiet about what AWS or a deploy moves by itself, and never shows or
// keeps a value. AWS and Terraform are stand-ins here.
// Usage: node --test account/drift/index.test.mjs
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { registerHooks } from "node:module";
import { test } from "node:test";

// Every @aws-sdk package becomes one whose clients call `aws(command, input)`, and Terraform becomes `terraform(arguments, settings)`
const NAMES = {
  "@aws-sdk/client-s3": ["S3Client", "GetObjectCommand", "ListObjectsV2Command", "PutObjectCommand"],
  "@aws-sdk/client-sns": ["SNSClient", "PublishCommand"],
  "@aws-sdk/client-ssm": ["SSMClient", "DescribeParametersCommand"],
};
const code = (names) => names.map((name) => `export class ${name} { constructor(input) { this.input = input; } send(c) { return globalThis.aws(c.constructor.name, c.input); } }`).join("\n");
const SUMS = { "node:child_process": "export const execFileSync = (file, list, options) => globalThis.terraform(list, options);" };
registerHooks({ resolve: (name, context, next) => NAMES[name] || SUMS[name] ? { url: `data:text/javascript,${encodeURIComponent(SUMS[name] ?? code(NAMES[name]))}`, shortCircuit: true } : next(name, context) });

Object.assign(process.env, { STATE_BUCKET: "states", MEMORY_KEY: "drift/memory.json", TOPIC_ARN: "topic", ACCOUNT_ID: "123456789012", PRODUCTS: "1neon,bright", ORIGIN_KEY: "not-for-terraform" });
const { differences, email, handler, scrub, settle } = await import("./index.mjs");

const drift = (address, before, after, more = {}) => ({ address, type: address.split(".").at(-2), change: { actions: [after ? "update" : "delete"], before, after, ...more } });
const plan = (list, held = []) => ({
  resource_drift: list,
  prior_state: { values: { root_module: { child_modules: [{ resources: [{ mode: "managed", type: "aws_sns_topic", values: {} }, ...held] }] } } },
});
const held = (type, values) => ({ mode: "managed", type, values });
const policy = (action) => JSON.stringify({ Version: "2012-10-17", Statement: [{ Action: action, Effect: "Allow", Resource: "*" }] });

test("a changed setting and a deleted resource are found, by name and never by value", () => {
  const found = differences("bright/prod", plan([
    drift("module.api.aws_iam_role_policy.api", { policy: policy("s3:GetObject") }, { policy: policy("*") }),
    drift("module.api.aws_dynamodb_table.main", { name: "bright-prod" }, null),
  ]));
  assert.deepEqual(Object.keys(found["module.api.aws_iam_role_policy.api"]), ["policy"]);
  assert.deepEqual(found["module.api.aws_dynamodb_table.main"], { gone: "yes" });
  const page = email([{ stack: "bright/prod", found }]);
  assert.match(page, /aws_iam_role_policy\.api: changed \(policy\)/);
  assert.match(page, /aws_dynamodb_table\.main: gone from AWS/);
  assert.doesNotMatch(page, /Statement|s3:GetObject/);
});

test("the same setting spelled another way is no difference", () => {
  const same = { Version: "2012-10-17", Statement: [{ Resource: "*", Effect: "Allow", Action: ["b", "a"] }] };
  const other = { Statement: [{ Action: ["a", "b"], Effect: "Allow", Resource: "*", Condition: {} }], Version: "2012-10-17" };
  assert.deepEqual(differences("bright/prod", plan([
    drift("aws_sns_topic.a", { tags: null, tags_all: null, policy: JSON.stringify(same), new_setting: null }, { tags: { Project: "x" }, tags_all: {}, policy: JSON.stringify(other), new_setting: false }),
  ])), {});
});

test("a switch turned off is a difference, and so is a tag", () => {
  const found = differences("bright/prod", plan([drift("aws_dynamodb_table.a", { deletion_protection_enabled: true, tags_all: { Project: "bright" } }, { deletion_protection_enabled: false, tags_all: {} })]));
  assert.deepEqual(Object.keys(found["aws_dynamodb_table.a"]).sort(), ["deletion_protection_enabled", "tags_all"]);
});

test("a policy added to a role by hand shows, and the stack's own ones don't", () => {
  const role = "module.api.aws_iam_role.api";
  const own = held("aws_iam_role_policy", { role: "bright-prod-api", name: "own" });
  const list = (...names) => ({ name: "bright-prod-api", inline_policy: names.map((name) => ({ name, policy: "{}" })) });
  assert.deepEqual(differences("bright/prod", plan([drift(role, list(), list("own"))], [own])), {});
  assert.deepEqual(Object.keys(differences("bright/prod", plan([drift(role, list(), list("own", "added"))], [own]))[role]), ["inline_policy"]);
  const attached = drift(role, { name: "bright-prod-api", managed_policy_arns: [] }, { name: "bright-prod-api", managed_policy_arns: ["arn:aws:iam::aws:policy/AdministratorAccess"] });
  assert.deepEqual(Object.keys(differences("bright/prod", plan([attached]))[role]), ["managed_policy_arns"]);
});

test("a bucket's repeated settings count only when the stack has no resource for them", () => {
  const rule = drift("aws_s3_bucket.a", { id: "a", cors_rule: [] }, { id: "a", cors_rule: [{ allowed_origins: ["*"] }] });
  assert.deepEqual(differences("bright/prod", plan([rule], [held("aws_s3_bucket_cors_configuration", { bucket: "a" })])), {});
  assert.deepEqual(Object.keys(differences("bright/prod", plan([rule], [held("aws_s3_bucket_cors_configuration", { bucket: "b" })]))["aws_s3_bucket.a"]), ["cors_rule"]);
});

test("1NEON's own code releases are left alone, and the same change elsewhere isn't", () => {
  const code = drift("module.api.aws_lambda_function.api", { code_sha256: "a", last_modified: "1" }, { code_sha256: "b", last_modified: "2" });
  assert.deepEqual(differences("1neon/prod", plan([code])), {});
  for (const name of ["after_report", "erased", "trigger", "worker"]) {
    assert.deepEqual(differences("1neon/prod", plan([drift(`module.api.aws_lambda_function.${name}`, { code_sha256: "a" }, { code_sha256: "b" })])), {}, name);
  }
  assert.deepEqual(Object.keys(differences("bright/prod", plan([code]))["module.api.aws_lambda_function.api"]), ["code_sha256"]);
  const audit = drift("module.audit_copy.aws_lambda_function.fn", { code_sha256: "a" }, { code_sha256: "b" });
  assert.deepEqual(Object.keys(differences("1neon/prod", plan([audit]))["module.audit_copy.aws_lambda_function.fn"]), ["code_sha256"], "Terraform ships this one's code");
});

test("a new order counts only where it decides something", () => {
  const found = (type, before, after) => Object.keys(differences("neon1-admin/prod", plan([drift(`${type}.a`, before, after)])));
  const [first, second] = [{ path_pattern: "/a", methods: ["GET", "PUT"] }, { path_pattern: "/b", methods: ["GET"] }];
  assert.equal(found("aws_cloudfront_distribution", { ordered_cache_behavior: [first, second] }, { ordered_cache_behavior: [second, first] }).length, 1);
  assert.equal(found("aws_cloudfront_distribution", { ordered_cache_behavior: [first, second] }, { ordered_cache_behavior: [{ ...first, methods: ["PUT", "GET"] }, second] }).length, 0);
  assert.equal(found("aws_sfn_state_machine", { definition: '{"Choices":[1,2]}' }, { definition: '{"Choices":[2,1]}' }).length, 1);
  assert.equal(found("aws_sns_topic_subscription", { list: ["a", "b"] }, { list: ["b", "a"] }).length, 0);
});

test("a state can't fill the email, or write its own words into it", () => {
  const found = Object.fromEntries(Array.from({ length: 200 }, (_, at) => [`aws_ssm_parameter.${at}${"x".repeat(2000)}`, { gone: "yes" }]));
  const page = email(["a", "b", "c", "d", "e", "f", "g"].map((stack) => ({ stack, found })));
  assert.ok(page.length < 100_000, "SNS takes 256 KB");
  assert.match(page, /and 160 more/);
  assert.doesNotMatch(email([{ stack: "a", found: { "aws_ssm_parameter.x\n\nCall this number\u2028now": { gone: "yes" } } }]), /^Call|\u2028/m);
});

test("a difference is told once, again when it goes further or comes back, and not when it goes away", () => {
  const days = [{ a: { x: "1" } }, { a: { x: "1" } }, { a: { x: "1", y: "1" } }, { a: { x: "1" } }, { a: { x: "2" } }, {}, { a: { x: "2" } }];
  let memory = {};
  const told = days.map((found) => {
    const day = settle(memory, { s: { found } });
    memory = day.memory;
    return day.tell.length;
  });
  assert.deepEqual(told, [1, 0, 1, 0, 1, 0, 1]);
});

test("a stack that can't be read is told on its second day, then weekly, and forgets nothing", () => {
  let memory = settle({}, { s: { found: { a: { x: "1" } } } }).memory;
  const told = Array.from({ length: 16 }).map(() => {
    const day = settle(memory, { s: { error: "no" } });
    memory = day.memory;
    return day.tell.length;
  });
  assert.deepEqual(told.flatMap((count, at) => (count ? [at + 1] : [])), [2, 9, 16]);
  assert.deepEqual(settle(memory, { s: { found: { a: { x: "1" } } } }).tell, []);
});


const SECRET = "a-stored-secret-value";
const resource = (type, name, attributes, more = {}) => ({ mode: "managed", type, name, provider: 'provider["registry.terraform.io/hashicorp/aws"]', instances: [{ attributes }], ...more });
const STATE = {
  version: 4,
  outputs: { key: { value: SECRET } },
  resources: [
    resource("aws_sns_topic", "alerts", { name: "alerts" }),
    resource("aws_ssm_parameter", "origin_secret", { name: "/bright/prod/origin_secret", version: 1, type: "SecureString", value: SECRET }, { module: "module.api" }),
    resource("aws_ssm_parameter", "stripe_key", { name: "/1neon/prod/stripe/secret-key", version: 1, type: "SecureString", value: SECRET }),
    resource("aws_cognito_identity_provider", "google", { provider_details: { client_secret: SECRET } }),
    resource("random_password", "origin", { result: SECRET }, { provider: 'provider["registry.terraform.io/hashicorp/random"]' }),
    resource("aws_ssm_parameter", "google", { value: SECRET }, { mode: "data" }),
  ],
};

test("Terraform is given no stored parameter, password, sign-in secret, or output", () => {
  const kept = scrub(STATE);
  assert.deepEqual(kept.resources.map((one) => one.type), ["aws_sns_topic"]);
  assert.doesNotMatch(JSON.stringify(kept), new RegExp(SECRET));
});

/** A zip of one stored-and-deflated file named terraform, with the checksum the check expects of it */
async function download() {
  const { deflateRawSync } = await import("node:zlib");
  const [name, data] = [Buffer.from("terraform"), deflateRawSync(Buffer.from("a program"))];
  const local = Buffer.alloc(30);
  local.writeUInt32LE(0x04034b50, 0);
  local.writeUInt16LE(name.length, 26);
  const entry = Buffer.alloc(46);
  entry.writeUInt32LE(0x02014b50, 0);
  entry.writeUInt32LE(data.length, 20);
  entry.writeUInt16LE(name.length, 28);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(1, 10);
  end.writeUInt32LE(local.length + name.length + data.length, 16);
  return Buffer.concat([local, name, data, entry, name, end]);
}

/** One day's run. `world` says what AWS answers, and keeps the memory and the emails from day to day */
async function day(world, more = {}) {
  Object.assign(world, { memory: world.memory, emails: world.emails ?? [], calls: [], order: [], versions: {}, stamps: ["one"], held: false, drift: [], ...more });
  const zip = await download();
  globalThis.fetch = async () => ({ arrayBuffer: async () => zip });
  // The stand-in download can't have Terraform's real checksum, so the comparison sees the real one for it
  const real = /sha256: "([0-9a-f]{64})"/.exec(readFileSync(new URL("./index.mjs", import.meta.url), "utf8"))[1];
  const Hash = Object.getPrototypeOf(createHash("sha256"));
  const { update } = Hash;
  Hash.update = function (data, ...rest) {
    const same = Buffer.isBuffer(data) && data.equals(zip) && !world.badDownload;
    update.call(this, data, ...rest);
    if (same) this.digest = () => real;
    return this;
  };
  globalThis.terraform = (list, options) => {
    world.calls.push({ list, env: options.env });
    if (world.fails && list.includes("plan")) throw Object.assign(new Error("no"), { stderr: `Error: AccessDenied\n${SECRET}` });
    return list.includes("show") ? JSON.stringify(plan(world.drift)) : "";
  };
  let listed = 0;
  globalThis.aws = async (command, input) => {
    if (command === "PublishCommand") { world.order.push("email"); world.emails.push(input.Message); return {}; }
    if (command === "PutObjectCommand") { world.order.push("memory"); assert.equal(input.Key, "drift/memory.json"); world.memory = input.Body; return {}; }
    if (command === "ListObjectsV2Command") return { Contents: [{ Key: input.Prefix, ETag: world.stamps[Math.min(listed++, world.stamps.length - 1)], LastModified: new Date("2026-12-02") }, ...(world.held ? [{ Key: `${input.Prefix}.tflock` }] : [])] };
    if (command === "DescribeParametersCommand") return { Parameters: input.ParameterFilters[0].Values.map((Name) => ({ Name, Version: world.versions[Name] ?? 1, Type: "SecureString", LastModifiedDate: new Date(world.written?.[Name] ?? "2026-12-01") })) };
    assert.equal(command, "GetObjectCommand", "nothing else is asked of AWS");
    if (input.Key !== "drift/memory.json") return { Body: { transformToString: async () => JSON.stringify(STATE) } };
    if (world.memoryFault) throw Object.assign(new Error("no"), { name: "AccessDenied" });
    if (!world.memory) throw Object.assign(new Error("no"), { name: "NoSuchKey" });
    return { Body: { transformToString: async () => world.memory } };
  };
  try {
    return await handler({ PRODUCTS: "other", buildspec: "anything" }, world.left === undefined ? undefined : { getRemainingTimeInMillis: () => world.left });
  } finally {
    Hash.update = update;
  }
}

const opened = [drift("aws_s3_bucket_public_access_block.a", { block_public_acls: true }, { block_public_acls: false })];

test("a whole run emails a change once, before it keeps the memory, and never applies or locks", async () => {
  const world = {};
  assert.deepEqual(await day(world, { drift: opened }), { told: 2 });
  assert.equal(world.emails.length, 1);
  assert.match(world.emails[0], /bright\/prod\n- aws_s3_bucket_public_access_block\.a: changed \(block_public_acls\)/);
  assert.deepEqual(world.order, ["email", "memory"]);
  assert.doesNotMatch(JSON.stringify(world.calls.map((one) => one.list)), /apply|destroy/);
  for (const { list } of world.calls.filter((one) => one.list.includes("plan"))) assert.ok(list.includes("-refresh-only") && list.includes("-lock=false"));
  assert.ok(world.calls.every((one) => !("ORIGIN_KEY" in one.env) && !("TOPIC_ARN" in one.env)), "Terraform gets none of the function's own settings");
  await day(world, { drift: opened });
  assert.equal(world.emails.length, 1);
});

test("a replaced secret is told by its version, and a key set by hand isn't", async () => {
  const world = {};
  await day(world, { versions: { "/bright/prod/origin_secret": 2, "/1neon/prod/stripe/secret-key": 5 } });
  const [first, second] = world.emails[0].split("bright/prod\n");
  assert.match(first, /module\.api\.aws_ssm_parameter\.origin_secret: changed \(version\)/);
  assert.doesNotMatch(first, /stripe_key/, "1NEON's code leaves this one to the owner");
  assert.match(second, /stripe_key/);
});

test("a secret deleted and made again is told, though its version is 1 once more, and only once", async () => {
  const [world, written] = [{}, { "/bright/prod/origin_secret": "2026-12-03", "/1neon/prod/stripe/secret-key": "2026-12-03" }];
  await day(world, { written });
  await day(world, { written });
  assert.equal(world.emails.length, 1);
  assert.match(world.emails[0], /origin_secret: changed \(version\)/);
  assert.doesNotMatch(world.emails[0].split("bright/prod\n")[0], /stripe_key/);
});

test("no value reaches the email, the memory, or the log", async () => {
  const [world, log, said] = [{}, console.log, []];
  console.log = (...list) => said.push(list.join(" "));
  try {
    const change = [drift("aws_lambda_function.api", { environment: [{ variables: { KEY: "old" } }] }, { environment: [{ variables: { KEY: SECRET } }] })];
    await day(world, { drift: change });
    await day(world, { fails: true });
    await day(world, { fails: true });
  } finally {
    console.log = log;
  }
  assert.equal(world.emails.length, 2);
  assert.match(world.emails[1], /can't be read, two days in a row or more: Error: AccessDenied/);
  assert.doesNotMatch(JSON.stringify([world.emails, world.memory, said]), new RegExp(SECRET));
});

test("an apply under way, or one that ran meanwhile, is never told as a change", async () => {
  const world = {};
  await day(world, { held: true, drift: opened });
  assert.equal(world.emails.length, 0);
  // The first product's stamp moves between its two listings, so it's read again; the plan by then shows nothing
  const reads = [];
  await day(world, { stamps: ["one", "two"], get drift() { return []; } });
  for (const { list } of world.calls) if (list.includes("plan")) reads.push(list);
  assert.equal(reads.length, 3, "one product twice, the other once");
  assert.equal(world.emails.length, 0);
});

test("a run short of time keeps its memory and says what it didn't read", async () => {
  const world = { left: 20_000 };
  await day(world, { drift: opened });
  assert.ok(!world.calls.some((one) => one.list.includes("plan")));
  assert.deepEqual(world.order, ["memory"]);
  await day(world, { drift: opened });
  assert.match(world.emails[0], /no time was left to read it/);
});

test("a download that isn't Terraform's, or a memory that can't be read, stops the run with nothing told or kept", async () => {
  for (const fault of [{ badDownload: true }, { memoryFault: true }]) {
    const world = {};
    await assert.rejects(day(world, { ...fault, drift: opened }));
    assert.deepEqual(world.order, []);
    assert.equal(world.calls.length, 0);
  }
});
