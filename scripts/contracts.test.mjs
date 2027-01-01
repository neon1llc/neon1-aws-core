// scripts/contracts.test.mjs - What this repo's alerts and neon1-notify agree on (contracts/aws-core-notify.json), checked from this
// side. neon1-notify runs the same file against its own code, so neither side can change the agreement alone.
// Usage: node --test scripts/contracts.test.mjs
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { registerHooks } from "node:module";
import { test } from "node:test";

// Every @aws-sdk package becomes one whose clients call `aws(command, input)` below
const NAMES = {
  "@aws-sdk/client-budgets": ["BudgetsClient", "DescribeBudgetCommand"],
  "@aws-sdk/client-cloudwatch": ["CloudWatchClient", "DescribeAlarmHistoryCommand", "GetMetricStatisticsCommand"],
  "@aws-sdk/client-eventbridge": ["EventBridgeClient", "DescribeRuleCommand", "DisableRuleCommand", "EnableRuleCommand"],
  "@aws-sdk/client-iam": ["IAMClient", "AttachRolePolicyCommand", "AttachUserPolicyCommand", "DetachRolePolicyCommand", "DetachUserPolicyCommand", "ListAttachedRolePoliciesCommand"],
  "@aws-sdk/client-lambda": ["LambdaClient", "InvokeCommand"],
  "@aws-sdk/client-ssm": ["SSMClient", "GetParameterCommand", "PutParameterCommand"],
  "@aws-sdk/client-dynamodb": ["DynamoDBClient"],
  "@aws-sdk/lib-dynamodb": ["GetCommand", "PutCommand"],
};
const code = (names) => names.map((name) => `export class ${name} { constructor(input) { this.input = input; } send(c) { return globalThis.aws(c.constructor.name, c.input); } }`).join("\n")
  + "\nexport const DynamoDBDocumentClient = { from: () => ({ send: (c) => globalThis.aws(c.constructor.name, c.input) }) };";
registerHooks({ resolve: (name, context, next) => NAMES[name] ? { url: `data:text/javascript,${encodeURIComponent(code(NAMES[name]))}`, shortCircuit: true } : next(name, context) });

const rule = { role: "canary-role", rule: "canary" };
Object.assign(process.env, {
  RECIPIENTS: "hello@neon1.tech", NOTIFY_FUNCTION: "notify",
  CONFIG: JSON.stringify({ tables: [], functions: {}, apis: [], distributions: [], roles: [], rules: [], operator: "me", operatorRole: "me-daily", denyApp: "deny", denyOperator: "deny-me", canary: rule, notify: "notify", meter: "meter", param: "/state" }),
});
const [cost, uptime, guard] = await Promise.all(["../account/cost-alert/index.mjs", "../account/uptime-alert/index.mjs", "../dev-guard/lambda/index.mjs"].map((path) => import(path)));
const { asks } = JSON.parse(readFileSync(new URL("../contracts/aws-core-notify.json", import.meta.url), "utf8"));

// neon1-notify's answer from the contract, with what was really sent to it kept
let sent, response;
globalThis.aws = async (name, input) => {
  if (name === "InvokeCommand") { sent.push(JSON.parse(input.Payload)); return { Payload: Buffer.from(JSON.stringify(response)) }; }
  if (name === "GetParameterCommand") return { Parameter: { Value: JSON.stringify({ paused: [], stopped: false }) } };
  return name === "ListAttachedRolePoliciesCommand" ? { AttachedPolicies: [] } : {};
};

const AT = "2026-12-28T17:00:00.000Z";
const alarm = (AlarmName, more = {}) => uptime.handler({ Records: [{ Sns: { Message: JSON.stringify({ AlarmName, NewStateValue: "ALARM", OldStateValue: "OK", StateChangeTime: AT, ...more }) } }] });
const budget = () => cost.handler({ Records: [{ Sns: { Subject: "AWS Budgets: neon1-account has exceeded your alert threshold", MessageId: "0b7c1d2e-0000-4000-8000-000000000001", Message: "Dear customer,\n\nYou requested that we alert you when the ACTUAL Cost\nis greater than $12.00.\n\nGo to the console." } }] });

// The code that sends each notice in the contract
const DRIVE = {
  "the site is down": () => alarm("neon1-site-down"),
  "another alarm went off": () => alarm("neon1-verify-prod-list-refresh", { AlarmDescription: "The list is over a day old." }),
  "a backup failed": () => uptime.handler({ source: "aws.backup", "detail-type": "Backup Job State Change", id: "e1", time: AT, detail: { state: "FAILED", resourceArn: "table/neon1", statusMessage: "Denied." } }),
  "a budget passed its line": budget,
  "a budget notice whose email failed is tried again": () => assert.rejects(budget(), /did not send the email/),
  "dev was stopped": () => guard.handler({ do: "stop" }),
};

test("every ask in the contract is made by this repo's own code", () => assert.deepEqual(Object.keys(DRIVE).sort(), asks.map((ask) => ask.name).sort()));

for (const ask of asks) test(ask.name, async (t) => {
  t.mock.method(console, "log", () => {});
  [sent, response] = [[], ask.response];
  await DRIVE[ask.name]();
  assert.deepEqual(sent, [ask.request]);
});
