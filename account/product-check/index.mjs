// account/product-check/index.mjs - Asks each product whether it answers, all at once. One that doesn't is asked once more
// 15 seconds later; if it still doesn't, one log line names it and the run throws, which the alarm counts (../product_check.tf).
// The home page has its own check (../uptime.tf).

import { setTimeout as pause } from "node:timers/promises";

const AGENT = "neon1-uptime";
const LIMIT_MS = 6000;
const AGAIN_MS = 15_000;
const SITE = "https://neon1.tech";

const ok = (status, body) => status === 200 && body.ok === true;

// What healthy means for each. "older" is asked while 1NEON has no deep route, which answers as any unknown route does
export const TARGETS = [
  { name: "1NEON", url: `${SITE}/1NEON/api/health/deep`, healthy: ok, older: `${SITE}/1NEON/api/health` },
  // bright has no health route: nobody signed in is turned away by its API
  { name: "bright", url: `${SITE}/bright/api/me`, healthy: (status) => status === 401 },
  { name: "Neo", url: `${SITE}/chat/api/health`, healthy: ok },
  // A browser without admin's private link gets its not-found page
  { name: "admin", url: "https://admin.neon1.tech/", healthy: (status) => status === 404 },
  // Cognito's own domain, asked who is calling with no token: it refuses, and nothing starts
  { name: "sign-in", url: "https://auth.neon1.tech/oauth2/userInfo", healthy: (status) => status === 400 || status === 401 },
];

// A product closed on purpose, by the standby or maintenance switch (site/functions/standby-guard.js)
const paused = (status, body) => status === 503 && (body.error === "standby" || body.error === "maintenance" || body.code === "maintenance");


// The status and the JSON body, if it has one. A request that gets no answer has its error's name for a status
async function ask(fetcher, url) {
  try {
    const res = await fetcher(url, { headers: { "user-agent": AGENT }, redirect: "manual", signal: AbortSignal.timeout(LIMIT_MS) });
    const text = await res.text();
    let body;
    try { body = JSON.parse(text); } catch { /* not JSON */ }
    return { status: res.status, body: body ?? {} };
  } catch (error) {
    return { status: error.name, body: {} };
  }
}


// Nothing when the target is healthy or paused, else its name and what it answered
async function failure(fetcher, { name, url, older, healthy }) {
  let { status, body } = await ask(fetcher, url);
  let good = healthy;
  if (older && (status === 404 || status === 401)) {
    ({ status, body } = await ask(fetcher, older));
    good = ok;
  }
  return good(status, body) || paused(status, body) ? undefined : { target: name, status };
}


export async function check(fetcher = fetch, sleep = pause) {
  const failing = async (targets) => {
    const found = await Promise.all(targets.map((t) => failure(fetcher, t)));
    return targets.map((t, i) => ({ t, found: found[i] })).filter((r) => r.found);
  };
  let failed = await failing(TARGETS);
  if (failed.length) {
    await sleep(AGAIN_MS);
    failed = await failing(failed.map((r) => r.t));
  }
  if (!failed.length) return;
  const named = failed.map((r) => r.found);
  console.error(JSON.stringify({ event: "product_check_failed", failed: named }));
  throw new Error(`Product check failed: ${named.map((f) => `${f.target} ${f.status}`).join(", ")}`);
}


export const handler = () => check();
