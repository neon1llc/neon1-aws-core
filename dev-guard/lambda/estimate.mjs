// dev-guard/lambda/estimate.mjs - What dev's usage costs so far today and this month, from usage counts.
// Pure functions: the AWS calls live in index.mjs. Rates are us-east-1 list prices, checked against the
// price list on 2026-12-23.


// Dollars for one unit, and the units AWS gives free each month
export const RATES = {
  tableReads: { usd: 0.125e-6, free: 0 },
  tableWrites: { usd: 0.625e-6, free: 0 },
  apiRequests: { usd: 1e-6, free: 0 },
  lambdaRequests: { usd: 0.2e-6, free: 1e6 },
  lambdaGbSeconds: { usd: 16.6667e-6, free: 400e3 },
  cdnRequests: { usd: 1e-6, free: 10e6 },
};

// Dollars for a month's units after the free ones
const charged = (kind, units) => Math.max(0, units - RATES[kind].free) * RATES[kind].usd;

// `usage` is { kind: { today, month } }, where month includes today
export function estimate(usage) {
  const byKind = {};
  let today = 0;
  let month = 0;
  for (const [kind, used] of Object.entries(usage)) {
    const all = charged(kind, used.month);
    byKind[kind] = all - charged(kind, used.month - used.today);
    today += byKind[kind];
    month += all;
  }
  return { today, month, byKind };
}

// The alerts now due: each daily amount passed, and the month's limit, once a day each
export function alerts({ today, month }, { day, month: monthLimit, told = [] }) {
  return [...day.filter((at) => today >= at), ...(month >= monthLimit ? ["month"] : [])].filter((at) => !told.includes(at));
}

// The month's limit: its own when it has one, otherwise the usual
export const limitFor = (month, limits) => limits[month] ?? limits.default;

// The largest costs today, in words
export function largest(byKind) {
  const words = { tableReads: "database reads", tableWrites: "database writes", apiRequests: "API requests", lambdaRequests: "function calls", lambdaGbSeconds: "function time", cdnRequests: "page requests" };
  return Object.entries(byKind).filter(([, usd]) => usd >= 0.01).sort((a, b) => b[1] - a[1]).slice(0, 3)
    .map(([kind, usd]) => `${words[kind]} $${usd.toFixed(2)}`).join(", ");
}
