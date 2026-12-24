// dev-guard/lambda/pool.mjs - When a shared pool, such as free AI use, alerts the phone, and what it says.

const usd = (dollars) => `$${dollars.toFixed(2)}`;

// The apps refuse a call when what's left can't cover the most it could cost, so a pool stops a cent or two short of its limit
const OUT = 0.02;

// The alert now due, or nothing. "low" at 80% and "out" are each sent once a month; running out also settles "low", so a
// pool that empties in one jump sends one alert. `marks` is what to remember as sent
export function poolAlert(name, { spent, limit, told = [] }) {
  if (limit <= 0) return undefined;
  const used = `${usd(spent)} of ${usd(limit)} used this month`;
  if (limit - spent < OUT) {
    return told.includes("out") ? undefined : { marks: ["low", "out"], title: `${name} has run out: ${used}`, text: "Free AI calls on dev are refused when they need more than what's left. Paid credit still works. Add budget in admin." };
  }
  if (spent < limit * 0.8 || told.includes("low") || told.includes("out")) return undefined;
  return { marks: ["low"], title: `${name} at ${Math.floor((spent / limit) * 100)}%: ${used}`, text: `It pauses on dev at ${usd(limit)}. Paid credit keeps working. Add budget in admin.` };
}
