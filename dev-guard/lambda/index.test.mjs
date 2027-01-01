// dev-guard/lambda/index.test.mjs - The guard's own requests against stand-ins for AWS: a stop that lands while the
// five-minute check is alerting keeps its list, and a stop that fails partway can still be lifted.
import assert from "node:assert/strict";
import { mkdtempSync, writeFileSync } from "node:fs";
import { registerHooks } from "node:module";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { pathToFileURL } from "node:url";

// Every @aws-sdk package becomes one whose clients call `aws(command, input)` below
const NAMES = {
  "@aws-sdk/client-budgets": ["BudgetsClient", "DescribeBudgetCommand"],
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

// The lists come from a file beside the code, as in the package
const lists = join(mkdtempSync(join(tmpdir(), "dev-guard-")), "lists.json");
writeFileSync(lists, JSON.stringify({ tables: ["t"], indexes: { t: ["by-day"] }, functions: {}, distributions: [], roles: ["dev-role"], rules: ["a", "b"] }));
process.env.LISTS = pathToFileURL(lists).href;
process.env.CONFIG = JSON.stringify({ apis: [], operator: "me", operatorRole: "me-daily", denyApp: "deny", denyOperator: "deny-me", canary: { role: "canary", rule: "canary" }, state: "/state", account: "1", budget: "neon1-dev", meter: "meter", notify: "notify", day: [0.25], month: { default: 5 }, devBudgets: [], credits: "credits", admin: "https://admin/#financials", pools: [["free-ai", "Free AI use", { default: 15e6 }]] });
const { handler } = await import("./index.mjs");

// Two schedules on, a table busy enough to pass $0.25 today, and an `on` hook for a command
function dev(on = {}) {
  const s = { rules: { a: "ENABLED", b: "ENABLED", canary: "ENABLED" }, param: { paused: [], stopped: false }, rows: new Map(), alerts: [], tries: 0, down: 0, keys: new Set() };
  const answers = {
    GetMetricStatisticsCommand: ({ Dimensions }) => ({ Datapoints: [{ Timestamp: new Date(), Sum: Dimensions?.some((d) => d.Name === "GlobalSecondaryIndexName") ? 0 : 1e7 }] }),
    DescribeRuleCommand: ({ Name }) => ({ State: s.rules[Name] }), DisableRuleCommand: ({ Name }) => { s.rules[Name] = "DISABLED"; }, EnableRuleCommand: ({ Name }) => { s.rules[Name] = "ENABLED"; },
    GetParameterCommand: () => ({ Parameter: { Value: JSON.stringify(s.param) } }), PutParameterCommand: ({ Value }) => { s.param = JSON.parse(Value); },
    GetCommand: ({ Key }) => ({ Item: s.rows.get(`${Key.pk}|${Key.sk}`) }), PutCommand: ({ Item }) => { s.rows.set(`${Item.pk}|${Item.sk}`, Item); },
    // neon1-notify: one key goes once in ten minutes, even when its push fails. `s.down` is how many pushes will fail
    InvokeCommand: ({ Payload }) => {
      const notice = JSON.parse(Payload.toString());
      let push = "skipped:deduped";
      if (!s.keys.has(notice.dedupeKey)) {
        s.keys.add(notice.dedupeKey);
        s.tries++;
        push = s.down-- > 0 ? "error" : "sent";
        if (push === "sent") s.alerts.push(notice);
      }
      return { Payload: Buffer.from(JSON.stringify({ delivered: { push } })) };
    },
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

// The checks below run on a day the bill counts, and once on the first of a month
const on = (t, date, usd) => {
  t.mock.timers.enable({ apis: ["Date"], now: new Date(date) });
  const s = dev();
  const { aws } = globalThis;
  globalThis.aws = async (name, input) => {
    if (name !== "DescribeBudgetCommand") return aws(name, input);
    if (usd === undefined) throw new Error("denied");
    return { Budget: { CalculatedSpend: { ActualSpend: { Amount: String(usd), Unit: "USD" } } } };
  };
  return s;
};

test("the month is what AWS billed once that is more than the estimate", async (t) => {
  const s = on(t, "2026-12-15T12:00:00Z", 9);
  await handler();
  assert.deepEqual([s.rows.get("DEV|2026-12").micro, s.rows.get("DEV|2026-12").billed], [9e6, true]);
  assert.equal(s.alerts[0].title, "Dev has passed $5.00 this month");
  assert.match(s.alerts[0].text, /about \$9\.00/);
});

test("a smaller bill, one that can't be read, or last month's leaves the estimate", async (t) => {
  for (const [date, usd] of [["2026-12-15T12:00:00Z", 0.01], ["2026-12-15T12:00:00Z", undefined], ["2027-01-01T12:00:00Z", 60]]) {
    const s = on(t, date, usd);
    await handler();
    const { micro, billed } = s.rows.get(`DEV|${date.slice(0, 7)}`);
    assert.deepEqual([micro, billed], [7.5e6, false]);
    assert.match(s.alerts[0].text, /about \$7\.50/);
    t.mock.timers.reset();
  }
});

const MONTH = new Date().toISOString().slice(0, 7);
const pool = (s, usd) => s.rows.set(`CPOOL|${MONTH}`, { micro: usd * 1e6 });
const poolTitles = (s) => s.alerts.map((a) => a.title).filter((t) => t.startsWith("Free AI"));

test("free AI use alerts at 80% and when it runs out, once a month each", async () => {
  const s = dev();
  for (const usd of [11.9, 12.04, 13, 14.97, 14.99, 15]) { pool(s, usd); await handler(); }
  assert.deepEqual(poolTitles(s), ["Free AI use at 80%: $12.04 of $15.00 used this month", "Free AI use has run out: $14.99 of $15.00 used this month"]);
});

test("money the owner adds raises both marks, until it ends", async () => {
  const s = dev();
  pool(s, 13);
  const part = (until) => s.rows.set(`MONTH|${MONTH}`, { budgets: { "free-ai": { added: 5e6, carried: 0, spent: 0, holds: {}, until } } });
  part(new Date(Date.now() + 36e5).toISOString());
  await handler();
  assert.deepEqual(poolTitles(s), []);
  part(new Date(Date.now() - 1000).toISOString());
  await handler();
  assert.deepEqual(poolTitles(s), ["Free AI use at 86%: $13.00 of $15.00 used this month"]);
});

// Runs the check, and lets ten minutes pass so notify takes the same key again
const later = async (s) => { await handler().catch(() => undefined); await handler(); s.keys.clear(); };

test("an alert whose push fails is sent once the phone can be reached", async () => {
  const s = dev();
  pool(s, 15);
  s.down = 2;
  await later(s);
  assert.equal(s.alerts.length, 0);
  await later(s);
  await later(s);
  assert.deepEqual(s.alerts.map((a) => a.title.slice(0, 11)).sort(), ["Dev has pas", "Free AI use"]);
  assert.equal(s.alerts.find((a) => a.title.startsWith("Free")).url, "https://admin/#financials");
});

test("a phone that stays out of reach is tried three times, not all month", async () => {
  const s = dev();
  pool(s, 15);
  s.down = Infinity;
  for (let i = 0; i < 6; i++) { await handler().catch(() => undefined); await handler().catch(() => undefined); s.keys.clear(); }
  assert.equal(s.tries, 6);
});

test("an alert waits, however long, for a notify that doesn't answer", async () => {
  const s = dev();
  pool(s, 15);
  const { aws } = globalThis;
  for (const broken of [() => { throw new Error("throttled"); }, () => ({ FunctionError: "Unhandled", Payload: Buffer.from('{"errorMessage":"x"}') })]) {
    globalThis.aws = async (name, input) => (name === "InvokeCommand" ? broken() : aws(name, input));
    for (let i = 0; i < 5; i++) await assert.rejects(handler());
  }
  globalThis.aws = aws;
  await handler();
  assert.equal(s.alerts.length, 2);
});

test("dev's spend and the free AI pool alert without each other", async () => {
  const unread = dev({ GetMetricStatisticsCommand: () => { throw new Error("no metrics"); } });
  pool(unread, 15);
  await assert.rejects(handler(), /no metrics/);
  assert.equal(poolTitles(unread).length, 1);
  const s = dev();
  pool(s, 15);
  const { aws } = globalThis;
  globalThis.aws = (name, input) => { if (input.TableName === "credits") throw new Error("no ledger"); return aws(name, input); };
  await assert.rejects(handler(), /no ledger/);
  assert.equal(s.alerts.length, 1);
});

test("status shows the pools and alerts nobody", async () => {
  const s = dev();
  pool(s, 15);
  assert.deepEqual((await handler({ do: "status" })).pools, [{ id: "free-ai", name: "Free AI use", spent: 15, limit: 15 }]);
  assert.equal(s.alerts.length, 0);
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

test("a stop and a lift reach the daily role as well as the admin user", async () => {
  dev();
  const { aws } = globalThis;
  const calls = [];
  globalThis.aws = (name, input) => { if (input?.PolicyArn === "deny-me") calls.push(`${name} ${input.UserName ?? input.RoleName}`); return aws(name, input); };
  await handler({ do: "stop" });
  await handler({ do: "lift" });
  assert.deepEqual(calls, ["AttachUserPolicyCommand me", "AttachRolePolicyCommand me-daily", "DetachUserPolicyCommand me", "DetachRolePolicyCommand me-daily"]);
});

test("a stop reaches the rest of dev when a listed role or rule is gone, and says which role refused", async () => {
  const s = dev();
  const { aws } = globalThis;
  const attached = [];
  const missing = (name) => { throw Object.assign(new Error("not found"), { name }); };
  globalThis.aws = async (name, input) => {
    if (name === "AttachRolePolicyCommand") { if (input.RoleName === "dev-role") missing("NoSuchEntityException"); attached.push(input.RoleName); }
    if (name === "DescribeRuleCommand" && input.Name === "a") missing("ResourceNotFoundException");
    return aws(name, input);
  };
  await handler({ do: "stop" });
  assert.deepEqual([attached, s.param.stopped, s.param.paused, s.rules.b], [["me-daily"], true, ["b"], "DISABLED"]);
  globalThis.aws = async (name, input) => { if (name === "AttachRolePolicyCommand") throw new Error("throttled"); return aws(name, input); };
  await assert.rejects(handler({ do: "stop" }), /Not stopped: dev-role: throttled/);
});

test("a dev role that refuses the stop doesn't leave the admin user or the daily role undenied", async () => {
  dev();
  const { aws } = globalThis;
  const attached = [];
  globalThis.aws = async (name, input) => {
    if (name === "AttachRolePolicyCommand" && input.RoleName === "dev-role") throw new Error("refused");
    if (input?.PolicyArn === "deny-me" && name.startsWith("Attach")) attached.push(input.UserName ?? input.RoleName);
    return aws(name, input);
  };
  await assert.rejects(handler({ do: "stop" }), /Not stopped: dev-role: refused/);
  assert.deepEqual(attached.sort(), ["me", "me-daily"]);
});

test("an index's reads and writes are counted as well as its table's", async () => {
  dev();
  const { aws } = globalThis;
  const asked = [];
  globalThis.aws = async (name, input) => {
    if (name === "GetMetricStatisticsCommand" && input.Namespace === "AWS/DynamoDB") asked.push(`${input.MetricName} ${input.Dimensions.map((d) => d.Value).join("/")}`);
    return aws(name, input);
  };
  await handler();
  for (const metric of ["ConsumedReadCapacityUnits", "ConsumedWriteCapacityUnits"]) {
    assert.ok(asked.includes(`${metric} t`));
    assert.ok(asked.includes(`${metric} t/by-day`));
  }
});

test("the roles a stop covers come from the package's list", async () => {
  dev();
  assert.deepEqual(await handler({ do: "roles" }), ["dev-role"]);
});

test("a package without its lists doesn't load, so it never watches nothing in silence", async () => {
  const { LISTS } = process.env;
  process.env.LISTS = "missing.json";
  try {
    await assert.rejects(import("./index.mjs?without-lists"), { code: "ENOENT" });
  } finally {
    process.env.LISTS = LISTS;
  }
});
