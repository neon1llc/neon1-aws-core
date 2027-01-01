// dev-guard/lambda/index.mjs - Every five minutes, estimates what dev has cost from its usage counts, checks the month against
// the bill, and sends a phone alert at each amount passed. It never stops dev by itself; `make dev-stop` does that by hand. Billing
// data runs hours late; usage counts don't.
//
// scripts/dev-guard.sh sends the requests a person makes: status, stop, lift and test.

import { readFileSync } from "node:fs";
import { BudgetsClient, DescribeBudgetCommand } from "@aws-sdk/client-budgets";
import { CloudWatchClient, GetMetricStatisticsCommand } from "@aws-sdk/client-cloudwatch";
import { DescribeRuleCommand, DisableRuleCommand, EnableRuleCommand, EventBridgeClient } from "@aws-sdk/client-eventbridge";
import { AttachRolePolicyCommand, AttachUserPolicyCommand, DetachRolePolicyCommand, DetachUserPolicyCommand, IAMClient, ListAttachedRolePoliciesCommand } from "@aws-sdk/client-iam";
import { InvokeCommand, LambdaClient } from "@aws-sdk/client-lambda";
import { GetParameterCommand, PutParameterCommand, SSMClient } from "@aws-sdk/client-ssm";
import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient, GetCommand, PutCommand } from "@aws-sdk/lib-dynamodb";
import { baseOf, part, totals } from "./budgets.mjs";
import { alerts, estimate, largest, limitFor } from "./estimate.mjs";
import { poolAlert } from "./pool.mjs";
import { lift, stop } from "./stop.mjs";

// The lists of what it watches and stops ship beside this file (main.tf), because a function's settings hold only 4 KB
const lists = process.env.LISTS ? JSON.parse(readFileSync(new URL(process.env.LISTS, import.meta.url), "utf8")) : {};
const config = { ...lists, ...JSON.parse(process.env.CONFIG ?? "{}") };
const billing = new BudgetsClient({ region: "us-east-1" });
const cloudwatch = new CloudWatchClient({});
const events = new EventBridgeClient({});
const iam = new IAMClient({});
const lambda = new LambdaClient({});
const ssm = new SSMClient({});
const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));


// --- Usage ---


// One metric's sum today and this month; daily periods start at midnight UTC, as billing days do
async function used(namespace, metric, dimensions, now) {
  const out = await cloudwatch.send(new GetMetricStatisticsCommand({
    Namespace: namespace,
    MetricName: metric,
    Dimensions: Object.entries(dimensions).map(([Name, Value]) => ({ Name, Value })),
    StartTime: new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1)),
    EndTime: now,
    Period: 86400,
    Statistics: ["Sum"],
  }));
  const day = now.toISOString().slice(0, 10);
  const points = out.Datapoints ?? [];
  return {
    today: points.filter((p) => p.Timestamp.toISOString().slice(0, 10) === day).reduce((sum, p) => sum + p.Sum, 0),
    month: points.reduce((sum, p) => sum + p.Sum, 0),
  };
}

const total = (list) => list.reduce((sum, u) => ({ today: sum.today + u.today, month: sum.month + u.month }), { today: 0, month: 0 });

export async function usage(now) {
  // AWS counts an index's reads and writes apart from its table's
  const counted = config.tables.flatMap((TableName) => [{ TableName }, ...(config.indexes?.[TableName] ?? []).map((GlobalSecondaryIndexName) => ({ TableName, GlobalSecondaryIndexName }))]);
  const [tableReads, tableWrites, apiRequests, lambdaRequests, lambdaGbSeconds, cdnRequests] = await Promise.all([
    Promise.all(counted.map((dimensions) => used("AWS/DynamoDB", "ConsumedReadCapacityUnits", dimensions, now))),
    Promise.all(counted.map((dimensions) => used("AWS/DynamoDB", "ConsumedWriteCapacityUnits", dimensions, now))),
    Promise.all(config.apis.map((ApiId) => used("AWS/ApiGateway", "Count", { ApiId }, now))),
    Promise.all(Object.keys(config.functions).map((FunctionName) => used("AWS/Lambda", "Invocations", { FunctionName }, now))),
    Promise.all(Object.entries(config.functions).map(async ([FunctionName, mb]) => {
      const ms = await used("AWS/Lambda", "Duration", { FunctionName }, now);
      const gb = mb / 1024 / 1000;
      return { today: ms.today * gb, month: ms.month * gb };
    })),
    Promise.all(config.distributions.map((DistributionId) => used("AWS/CloudFront", "Requests", { DistributionId, Region: "Global" }, now))),
  ]);
  return Object.fromEntries(Object.entries({ tableReads, tableWrites, apiRequests, lambdaRequests, lambdaGbSeconds, cdnRequests }).map(([kind, list]) => [kind, total(list)]));
}


