// dev-guard/lambda/index.test.mjs - The guard's own requests against stand-ins for AWS: a stop that lands while the
// five-minute check is alerting keeps its list, and a stop that fails partway can still be lifted.
import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { test } from "node:test";

// Every @aws-sdk package becomes one whose clients call `aws(command, input)` below
const NAMES = {
  "@aws-sdk/client-cloudwatch": ["CloudWatchClient", "GetMetricStatisticsCommand"],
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

process.env.CONFIG = JSON.stringify({ tables: ["t"], functions: {}, apis: [], distributions: [], roles: ["dev-role"], rules: ["a", "b"], operator: "me", denyApp: "deny", denyOperator: "deny-me", canary: { role: "canary", rule: "canary" }, state: "/state", meter: "meter", notify: "notify", day: [0.25], month: { default: 5 }, devBudgets: [] });
const { handler } = await import("./index.mjs");

// Two schedules on, a table busy enough to pass $0.25 today, and an `on` hook for a command
function dev(on = {}) {
  const s = { rules: { a: "ENABLED", b: "ENABLED", canary: "ENABLED" }, param: { paused: [], stopped: false }, rows: new Map(), alerts: [] };
  const answers = {
    GetMetricStatisticsCommand: () => ({ Datapoints: [{ Timestamp: new Date(), Sum: 1e7 }] }),
    DescribeRuleCommand: ({ Name }) => ({ State: s.rules[Name] }), DisableRuleCommand: ({ Name }) => { s.rules[Name] = "DISABLED"; }, EnableRuleCommand: ({ Name }) => { s.rules[Name] = "ENABLED"; },
    GetParameterCommand: () => ({ Parameter: { Value: JSON.stringify(s.param) } }), PutParameterCommand: ({ Value }) => { s.param = JSON.parse(Value); },
    GetCommand: ({ Key }) => ({ Item: s.rows.get(`${Key.pk}|${Key.sk}`) }), PutCommand: ({ Item }) => { s.rows.set(`${Item.pk}|${Item.sk}`, Item); },
    InvokeCommand: ({ Payload }) => { s.alerts.push(JSON.parse(Payload.toString()).title); return { Payload: Buffer.from('{"delivered":{"push":"sent"}}') }; },
  };
  globalThis.aws = async (name, input) => { const once = on[name]; delete on[name]; await once?.(); return answers[name]?.(input) ?? {}; };
  return s;
}

test("a check alerts once a day for each amount", async () => {
  const s = dev();
  assert.equal((await handler()).alerted.length > 0, true);
  const sent = s.alerts.length;
  await handler();
  assert.equal(s.alerts.length, sent);
});

for (const during of ["InvokeCommand", "PutCommand", "GetMetricStatisticsCommand"]) {
  test(`a stop that fails while a check is at ${during} can still be lifted`, async () => {
    const on = { AttachRolePolicyCommand: () => { throw new Error("denied"); } };
    on[during] = () => assert.rejects(handler({ do: "stop" }), /denied/);
    const s = dev(on);
    await handler();
    assert.deepEqual([s.param.paused, s.rules.a], [["a", "b"], "DISABLED"]);
    await handler({ do: "lift" });
    assert.deepEqual([s.rules.a, s.rules.b, s.param.paused], ["ENABLED", "ENABLED", []]);
  });
}
