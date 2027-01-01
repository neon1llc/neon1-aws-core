// dev-guard/lambda/budgets.mjs - One month of budgets, one per kind of spending: what is spent, held, and added, and
// whether a job fits. Pure functions over the month's state: the AWS calls live in meter.mjs. All amounts are
// micro-dollars. A job holds its estimate before it runs, then settles at what it used.


export const MICRO = 1_000_000;

// A job that never settles counts in full after this long, since it may have spent all of its estimate
export const HOLD_MS = 6 * 60 * 60 * 1000;
export const DAY_MS = 24 * 60 * 60 * 1000;

const none = () => ({ spent: 0, holds: {}, carried: 0, added: 0, until: null, blocked: null });

// A budget's own part of the month, empty until its first use
export const part = (state, id) => ({ ...none(), ...state.budgets?.[id] });

// The month's usual limit: its own when it has one, otherwise the default
export const baseOf = (budget, month) => budget.limit[month] ?? budget.limit.default;

export const monthOf = (now) => now.toISOString().slice(0, 7);
export const monthEnd = (month) => new Date(Date.UTC(Number(month.slice(0, 4)), Number(month.slice(5, 7)), 1));


// --- What an addition is worth ---


// `carried` is what earlier additions really used; `added` is the current one, usable until `until`
export function totals(b, base, now) {
  const active = b.until && Date.parse(b.until) > now.getTime() ? b.added : 0;
  const used = Math.min(b.added, Math.max(0, b.spent - base - b.carried));
  const held = Object.values(b.holds).reduce((sum, h) => sum + h.micro, 0);
  // Once an addition ends, only the part it used still counts, so the unused part goes back
  const counted = b.carried + (active || used);
  const limit = base + b.carried + active;
  return { base, active, counted, held, spent: b.spent, limit, left: Math.max(0, limit - b.spent - held) };
}

// The holds already counted, newest last, so a request sent again isn't counted again
const DONE_KEPT = 500;
const done = (b, ids) => (ids.length ? { done: [...(b.done ?? []), ...ids].slice(-DONE_KEPT) } : {});

// Holds past their time become spending
export function closeStale(b, now) {
  const holds = {};
  const stale = [];
  let spent = b.spent;
  for (const [id, h] of Object.entries(b.holds)) {
    if (Date.parse(h.at) + HOLD_MS > now.getTime()) holds[id] = h;
    else {
      spent += h.micro;
      stale.push(id);
    }
  }
  return { ...b, holds, spent, ...done(b, stale) };
}


// --- What a job does ---


// Holds a job's estimate, or refuses it and remembers what it needed. An urgent job always fits, and still counts
export function reserve(b, base, { id, micro, what, urgent = false }, now) {
  const open = closeStale(b, now);
  // The same request again is the same hold
  if (open.holds[id]) return { ok: true, b: open };
  const { left } = totals(open, base, now);
  if (open.done?.includes(id)) return { ok: true, again: true, left, b: open };
  if (micro > left && !urgent) return { ok: false, left, b: { ...open, blocked: { what, need: micro, at: now.toISOString() } } };
  return { ok: true, left: left - micro, b: { ...open, blocked: null, holds: { ...open.holds, [id]: { micro, what, at: now.toISOString() } } } };
}

// Grows a running job's hold when it is using more than it asked for
export function extend(b, base, { id, micro }, now) {
  const hold = b.holds[id];
  if (!hold) return { ok: false, unknown: true, b };
  const { left } = totals(b, base, now);
  if (micro > left) return { ok: false, left, b: { ...b, blocked: { what: hold.what, need: micro, at: now.toISOString() } } };
  return { ok: true, left: left - micro, b: { ...b, holds: { ...b.holds, [id]: { ...hold, micro: hold.micro + micro } } } };
}

// Counts what a job used and closes its hold; a second settle changes nothing
export function settle(b, { id, micro }) {
  const hold = b.holds[id];
  if (!hold) return { ok: false, unknown: true, b };
  const { [id]: _closed, ...holds } = b.holds;
  const used = micro ?? hold.micro;
  return { ok: true, used, what: hold.what, b: { ...b, holds, spent: b.spent + used, ...done(b, [id]) } };
}


// --- What the owner does ---


// Adds money to one budget until a time. An addition made while another is active joins it, and the later end applies
export function add(b, base, { micro, until }, now) {
  const t = totals(b, base, now);
  const joined = t.active ? { carried: b.carried, added: b.added + micro, until: b.until > until ? b.until : until } : { carried: t.counted, added: micro, until };
  return { ...b, ...joined, blocked: null };
}

// Why an addition can't be made, or nothing when it can. The ceiling covers every budget's additions in the month
export function refuseAdd({ micro, until, reason }, { room, month }, now) {
  if (!Number.isInteger(micro) || micro < MICRO / 4 || micro % 10_000) return "Add at least $0.25, in whole cents.";
  if (micro > room) return `This month's additions can take $${(room / MICRO).toFixed(2)} more.`;
  const end = Date.parse(until);
  if (!Number.isFinite(end) || end < now.getTime() + 10 * 60 * 1000) return "Choose an end at least 10 minutes away.";
  if (end > monthEnd(month).getTime()) return "An addition ends with the month at the latest.";
  if (typeof reason !== "string" || reason.trim().length < 3 || reason.length > 200) return "Say why, in 3 to 200 characters.";
  return undefined;
}

// Spending so far carried to the end of the month at the same daily pace, counted from the meter's first day
export function forecast(spent, since, month, now) {
  const from = Math.max(Date.parse(since), Date.parse(`${month}-01T00:00:00Z`));
  // A day at least, so one early job isn't read as a monthly pace
  const days = Math.max(1, (now.getTime() - from) / DAY_MS);
  return Math.round(spent + (spent / days) * Math.max(0, (monthEnd(month).getTime() - now.getTime()) / DAY_MS));
}

// Enough for the job that was refused and a fifth more, up to the next quarter; $1 when nothing is waiting
export function suggest(blocked, left, room) {
  const quarter = MICRO / 4;
  const want = blocked ? Math.max(quarter, Math.ceil(((blocked.need - left) * 1.2) / quarter) * quarter) : MICRO;
  return Math.min(want, Math.floor(room / quarter) * quarter);
}


// --- Against the bill ---


// Which AWS services each kind of spending shows up under. A budget can't have cost more than its services billed
export const BILLED = {
  replays: { dev: true, services: ["Amazon DynamoDB", "Amazon API Gateway", "AWS Lambda"] },
  deploys: { dev: true, services: ["Amazon Simple Storage Service", "Amazon CloudFront"] },
  evals: { dev: false, services: ["Bedrock"] },
};

// `rows` are { service, dev, micro } for the days compared; `metered` is what the meter counted on those days
export function reconcile(metered, rows) {
  const out = {};
  for (const [id, { dev, services }] of Object.entries(BILLED)) {
    const billed = rows.filter((r) => (!dev || r.dev) && services.some((s) => r.service === s || (s === "Bedrock" && r.service.includes("Bedrock")))).reduce((sum, r) => sum + r.micro, 0);
    const counted = metered[id] ?? 0;
    // Nothing billed can mean the bill isn't in yet, so only a real, smaller bill lowers the count
    out[id] = { billed, metered: counted, correction: billed > 0 && counted > billed ? billed - counted : 0 };
  }
  return out;
}