// --- The bill ---


// What AWS has billed dev this month, from the neon1-dev budget: every service, up to a day late. Nothing on the month's first
// day, when the budget may still hold last month's total, and nothing when it can't be read; the usage estimate stands then
export async function billed(now) {
  if (now.getUTCDate() === 1) return undefined;
  try {
    const { Budget } = await billing.send(new DescribeBudgetCommand({ AccountId: config.account, BudgetName: config.budget }));
    const usd = Number(Budget?.CalculatedSpend?.ActualSpend?.Amount ?? NaN);
    return Number.isFinite(usd) ? usd : undefined;
  } catch (error) {
    console.error("The bill can't be read", error?.name);
    return undefined;
  }
}


// --- Stopping and lifting ---


// Something already detached, or a role or rule since deleted, counts as done
const gone = (error) => { if (error.name !== "NoSuchEntityException" && error.name !== "ResourceNotFoundException") throw error; };

// Tries every identity before it reports a failure, so one bad name never leaves the rest of dev running
const attach = async (roles) => {
  const tried = await Promise.allSettled(roles.map((RoleName) => iam.send(new AttachRolePolicyCommand({ RoleName, PolicyArn: config.denyApp })).catch(gone)));
  return tried.flatMap((one, i) => one.status === "rejected" ? [`${roles[i]}: ${one.reason?.message ?? one.reason}`] : []);
};

// The admin user and the daily role lose dev's data and functions. Neither may be missing, so nothing is skipped
const attachOperators = async () => {
  const tried = await Promise.allSettled([
    iam.send(new AttachUserPolicyCommand({ UserName: config.operator, PolicyArn: config.denyOperator })),
    iam.send(new AttachRolePolicyCommand({ RoleName: config.operatorRole, PolicyArn: config.denyOperator })),
  ]);
  return tried.flatMap((one, i) => one.status === "rejected" ? [`${[config.operator, config.operatorRole][i]}: ${one.reason?.message ?? one.reason}`] : []);
};

const detach = (roles) => Promise.all(roles.map((RoleName) => iam.send(new DetachRolePolicyCommand({ RoleName, PolicyArn: config.denyApp })).catch(gone)));

// Which rules are on now, so a lift turns on only those
const running = async (rules) => {
  const on = [];
  for (const Name of rules) if ((await events.send(new DescribeRuleCommand({ Name })).catch(gone))?.State === "ENABLED") on.push(Name);
  return on;
};

const pause = async (rules) => { for (const Name of rules) await events.send(new DisableRuleCommand({ Name })); };

const resume = (rules) => Promise.all(rules.map((Name) => events.send(new EnableRuleCommand({ Name })).catch(gone)));

async function denied(RoleName) {
  const out = await iam.send(new ListAttachedRolePoliciesCommand({ RoleName }));
  return out.AttachedPolicies.some((policy) => policy.PolicyArn === config.denyApp);
}

// The order both follow is in stop.mjs
const steps = {
  running: () => running(config.rules),
  pause,
  resume,
  save: (state) => save(state),
  deny: async () => {
    const failed = [...await attach(config.roles), ...await attachOperators()];
    if (failed.length) throw new Error(`Not stopped: ${failed.join(", ")}`);
  },
  allow: async () => {
    await detach(config.roles);
    await iam.send(new DetachUserPolicyCommand({ UserName: config.operator, PolicyArn: config.denyOperator })).catch(gone);
    await iam.send(new DetachRolePolicyCommand({ RoleName: config.operatorRole, PolicyArn: config.denyOperator })).catch(gone);
  },
};


