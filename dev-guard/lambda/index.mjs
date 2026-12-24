// dev-guard/lambda/index.mjs - Every five minutes, estimates what dev has cost from its usage counts, sends a
// phone alert at each amount passed. It never stops dev by itself; `make dev-stop` does that by hand. Billing
// data runs hours late; usage counts don't.
//
// scripts/dev-guard.sh sends the requests a person makes: status, stop, lift and test.

import { CloudWatchClient, GetMetricStatisticsCommand } from "@aws-sdk/client-cloudwatch";
import { DescribeRuleCommand, DisableRuleCommand, EnableRuleCommand, EventBridgeClient } from "@aws-sdk/client-eventbridge";
import { AttachRolePolicyCommand, AttachUserPolicyCommand, DetachRolePolicyCommand, DetachUserPolicyCommand, IAMClient, ListAttachedRolePoliciesCommand } from "@aws-sdk/client-iam";
import { InvokeCommand, LambdaClient } from "@aws-sdk/client-lambda";
import { GetParameterCommand, PutParameterCommand, SSMClient } from "@aws-sdk/client-ssm";
import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient, GetCommand, PutCommand } from "@aws-sdk/lib-dynamodb";
import { baseOf, part, totals } from "./budgets.mjs";
import { alerts, estimate, largest, limitFor } from "./estimate.mjs";
import { lift, stop } from "./stop.mjs";

const config = JSON.parse(process.env.CONFIG ?? "{}");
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
  const [tableReads, tableWrites, apiRequests, lambdaRequests, lambdaGbSeconds, cdnRequests] = await Promise.all([
    Promise.all(config.tables.map((TableName) => used("AWS/DynamoDB", "ConsumedReadCapacityUnits", { TableName }, now))),
    Promise.all(config.tables.map((TableName) => used("AWS/DynamoDB", "ConsumedWriteCapacityUnits", { TableName }, now))),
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


// --- Stopping and lifting ---


const attach = (roles) => Promise.all(roles.map((RoleName) => iam.send(new AttachRolePolicyCommand({ RoleName, PolicyArn: config.denyApp }))));

// Something already detached counts as done
const gone = (error) => { if (error.name !== "NoSuchEntityException") throw error; };

const detach = (roles) => Promise.all(roles.map((RoleName) => iam.send(new DetachRolePolicyCommand({ RoleName, PolicyArn: config.denyApp })).catch(gone)));

// Which rules are on now, so a lift turns on only those
const running = async (rules) => {
  const on = [];
  for (const Name of rules) if ((await events.send(new DescribeRuleCommand({ Name }))).State === "ENABLED") on.push(Name);
  return on;
};

const pause = async (rules) => { for (const Name of rules) await events.send(new DisableRuleCommand({ Name })); };

const resume = (rules) => Promise.all(rules.map((Name) => events.send(new EnableRuleCommand({ Name }))));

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
    await attach(config.roles);
    await iam.send(new AttachUserPolicyCommand({ UserName: config.operator, PolicyArn: config.denyOperator }));
  },
  allow: async () => {
    await detach(config.roles);
    await iam.send(new DetachUserPolicyCommand({ UserName: config.operator, PolicyArn: config.denyOperator })).catch(gone);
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

// The month's estimate, for admin; written when it moves by a cent
async function share(month, dollars, now) {
  try {
    const micro = Math.round(dollars * 1e6);
    const seen = (await db.send(new GetCommand({ TableName: config.meter, Key: { pk: "DEV", sk: month } }))).Item;
    if (seen && Math.abs(seen.micro - micro) < 1e4) return;
    await db.send(new PutCommand({ TableName: config.meter, Item: { pk: "DEV", sk: month, micro, at: now.toISOString() } }));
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

// The amounts alerted so far in a UTC day, kept apart so the five-minute check never writes a stop's list
const toldOn = async (day) => (await db.send(new GetCommand({ TableName: config.meter, Key: { pk: "TOLD", sk: day } }))).Item?.told ?? [];

const remember = (day, told) => db.send(new PutCommand({ TableName: config.meter, Item: { pk: "TOLD", sk: day, told } }));

async function tell(title, text, dedupeKey) {
  const notice = { severity: "important", title, text, source: "dev-guard", url: "https://console.aws.amazon.com/costmanagement/home#/budgets/overview", dedupeKey };
  const out = await lambda.send(new InvokeCommand({ FunctionName: config.notify, Payload: Buffer.from(JSON.stringify(notice)) }));
  const result = JSON.parse(Buffer.from(out.Payload ?? []).toString() || "{}");
  console.log(JSON.stringify({ event: "notice", title, delivered: result.delivered }));
  if (out.FunctionError || result.delivered?.push === "error") throw new Error("neon1-notify did not send the push");
}

const HOW = "To lift it: make dev-lift in neon1-aws-core.";


// --- Entry ---


export async function handler(event = {}) {
  const now = new Date();
  const day = now.toISOString().slice(0, 10);
  const state = await load();

  // Stop, then lift, the throwaway role and rule only, reading the result back
  if (event.do === "test") {
    if (event.hold) {
      await attach([config.canary.role]);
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
    await tell("Dev is stopped", `Stopped by hand. Production is not affected. ${HOW}`);
    return state;
  }

  if (event.do === "lift") {
    await detach([config.canary.role]);
    await resume([config.canary.rule]);
    await lift(state, steps);
    return state;
  }

  const told = await toldOn(day);
  const spent = estimate(await usage(now));
  const limits = {
    day: config.day,
    month: limitFor(day.slice(0, 7), config.month) + (await additions(day.slice(0, 7), now)),
    told,
  };
  console.log(JSON.stringify({ event: "estimate", today: spent.today, month: spent.month, byKind: spent.byKind, stopped: !!state.stopped }));
  await share(day.slice(0, 7), spent.month, now);
  if (event.do === "status") return { spent, limits, state };

  if (state.stopped) return { stopped: true };

  const due = alerts(spent, limits);
  if (!due.length) return { today: spent.today, alerted: [] };
  const detail = `Largest today: ${largest(spent.byKind) || "nothing over a cent"}. Dev is still running.`;
  const monthly = due.includes("month");
  const title = monthly ? `Dev has passed $${limits.month.toFixed(2)} this month` : `Dev has spent $${spent.today.toFixed(2)} today`;
  const text = monthly ? `It has used about $${spent.month.toFixed(2)}. ${detail}` : `Past the $${Math.max(...due).toFixed(2)} alert. ${detail}`;
  await tell(title, text, `alert-${day}-${due.at(-1)}`);
  await remember(day, [...told, ...due]);
  return { today: spent.today, alerted: due };
}
