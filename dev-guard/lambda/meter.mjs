// dev-guard/lambda/meter.mjs - The spending meter. Jobs ask `job` before they spend and tell it what they used; only
// neon1-admin may call `owner`, which reads every budget and adds to one. Each month is one row, written under a
// version guard, so jobs that start together can't both take the last of a budget.
//
// Two functions share this file so that a deploy role that may ask for room can never give itself more.

import { randomUUID } from "node:crypto";
import { add, baseOf, closeStale, extend, forecast, monthOf, part, reconcile, refuseAdd, reserve, settle, suggest, totals } from "./budgets.mjs";

const config = JSON.parse(process.env.BUDGETS ?? '{"budgets":{}}');
const TRIES = 10;
const pause = (attempt) => new Promise((done) => setTimeout(done, Math.random() * Math.min(400, 20 * 2 ** attempt)));
// Under a cent keeps three places, so a small deploy never reads "$0.00"
const usd = (micro) => `$${(micro / 1e6).toFixed(micro > 0 && micro < 10_000 ? 3 : 2)}`;

// What the phone shows: what paused, how much of the month is used, and what to do. A job too big for a budget with plenty
// left pauses alone, and says so. The job's own words stay in the log
export function alertOf(name, need, left, limit) {
  const nearlyOut = left < limit * 0.1;
  return {
    title: nearlyOut ? `${name} paused: ${usd(limit - left)} of ${usd(limit)} used this month` : `${name}: one large job paused`,
    text: `A job needs about ${usd(need)}${nearlyOut ? "" : `, and ${usd(left)} of ${usd(limit)} is left this month`}. Dev is still up. Which one, and more budget, in admin.`,
  };
}


// --- The month's row and its log ---


