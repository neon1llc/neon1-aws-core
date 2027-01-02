// account/cost-alert/index.test.mjs - Checks the budget alert notice formatting.
// Usage: node --test account/cost-alert/index.test.mjs
import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { test } from "node:test";

registerHooks({
  resolve: (name, context, next) => name === "@aws-sdk/client-lambda"
    ? { url: `data:text/javascript,${encodeURIComponent("export class LambdaClient {} export class InvokeCommand {}")}`, shortCircuit: true }
    : next(name, context),
});

const { notice } = await import("./index.mjs");

test("notice keeps only the requested budget paragraph and normalizes its whitespace", () => {
  assert.deepEqual(notice({
    Subject: "Budget threshold",
    Message: "Preamble\nYou requested that an alert be sent when charges exceed $10.\n  Current spend is $12.\n\nAdditional details",
    MessageId: "message-1",
  }), {
    severity: "important",
    title: "Budget threshold",
    text: "You requested that an alert be sent when charges exceed $10. Current spend is $12.",
    url: "https://console.aws.amazon.com/costmanagement/home#/budgets/overview",
    source: "budgets",
    dedupeKey: "message-1",
  });
});

test("notice falls back cleanly when AWS omits the subject or requested paragraph", () => {
  assert.equal(notice({ Message: "  Budget exceeded\n   please review " }).title, "AWS budget alert");
  assert.equal(notice({ Message: "  Budget exceeded\n   please review " }).text, "Budget exceeded please review");
  assert.equal(notice({ Message: " \n " }).text, "An AWS budget passed its alert threshold.");
});