// --- The spending meter ---


// Dollars the owner added this month to dev's own budgets. The limit stays as it is when they can't be read
async function additions(month, now) {
  try {
    const state = (await db.send(new GetCommand({ TableName: config.meter, Key: { pk: "MONTH", sk: month } }))).Item ?? {};
    return config.devBudgets.reduce((sum, [id, limit]) => sum + totals(part(state, id), baseOf({ limit }, month), now).counted, 0) / 1e6;
  } catch (error) {
    console.error("Additions unread", error?.name);
    return 0;
  }
}

// Each shared pool's month: what the apps counted in the credit ledger, and its limit with the owner's additions
async function pools(month, now) {
  const row = async (TableName, pk, sk) => (await db.send(new GetCommand({ TableName, Key: { pk, sk } }))).Item;
  const state = (await row(config.meter, "MONTH", month)) ?? {};
  const micro = Number((await row(config.credits, "CPOOL", month))?.micro ?? 0);
  return config.pools.map(([id, name, limit]) => ({ id, name, spent: micro / 1e6, limit: totals({ ...part(state, id), spent: micro }, baseOf({ limit }, month), now).limit / 1e6 }));
}

// The month's total, for admin, and whether it is AWS's bill or the estimate; written when it moves by a cent
async function share(month, { month: dollars, billed: fromBill }, now) {
  try {
    const micro = Math.round(dollars * 1e6);
    const seen = (await db.send(new GetCommand({ TableName: config.meter, Key: { pk: "DEV", sk: month } }))).Item;
    if (seen && Math.abs(seen.micro - micro) < 1e4 && Boolean(seen.billed) === fromBill) return;
    await db.send(new PutCommand({ TableName: config.meter, Item: { pk: "DEV", sk: month, micro, billed: fromBill, at: now.toISOString() } }));
  } catch (error) {
    console.error("Estimate not shared", error?.name);
  }
}


// --- State and alerts ---


// What a stop paused and whether it holds, until someone lifts it. Only a stop and a lift write this
const load = async () => {
  const { paused = [], stopped = false } = JSON.parse((await ssm.send(new GetParameterCommand({ Name: config.state }))).Parameter.Value);
  return { paused, stopped };
};

const save = (state) => ssm.send(new PutParameterCommand({ Name: config.state, Value: JSON.stringify(state), Type: "String", Overwrite: true }));

// What was alerted, by UTC day or by month and budget, kept apart so the five-minute check never writes a stop's list
const toldOn = async (when) => (await db.send(new GetCommand({ TableName: config.meter, Key: { pk: "TOLD", sk: when } }))).Item?.told ?? [];

const remember = (when, told) => db.send(new PutCommand({ TableName: config.meter, Item: { pk: "TOLD", sk: when, told } }));

// Returns what became of the push: "sent", "skipped:deduped" when neon1-notify took the same key in the last ten minutes, or
// how it failed. Throws when neon1-notify itself didn't answer, so nothing went out
async function tell(title, text, dedupeKey, url = "https://console.aws.amazon.com/costmanagement/home#/budgets/overview") {
  const notice = { severity: "important", title, text, source: "dev-guard", url, dedupeKey };
  const out = await lambda.send(new InvokeCommand({ FunctionName: config.notify, Payload: Buffer.from(JSON.stringify(notice)) }));
  const result = JSON.parse(Buffer.from(out.Payload ?? []).toString() || "{}");
  console.log(JSON.stringify({ event: "notice", title, delivered: result.delivered }));
  if (out.FunctionError || !result.delivered?.push) throw new Error("neon1-notify did not answer");
  return result.delivered.push;
}

// Sends an alert and remembers it only once its push was sent. A push that fails is tried again, up to three times in all,
// because each try also emails; neon1-notify's ten minutes for one key space them out. When neon1-notify doesn't answer, nothing
// was sent and nothing is counted
const TRIES = 3;
async function alertOnce(when, told, due, { title, text, url }) {
  const marks = told.filter((mark) => mark !== "try");
  const push = await tell(title, text, `${when}-${due.at(-1)}`, url);
  if (push === "skipped:deduped") return;
  const last = push === "sent" || told.length - marks.length + 1 >= TRIES;
  await remember(when, last ? [...new Set([...marks, ...due])] : [...told, "try"]);
  if (push !== "sent") throw new Error(`The push failed: ${push}`);
}

