// account/uptime-alert/index.mjs - Turns the uptime alarms, another stack's alarm sent to the same topic, and a failed
// backup or copy job into a short email sent through neon1-notify: a subject that says what happened, one line, and a link.

import { CloudWatchClient, DescribeAlarmHistoryCommand } from "@aws-sdk/client-cloudwatch";
import { InvokeCommand, LambdaClient } from "@aws-sdk/client-lambda";

const SITE = "https://neon1.tech/";
const ALARMS = "https://console.aws.amazon.com/cloudwatch/home?region=us-east-1#alarmsV2:alarm/";
const BACKUPS = "https://console.aws.amazon.com/backup/home?region=us-east-1#/jobs";

// What each uptime alarm watches, in the words of its email
const WATCHED = {
  "neon1-site-down": { key: "uptime", name: "neon1.tech", what: "The home page" },
  "neon1-api-down": { key: "uptime-api", name: "The 1NEON API", what: "The 1NEON API" },
};
const cloudwatch = new CloudWatchClient({});
const lambda = new LambdaClient({});


// Eastern time, the way the rest of neon1 writes it
const clock = (at) => `${new Intl.DateTimeFormat("en-US", { timeZone: "America/New_York", hour: "numeric", minute: "2-digit" }).format(at)} Eastern`;


// When the outage now ending began: the newest change into ALARM, or nothing if the history doesn't show one
async function wentDown(name) {
  const { AlarmHistoryItems = [] } = await cloudwatch.send(new DescribeAlarmHistoryCommand({ AlarmName: name, HistoryItemType: "StateUpdate", ScanBy: "TimestampDescending", MaxRecords: 20 }));
  return AlarmHistoryItems.find((i) => /to ALARM/.test(i.HistorySummary))?.Timestamp;
}


// The notice for a backup or copy job that didn't finish. The rule in ../backups.tf sends only those
export function backupMessage(event) {
  const job = event["detail-type"] === "Copy Job State Change" ? "copy" : "backup";
  const { state, resourceArn = "", statusMessage = "" } = event.detail;
  const what = resourceArn.split(/[:/]/).pop() || "1NEON production data";
  return { severity: "important", key: `${job}-job-${event.id}`, subject: `A ${job} of ${what} failed`, line: `AWS Backup reported ${state} at ${clock(new Date(event.time))}. ${statusMessage}`.trim(), url: BACKUPS, link: "Backup jobs" };
}


// The same light card as neon1's other mail, holding only the line and the link
const safe = (text) => text.replace(/[&<>"]/g, (c) => `&#${c.charCodeAt(0)};`);
const page = (line, url, link) => `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light dark"></head>
<body style="margin:0;padding:20px 10px;font:16px/1.55 Figtree,-apple-system,'Segoe UI',Roboto,sans-serif">
<p style="margin:0 0 12px">${safe(line)}</p><p style="margin:0"><a href="${url}">${link}</a></p></body></html>`;


// The notice for an alarm that isn't about uptime, such as a function's errors: the alarm's own name and description,
// so it never reads as the site being down
function otherAlarm(change, at) {
  const { AlarmName: name, AlarmDescription: about } = change;
  const link = { url: `${ALARMS}${encodeURIComponent(name)}`, link: "The alarm" };
  if (change.NewStateValue === "ALARM") {
    return { severity: "important", key: `alarm-${name}-${at.getTime()}`, subject: `Alarm: ${name}`, line: `${about ? `${about.replace(/[.\s]+$/, "")}. ` : ""}It went off at ${clock(at)}.`, ...link };
  }
  if (change.NewStateValue !== "OK" || change.OldStateValue !== "ALARM") return undefined;
  return { severity: "info", key: `alarm-${name}-ok-${at.getTime()}`, subject: `Alarm over: ${name}`, line: `It cleared at ${clock(at)}.`, ...link };
}


// The notice for one alarm change, or nothing when there's no news (such as the first reading after setup)
export function message(change, since) {
  const at = new Date(change.StateChangeTime);
  const watched = Object.hasOwn(WATCHED, change.AlarmName) ? WATCHED[change.AlarmName] : undefined;
  if (!watched) return otherAlarm(change, at);
  const { key, name, what } = watched;
  if (change.NewStateValue === "ALARM") {
    return { severity: "important", key: `${key}-down-${at.getTime()}`, subject: `${name} is down`, line: `${what} stopped passing its outside check at ${clock(at)}.` };
  }
  if (change.NewStateValue !== "OK" || change.OldStateValue !== "ALARM") return undefined;
  const minutes = since ? Math.max(1, Math.round((at - since) / 60000)) : undefined;
  return { severity: "info", key: `${key}-up-${at.getTime()}`, subject: `${name} is back up${minutes ? ` (down ${minutes} min)` : ""}`, line: `${what} passed its check again at ${clock(at)}.` };
}


async function send(mail) {
  const url = mail.url ?? SITE;
  const notice = {
    severity: mail.severity, title: mail.subject, text: mail.line, url, source: "uptime", dedupeKey: mail.key,
    email: { subject: mail.subject, text: `${mail.line}\n${url}`, html: page(mail.line, url, mail.link ?? "neon1.tech"), to: process.env.RECIPIENTS.split(",") },
  };
  const out = await lambda.send(new InvokeCommand({ FunctionName: process.env.NOTIFY_FUNCTION, Payload: Buffer.from(JSON.stringify(notice)) }));
  // A failed send throws, so the caller tries again
  const result = JSON.parse(Buffer.from(out.Payload ?? []).toString() || "{}");
  if (out.FunctionError || result.delivered?.email === "error") throw new Error("neon1-notify did not send the email");
  return result;
}


// The hourly check of the path every alarm takes: this topic, this function, and neon1-notify's own check of its table,
// mail, and push keys, which then tells the outside watcher. Nobody is sent anything. A failure throws, so this function's
// own alarm emails directly
async function checkIn() {
  const out = await lambda.send(new InvokeCommand({ FunctionName: process.env.NOTIFY_FUNCTION, Payload: Buffer.from(JSON.stringify({ checkIn: true })) }));
  if (out.FunctionError) throw new Error("neon1-notify's check-in failed");
  console.log(JSON.stringify({ event: "check_in" }));
}


// Alarms arrive through the uptime topic, and so does the hourly check; backup jobs arrive straight from EventBridge
export async function handler(event) {
  if (event.source === "aws.backup") {
    const result = await send(backupMessage(event));
    console.log(JSON.stringify({ event: "backup_notice", state: event.detail.state, delivered: result.delivered }));
    return;
  }
  for (const record of event.Records) {
    const change = JSON.parse(record.Sns.Message);
    if (change.checkIn === true) { await checkIn(); continue; }
    // The role may read the history of the uptime alarms only
    const since = change.NewStateValue === "OK" && Object.hasOwn(WATCHED, change.AlarmName) ? await wentDown(change.AlarmName) : undefined;
    const mail = message(change, since);
    if (!mail) continue;
    const result = await send(mail);
    console.log(JSON.stringify({ event: "uptime_notice", state: change.NewStateValue, delivered: result.delivered }));
  }
}