// `io` is what touches AWS: get, put (false when the row changed), log, logs, pool, setPool, tell, bill
export function meter(io, cfg = config, clock = () => new Date()) {
  const ids = Object.keys(cfg.budgets);
  const base = (id, month) => baseOf(cfg.budgets[id], month);
  const fresh = (month) => ({ month, version: 0, since: clock().toISOString(), budgets: {}, told: {} });

  // Applies `change` to the row and writes it, again from a new read when another job wrote first
  async function edit(month, change) {
    for (let attempt = 0; attempt < TRIES; attempt++) {
      const state = (await io.get(month)) ?? fresh(month);
      const out = change(state);
      if (!out.state || (await io.put({ ...out.state, version: state.version + 1 }, state.version))) return out;
      await pause(attempt);
    }
    throw new Error("The meter is busy");
  }
  const withPart = (state, id, b) => ({ ...state, budgets: { ...state.budgets, [id]: b } });

  const bad = (error) => ({ ok: false, reason: "bad_request", error });
  const amount = (micro) => Number.isInteger(micro) && micro >= 0 && micro <= 100e6;
  const known = (id) => ids.includes(id) && !cfg.budgets[id].pool;

  // Alerts the phone the first time a budget refuses work each day; a failed alert never changes the answer. A job marked
  // `test` never alerts, and leaves the day's one alert for a real job
  async function refused(month, id, what, need, out, test) {
    const now = clock();
    const day = now.toISOString().slice(0, 10);
    await io.log({ at: now.toISOString(), month, kind: "blocked", budget: id, micro: need, what });
    if (test) return;
    let first = false;
    await edit(month, (state) => {
      first = state.told?.[id] !== day;
      return first ? { state: { ...state, told: { ...state.told, [id]: day } } } : {};
    });
    const { title, text } = alertOf(cfg.budgets[id].name, need, out.left, totals(out.b, base(id, month), now).limit);
    // An alert that wasn't taken gives the day's one back, so the next refusal tries again
    if (first) await io.tell(title, text, `budget-${id}-${day}`).catch(async (error) => {
      console.error("Alert failed", error?.name);
      await edit(month, (state) => ({ state: { ...state, told: { ...state.told, [id]: undefined } } }));
    });
  }

  const no = (id, need, left) => ({ ok: false, reason: "over_budget", budget: id, needMicro: need, leftMicro: left, message: `${cfg.budgets[id].name}: needs about ${usd(need)}, ${usd(left)} left this month. Add to this budget in admin under Financials.` });


  // --- What a job may ask ---


  async function job(event = {}) {
    const now = clock();
    const test = event.test === true;
    const what = `${test && event.what ? "Test: " : ""}${event.what ?? ""}`.slice(0, 200);

    if (event.do === "reserve" || event.do === "spend") {
      const { budget: id, micro, urgent } = event;
      if (!known(id)) return bad("Unknown budget");
      if (!amount(micro) || !what) return bad("A job needs an amount and a description");
      if (event.request !== undefined && !/^[\w-]{8,64}$/.test(event.request)) return bad("Bad request id");
      const month = monthOf(now);
      const hold = event.request ?? randomUUID();
      const out = await edit(month, (state) => {
        const r = reserve(part(state, id), base(id, month), { id: hold, micro, what, urgent: urgent === true && cfg.budgets[id].urgent === true }, now);
        // One call for a small job of known cost: held and counted together
        const b = r.ok && !r.again && event.do === "spend" ? settle(r.b, { id: hold }).b : r.b;
        return { ...r, state: withPart(state, id, b) };
      });
      if (!out.ok) { await refused(month, id, what, micro, out, test); return no(id, micro, out.left); }
      if (event.do === "spend" && !out.again) await io.log({ at: now.toISOString(), month, kind: "spent", budget: id, micro, what });
      return { ok: true, id: `${month}~${id}~${hold}`, leftMicro: Math.max(0, out.left ?? 0) };
    }

    if (event.do === "extend" || event.do === "settle") {
      const [month, id, hold] = String(event.id ?? "").split("~");
      if (!/^\d{4}-\d{2}$/.test(month) || !known(id) || !hold) return bad("Unknown job");
      if (event.do === "extend" ? !amount(event.micro) : event.micro !== undefined && !amount(event.micro)) return bad("Bad amount");
      const out = await edit(month, (state) => {
        const b = part(state, id);
        const r = event.do === "extend" ? extend(b, base(id, month), { id: hold, micro: event.micro }, now) : settle(b, { id: hold, micro: event.micro });
        return r.unknown ? r : { ...r, state: withPart(state, id, r.b) };
      });
      if (out.unknown) return { ok: false, reason: "closed" };
      if (event.do === "settle") {
        await io.log({ at: now.toISOString(), month, kind: "spent", budget: id, micro: out.used, what: out.what });
        return { ok: true, usedMicro: out.used };
      }
      if (!out.ok) { await refused(month, id, out.b.blocked.what, event.micro, out, out.b.blocked.what.startsWith("Test: ")); return no(id, event.micro, out.left); }
      return { ok: true, leftMicro: out.left };
    }

    if (event.do === "status") return view();
    return bad("Unknown request");
  }


  // --- What only the owner may ask ---


  // The month as admin shows it. A pool budget is spent elsewhere (free AI use, in the credit ledger), so its count is read from there
  async function read(month, now) {
    const [stored, dev] = await Promise.all([io.get(month), io.dev?.(month)]);
    const state = stored ?? fresh(month);
    const parts = {};
    for (const id of ids) {
      const b = closeStale(part(state, id), now);
      parts[id] = cfg.budgets[id].pool ? { ...b, spent: await io.pool(month) } : b;
    }
    return { state, parts, dev };
  }
  const added = (parts, month, now) => ids.reduce((sum, id) => sum + totals(parts[id], base(id, month), now).counted, 0);

  async function view() {
    const now = clock();
    const month = monthOf(now);
    const { state, parts, dev } = await read(month, now);
    const used = added(parts, month, now);
    const room = Math.max(0, cfg.ceiling - used);
    const budgets = ids.map((id) => {
      const b = parts[id];
      const t = totals(b, base(id, month), now);
      // A pool has no refused job to remember: it is stopped when nothing is left
      const stopped = b.blocked !== null || t.left === 0;
      return {
        id, name: cfg.budgets[id].name, stops: cfg.budgets[id].stops, base: t.base, added: t.counted, until: t.active ? b.until : null, spent: t.spent, held: t.held, left: t.left,
        forecast: forecast(t.spent, cfg.budgets[id].pool ? `${month}-01T00:00:00Z` : state.since, month, now), stopped, blocked: b.blocked, suggested: suggest(b.blocked, t.left, room), billed: b.billed ?? null,
      };
    });
    const devAdded = budgets.filter((b) => cfg.budgets[b.id].dev).reduce((sum, b) => sum + b.added, 0);
    return {
      ok: true, month, since: state.since, budgets, additions: { used, ceiling: cfg.ceiling, room },
      dev: { base: baseOf({ limit: cfg.devLimit }, month), added: devAdded, ...(dev ? { spent: dev.micro, billed: Boolean(dev.billed), at: dev.at } : {}) },
      log: await io.logs(month), checkedAt: now.toISOString(),
    };
  }

  async function owner(event = {}) {
    if (event.do === "view") return view();
    if (event.do === "add") {
      const now = clock();
      const month = monthOf(now);
      const id = event.budget;
      if (!ids.includes(id)) return bad("Unknown budget");
      const pooled = cfg.budgets[id].pool ? await io.pool(month) : 0;
      const poolSpent = Object.fromEntries(await Promise.all(ids.filter((x) => cfg.budgets[x].pool).map(async (x) => [x, x === id ? pooled : await io.pool(month)])));
      const out = await edit(month, (state) => {
        const parts = Object.fromEntries(ids.map((x) => [x, { ...closeStale(part(state, x), now), ...(x in poolSpent ? { spent: poolSpent[x] } : {}) }]));
        // The same confirmed request adds once
        if (state.adds?.includes(event.request)) return { again: true };
        const error = refuseAdd(event, { room: Math.max(0, cfg.ceiling - added(parts, month, now)), month }, now);
        if (error) return { error };
        const next = add(parts[id], base(id, month), event, now);
        return { next, state: { ...withPart(state, id, next), adds: [...(state.adds ?? []), event.request].slice(-20) } };
      });
      if (out.error) return bad(out.error);
      if (!out.again) await io.log({ at: now.toISOString(), month, kind: "added", budget: id, micro: event.micro, what: event.reason.trim(), until: out.next.until, by: event.by });
      // The apps read the pool's addition beside the pool itself; a retry of the same request writes it again
      if (cfg.budgets[id].pool) {
        const b = part((await io.get(month)) ?? fresh(month), id);
        await io.setPool(month, { carried: b.carried, added: b.added, until: b.until });
      }
      return view();
    }
    if (event.do === "reconcile") return compare();
    return bad("Unknown request");
  }

  // Once a week: the meter's count against AWS's bill, for days old enough to be billed
  async function compare() {
    const now = clock();
    const until = new Date(now.getTime() - 2 * 864e5).toISOString().slice(0, 10);
    const month = until.slice(0, 7);
    const state = await io.get(month);
    // Starts the day after the meter did, since AWS bills by whole days
    const from = state && new Date(Math.max(Date.parse(`${month}-01`), Date.parse(state.since.slice(0, 10)) + 864e5)).toISOString().slice(0, 10);
    if (!from || from >= until) return { ok: true, compared: false };
    const metered = {};
    for (const e of await io.logs(month, 1000)) if ((e.kind === "spent" || e.kind === "corrected") && (e.for ?? e.at) >= from && (e.for ?? e.at) < until) metered[e.budget] = (metered[e.budget] ?? 0) + e.micro;
    const found = reconcile(metered, await io.bill(from, until));
    // Noted first: a run cut short between the two leaves the meter high, never lowered twice
    for (const [id, r] of Object.entries(found)) if (r.correction) await io.log({ at: now.toISOString(), for: from, month, kind: "corrected", budget: id, micro: r.correction, what: `AWS billed ${usd(r.billed)}, the meter had ${usd(r.metered)}` });
    await edit(month, (s) => {
      let next = s;
      for (const [id, r] of Object.entries(found)) if (ids.includes(id)) { const b = part(next, id); next = withPart(next, id, { ...b, spent: Math.max(0, b.spent + r.correction), billed: { micro: r.billed, metered: r.metered + r.correction, from, until } }); }
      return { state: next };
    });
    return { ok: true, compared: true, from, until, found };
  }

  return { job, owner };
}