// Alerts the phone when a pool runs low and when it runs out, once a month each
async function watchPools(month, now) {
  for (const pool of await pools(month, now)) {
    const when = `${month}#${pool.id}`;
    const told = await toldOn(when);
    const due = poolAlert(pool.name, { ...pool, told });
    if (due) await alertOnce(when, told, due.marks, { ...due, url: config.admin });
  }
}

const HOW = "To lift it: make dev-lift in neon1-aws-core.";


// --- Entry ---


export async function handler(event = {}) {
  // Which roles a stop covers, for make dev-guard-check
  if (event.do === "roles") return config.roles;

  const now = new Date();
  const day = now.toISOString().slice(0, 10);
  const state = await load();

  // Stop, then lift, the throwaway role and rule only, reading the result back
  if (event.do === "test") {
    if (event.hold) {
      const failed = await attach([config.canary.role]);
      if (failed.length) throw new Error(`Not stopped: ${failed.join(", ")}`);
      const paused = await running([config.canary.rule]);
      await pause(paused);
      return { denied: await denied(config.canary.role), paused };
    }
    await detach([config.canary.role]);
    await resume([config.canary.rule]);
    return { denied: await denied(config.canary.role), resumed: [config.canary.rule] };
  }

  if (event.do === "stop") {
    await stop(state, steps);
    const push = await tell("Dev is stopped", `Stopped by hand. Production is not affected. ${HOW}`);
    if (push !== "sent") console.error("The stop's push was not sent", push);
    return state;
  }

  if (event.do === "lift") {
    await detach([config.canary.role]);
    await resume([config.canary.rule]);
    await lift(state, steps);
    return state;
  }

  if (event.do === "status") return { ...(await measure(day, now, state)), state, pools: await pools(day.slice(0, 7), now) };

  // Neither alert waits on the other: what went wrong with the pools is thrown once dev's own spend is handled
  const failed = state.stopped ? undefined : await watchPools(day.slice(0, 7), now).then(() => undefined, (error) => error);
  const { spent, limits } = await measure(day, now, state);
  const done = state.stopped ? { stopped: true } : await watchSpend(day, spent, limits);
  if (failed) throw failed;
  return done;
}

// What dev has spent and the amounts that alert; the total goes to the log and to admin. The estimate counts six kinds of
// use, so the month is the bill once that is higher
async function measure(day, now, state) {
  const month = day.slice(0, 7);
  const [counted, bill = 0] = await Promise.all([usage(now).then(estimate), billed(now)]);
  const spent = { ...counted, month: Math.max(counted.month, bill), billed: bill > counted.month };
  const limits = { day: config.day, month: limitFor(month, config.month) + (await additions(month, now)), told: await toldOn(day) };
  console.log(JSON.stringify({ event: "estimate", today: spent.today, month: spent.month, estimated: counted.month, billed: spent.billed, byKind: spent.byKind, stopped: !!state.stopped }));
  await share(month, spent, now);
  return { spent, limits };
}

// Alerts the phone at each amount dev passes, once a day each
async function watchSpend(day, spent, limits) {
  const due = alerts(spent, limits);
  if (!due.length) return { today: spent.today, alerted: [] };
  const detail = `Largest today: ${largest(spent.byKind) || "nothing over a cent"}. Dev is still running.`;
  const monthly = due.includes("month");
  const title = monthly ? `Dev has passed $${limits.month.toFixed(2)} this month` : `Dev has spent $${spent.today.toFixed(2)} today`;
  const text = monthly ? `It has used about $${spent.month.toFixed(2)}. ${detail}` : `Past the $${Math.max(...due).toFixed(2)} alert. ${detail}`;
  await alertOnce(day, limits.told, due, { title, text });
  return { today: spent.today, alerted: due };
}
