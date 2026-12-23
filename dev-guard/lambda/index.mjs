// dev-guard/lambda/index.mjs - Every five minutes, estimates what dev has cost from its usage counts, sends a
// phone alert at each warning, and stops dev at the limit. Billing data runs hours late; usage counts don't.
//
// scripts/dev-guard.sh sends the requests a person makes: status, stop, lift and test.

import { CloudWatchClient, GetMetricStatisticsCommand } from "@aws-sdk/client-cloudwatch";
import { DescribeRuleCommand, DisableRuleCommand, EnableRuleCommand, EventBridgeClient } from "@aws-sdk/client-eventbridge";
import { AttachRolePolicyCommand, AttachUserPolicyCommand, DetachRolePolicyCommand, DetachUserPolicyCommand, IAMClient, ListAttachedRolePoliciesCommand } from "@aws-sdk/client-iam";
import { InvokeCommand, LambdaClient } from "@aws-sdk/client-lambda";
import { GetParameterCommand, PutParameterCommand, SSMClient } from "@aws-sdk/client-ssm";
import { decide, estimate, largest, limitFor } from "./estimate.mjs";

const config = JSON.parse(process.env.CONFIG ?? "{}");
const cloudwatch = new CloudWatchClient({});
const events = new EventBridgeClient({});
const iam = new IAMClient({});
const lambda = new LambdaClient({});
const ssm = new SSMClient({});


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

// Pause each rule that is on and return their names, so a lift turns on only those
async function pause(rules) {
  const on = [];
  for (const Name of rules) {
    if ((await events.send(new DescribeRuleCommand({ Name }))).State !== "ENABLED") continue;
    await events.send(new DisableRuleCommand({ Name }));
    on.push(Name);
  }
  return on;
}

const resume = (rules) => Promise.all(rules.map((Name) => events.send(new EnableRuleCommand({ Name }))));

async function denied(RoleName) {
  const out = await iam.send(new ListAttachedRolePoliciesCommand({ RoleName }));
  return out.AttachedPolicies.some((policy) => policy.PolicyArn === config.denyApp);
}

// The paused list is saved first, so a stop that fails partway can still be lifted and is retried next run
async function stop(state) {
  state.paused = [...new Set([...(state.paused ?? []), ...(await pause(config.rules))])];
  await save(state);
  await attach(config.roles);
  await iam.send(new AttachUserPolicyCommand({ UserName: config.operator, PolicyArn: config.denyOperator }));
  state.stopped = true;
}

async function lift(state) {
  await detach(config.roles);
  await iam.send(new DetachUserPolicyCommand({ UserName: config.operator, PolicyArn: config.denyOperator })).catch(gone);
  await resume(state.paused ?? []);
  state.paused = [];
  state.stopped = false;
}


// --- State and alerts ---


async function load(day) {
  const state = JSON.parse((await ssm.send(new GetParameterCommand({ Name: config.state }))).Parameter.Value);
  // Warnings and a raised day limit last one UTC day; a stop lasts until someone lifts it
  return state.day === day ? state : { day, told: [], paused: state.paused, stopped: state.stopped, monthStop: state.month === day.slice(0, 7) ? state.monthStop : undefined, month: day.slice(0, 7) };
}

const save = (state) => ssm.send(new PutParameterCommand({ Name: config.state, Value: JSON.stringify(state), Type: "String", Overwrite: true }));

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
  const state = await load(day);

  // Stop, then lift, the throwaway role and rule only, reading the result back
  if (event.do === "test") {
    if (event.hold) {
      await attach([config.canary.role]);
      const paused = await pause([config.canary.rule]);
      return { denied: await denied(config.canary.role), paused };
    }
    await detach([config.canary.role]);
    await resume([config.canary.rule]);
    return { denied: await denied(config.canary.role), resumed: [config.canary.rule] };
  }

  if (event.do === "stop") {
    await stop(state);
    await save(state);
    await tell("Dev is stopped", `Stopped by hand. Production is not affected. ${HOW}`);
    return state;
  }

  if (event.do === "lift") {
    await detach([config.canary.role]);
    await resume([config.canary.rule]);
    await lift(state);
    if (event.dayStop) state.dayStop = Number(event.dayStop);
    if (event.monthStop) Object.assign(state, { month: day.slice(0, 7), monthStop: Number(event.monthStop) });
    await save(state);
    return state;
  }

  const spent = estimate(await usage(now));
  const limits = {
    warnings: config.warnings,
    dayStop: state.dayStop ?? config.dayStop,
    monthStop: state.monthStop ?? limitFor(day.slice(0, 7), config.monthStop),
    told: state.told,
  };
  console.log(JSON.stringify({ event: "estimate", today: spent.today, month: spent.month, byKind: spent.byKind, stopped: !!state.stopped }));
  if (event.do === "status") return { spent, limits, state };

  // The budget's own stop only denies the roles, so finish it here: the schedules and the operator
  if (!state.stopped && await denied(config.roles[0])) {
    await stop(state);
    await save(state);
    await tell("Dev is stopped: monthly budget reached", `AWS billing shows dev at its monthly limit. Production is not affected. ${HOW}`, `budget-${day}`);
    return { stopped: "budget" };
  }
  if (state.stopped) return { stopped: true };

  const next = decide(spent, limits);
  const detail = `Largest today: ${largest(spent.byKind) || "nothing over a cent"}.`;
  if (next.stop) {
    await stop(state);
    await save(state);
    const which = next.stop === "day" ? `$${spent.today.toFixed(2)} today, over the $${limits.dayStop.toFixed(2)} daily limit` : `$${spent.month.toFixed(2)} this month, over the $${limits.monthStop.toFixed(2)} limit`;
    await tell("Dev is stopped: spend limit reached", `Dev has used about ${which}. ${detail} Production is not affected. ${HOW}`, `stop-${day}`);
    return { stopped: next.stop };
  }
  if (next.warn.length) {
    const at = Math.max(...next.warn);
    await tell(`Dev has spent $${spent.today.toFixed(2)} today`, `Past the $${at.toFixed(2)} warning. ${detail} Dev stops at $${limits.dayStop.toFixed(2)}.`, `warn-${day}-${at}`);
    state.told = [...state.told, ...next.warn];
    await save(state);
  }
  return { today: spent.today, warned: next.warn };
}
