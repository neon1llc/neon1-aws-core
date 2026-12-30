// account/uptime-alert/index.test.mjs - The emails for uptime alarms and for any other alarm on the same topic, against
// stand-ins for AWS.
// Usage: node --test account/uptime-alert/index.test.mjs
import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { test } from "node:test";

// Every @aws-sdk package becomes one whose clients call `aws(command, input)` below
const NAMES = {
  "@aws-sdk/client-cloudwatch": ["CloudWatchClient", "DescribeAlarmHistoryCommand"],
  "@aws-sdk/client-lambda": ["LambdaClient", "InvokeCommand"],
};
const code = (names) => names.map((name) => `export class ${name} { constructor(input) { this.input = input; } send(c) { return globalThis.aws(c.constructor.name, c.input); } }`).join("\n");
registerHooks({ resolve: (name, context, next) => NAMES[name] ? { url: `data:text/javascript,${encodeURIComponent(code(NAMES[name]))}`, shortCircuit: true } : next(name, context) });

process.env.RECIPIENTS = "owner@example.com";
process.env.NOTIFY_FUNCTION = "notify";
const { handler } = await import("./index.mjs");

const AT = "2026-12-28T17:00:00.000Z";
const change = (AlarmName, NewStateValue, more = {}) => ({ AlarmName, NewStateValue, OldStateValue: NewStateValue === "OK" ? "ALARM" : "OK", StateChangeTime: AT, ...more });

// Run the handler on one alarm change and return the notices it sent
async function sent(alarm) {
  const notices = [];
  globalThis.aws = async (command, input) => {
    if (command === "DescribeAlarmHistoryCommand") {
      assert.match(input.AlarmName, /^neon1-(site|api)-down$/, "the role may read only the uptime alarms' history");
      return { AlarmHistoryItems: [{ HistorySummary: "Alarm updated from OK to ALARM", Timestamp: new Date("2026-12-28T16:48:00.000Z") }] };
    }
    notices.push(JSON.parse(input.Payload));
    return { Payload: Buffer.from('{"delivered":{"email":"sent"}}') };
  };
  await handler({ Records: [{ Sns: { Message: JSON.stringify(alarm) } }] });
  return notices;
}


test("the site and API alarms say what is down, and for how long once it is back", async () => {
  assert.equal((await sent(change("neon1-site-down", "ALARM")))[0].title, "neon1.tech is down");
  assert.equal((await sent(change("neon1-api-down", "OK")))[0].title, "The 1NEON API is back up (down 12 min)");
});


test("any other alarm is named, described, and never said to be the site", async () => {
  const [down] = await sent(change("neon1-verify-prod-list-refresh", "ALARM", { AlarmDescription: "The <list> is over a day old." }));
  assert.equal(down.title, "Alarm: neon1-verify-prod-list-refresh");
  assert.equal(down.text, "The <list> is over a day old. It went off at 12:00 PM Eastern.");
  assert.match(down.url, /#alarmsV2:alarm\/neon1-verify-prod-list-refresh$/);
  assert.ok(!down.email.html.includes("<list>"));
  assert.doesNotMatch(JSON.stringify(down), /is down/);
  const [over] = await sent(change("neon1-verify-prod-list-refresh", "OK"));
  assert.equal(over.title, "Alarm over: neon1-verify-prod-list-refresh");
});


test("an alarm that goes off twice sends twice, and one change delivered twice is one notice", async () => {
  const key = async (at) => (await sent(change("some-alarm", "ALARM", { StateChangeTime: at })))[0].dedupeKey;
  assert.notEqual(await key(AT), await key("2026-12-28T17:05:00.000Z"));
  assert.equal(await key(AT), await key(AT));
});


test("a first reading that is fine sends nothing", async () => {
  assert.deepEqual(await sent(change("some-alarm", "OK", { OldStateValue: "INSUFFICIENT_DATA" })), []);
});


test("the hourly check asks neon1-notify to check itself, sends nobody anything, and fails loudly", async () => {
  const asked = [];
  globalThis.aws = async (command, input) => { asked.push({ command, name: input.FunctionName, payload: JSON.parse(input.Payload) }); return { Payload: Buffer.from("null") }; };
  await handler({ Records: [{ Sns: { Message: JSON.stringify({ checkIn: true }) } }] });
  assert.deepEqual(asked, [{ command: "InvokeCommand", name: "notify", payload: { checkIn: true } }]);
  // neon1-notify throws when a part is broken, and so must this, or its own alarm would stay quiet
  globalThis.aws = async () => ({ FunctionError: "Unhandled", Payload: Buffer.from('{"errorMessage":"check-in failed: mail"}') });
  await assert.rejects(handler({ Records: [{ Sns: { Message: JSON.stringify({ checkIn: true }) } }] }), /check-in failed/);
  // Anything else marked that way is not a check
  assert.equal((await sent({ checkIn: "true", AlarmName: "x", NewStateValue: "ALARM", OldStateValue: "OK", StateChangeTime: AT })).length, 1);
});
