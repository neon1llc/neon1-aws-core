// site/functions/maintenance-files.js - CloudFront Function that serves the maintenance page's two files, maintenance.css
// and maintenance.js (the page is maintenance.js in this folder). The site's policy allows no inline styles or scripts, and
// a function holds 10 KB, so they are files with a function of their own.


// Four themes draw a short line under a card's first heading, at its left edge (pairs.css, data-rule); these headings are
// centered, so a card here has none.
// On the site's tokens. The first screen is the bar, the stripe, and the section; the footer
// starts right below it. The stripe is 1NEON's old read-only bar (its styles.css, .readonly-bar, until December 9, 2026)
const CSS = `:root:not([data-effects=matrix]){--mono:var(--sans)}*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font:var(--fs-base)/1.6 var(--sans);-webkit-text-size-adjust:100%}
:focus-visible{outline:2px solid var(--focus);outline-offset:2px;border-radius:.375rem}[hidden]{display:none!important}
.tape{--a:#ffe1a8;--b:#ffd98f;position:relative;z-index:2;display:flex;flex-wrap:wrap;align-items:center;justify-content:center;gap:0 var(--sp-2);min-height:3rem;margin:0;padding:var(--sp-2) var(--sp-4);text-align:center;font:var(--fs-ui)/1.4 var(--mono);color:#3b2600;background:repeating-linear-gradient(-45deg,var(--a) 0 12px,var(--b) 12px 24px);border-bottom:1px solid #e0b25a}
:root[data-pair-mode=dark] .tape,[data-rain-screen] .tape{--a:color-mix(in srgb,var(--amber) 14%,var(--bg));--b:color-mix(in srgb,var(--amber) 24%,var(--bg));color:var(--text);border-color:var(--amber)}
main{min-height:calc(100svh - var(--top,6.5rem));display:flex;flex-direction:column;align-items:center;justify-content:center;gap:var(--sp-6);padding:var(--sp-6) var(--sp-4)}
.mark{position:relative;z-index:2;margin:0;line-height:0;width:min(48rem,100%,90svh)}
.mark svg{width:100%;overflow:visible;fill:none;stroke-linecap:round;stroke-linejoin:round}
.t0,.star{--c:var(--accent)}.t1{--c:color-mix(in srgb,var(--accent) 72%,var(--bg))}.t2{--c:color-mix(in srgb,var(--accent) 48%,var(--bg))}.t3{--c:color-mix(in srgb,var(--accent) 32%,var(--bg))}
:root[data-faulty] :is(.t0,.t1,.t2,.t3,.star):not(.lit){--c:color-mix(in srgb,var(--accent) 24%,var(--bg))}:root[data-faulty] .lit{--c:var(--accent)}
.mark :is(path,circle){stroke:var(--c)}.mark .star{fill:var(--c);stroke:none}:root[data-pair-mode=dark] .lit{filter:drop-shadow(0 0 1.5px var(--accent))}
.icon{width:auto;text-align:center;font:600 var(--fs-3xl,2.25rem)/1.2 var(--mono)}.icon svg{display:block;width:min(15rem,30svh);margin:0 auto var(--sp-4)}.icon.small{width:auto;font-size:var(--fs-xl)}.icon.small svg{width:5rem;margin-bottom:var(--sp-2)}
.under,.card{position:relative;z-index:2;width:min(36rem,100%);text-align:center}
.card{padding:var(--sp-6) var(--sp-5);border-radius:var(--r-lg);background:var(--panel);border:1px solid var(--line-strong);box-shadow:var(--lift-1)}
.card>*::after{content:none!important}[data-rain-screen] .card{background:rgb(13 2 8/.8);border-color:rgb(0 255 65/.16)}
.small{width:min(13rem,60%)}form.card{width:min(28rem,100%);margin-top:calc(-1*var(--sp-3));padding:var(--sp-6) var(--sp-5) var(--sp-4)}.card h2:first-child{margin:0;padding:0;border:0;font-size:var(--fs-2xl)}
label{display:block;margin:var(--sp-5) 0 var(--sp-2);text-align:left;font-weight:600}input,button{width:100%;min-height:2.75rem;font:inherit;border-radius:var(--r-md)}
input{padding:0 var(--sp-3);font-size:max(1rem,var(--fs-base));color:inherit;background:var(--bg);border:1px solid var(--line-strong)}button{margin-top:var(--sp-4);font-weight:600;color:var(--accent-ink);background:var(--accent);border:0;cursor:pointer}
.said{min-height:1.6em}.card h1{margin:0;font:600 var(--fs-2xl)/1.3 var(--mono)}h2{margin:var(--sp-5) 0 0;padding-top:var(--sp-5);border-top:1px solid var(--line);font:600 var(--fs-lg)/1.3 var(--mono)}
main p{margin:var(--sp-2) 0 0;text-wrap:balance}.why{color:var(--muted)}
main .links{margin-top:var(--sp-4);color:var(--muted)}.links a{display:inline-flex;align-items:center;min-height:2.75rem;margin:0 var(--sp-2);color:var(--accent);font-weight:600;text-decoration:underline;text-decoration-thickness:1px;text-underline-offset:.25em}
.links .out{text-decoration:none}.links .out::after{content:"";width:.7em;height:.7em;margin-left:.18em;background:currentColor;mask:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' fill='none' stroke='black' stroke-width='2.2' stroke-linecap='round' stroke-linejoin='round'%3E%3Cpath d='M3.8 12.2 12 4M5.2 4H12v6.8'/%3E%3C/svg%3E") center/contain no-repeat}`;


// The logo's own motion (each track brightens in turn, inner to outer, and dims as the next starts; brand/neon1-brand.mjs in
// neon1-site) as a sign with a bad connection. Every time is random within its step's range, in milliseconds. No second ever
// holds more than three flashes (WCAG 2.3.1), and the logo is still and fully lit for anyone who asked for less motion.
// The script also ends the window's words on a page left open past it
const JS = `const root = document.documentElement, $ = (s) => document.querySelector(s), rand = ([a, b]) => a + Math.random() * (b - a);
const FADE = [140, 300], BLINKS = [1, 4], OFF = [40, 110], ON = [70, 260], HOLD = [600, 1300], REST = [150, 500];
const less = matchMedia("(prefers-reduced-motion: reduce)"), still = () => less.matches || root.dataset.motion === "off";
const wait = (ms) => new Promise((r) => setTimeout(r, ms)), tracks = [".t0", ".t1", ".t2", ".t3"].map($).filter(Boolean), star = $(".star");
const flashes = [];
// Waits until a flash now would be at most the third within a second
async function room() {
  const t = performance.now(), third = flashes[flashes.length - 3];
  if (third !== undefined && t - third < 1050) await wait(1050 - (t - third));
  flashes.push(performance.now()); if (flashes.length > 3) flashes.shift();
}
async function line(track, first) {
  const parts = first && star ? [track, star] : [track], lit = (on) => parts.forEach((p) => p.classList.toggle("lit", on));
  await room();
  const ms = rand(FADE), color = (p) => getComputedStyle(p)[p === star ? "fill" : "stroke"], dim = parts.map(color);
  lit(true);
  parts.forEach((p, i) => p.animate({ [p === star ? "fill" : "stroke"]: [dim[i], color(p)] }, { duration: ms, easing: "ease-out" }));
  await wait(ms + rand(ON));
  for (let n = Math.floor(rand(BLINKS)); n > 0; n--) { await room(); lit(false); await wait(rand(OFF)); lit(true); await wait(rand(ON)); }
  await wait(rand(HOLD)); lit(false);
}
async function run() {
  for (;;) {
    if (still() || document.hidden) { delete root.dataset.faulty; await wait(500); continue; }
    root.dataset.faulty = "";
    for (let i = 0; i < tracks.length && !still(); i++) await line(tracks[i], i === 0);
    await wait(rand(REST));
  }
}
const form = $("form");
if (form) form.addEventListener("submit", (e) => { e.preventDefault(); $(".said").textContent = "Read-only login isn't open during this maintenance. Nothing was sent."; });
else if (tracks.length) run();
// The bar's height follows the screen and the reader's size setting, so the section starts wherever the tape really ends
const fit = () => root.style.setProperty("--top", $("main").getBoundingClientRect().top + scrollY + "px");
fit(); new ResizeObserver(fit).observe(document.body);
const start = Date.now(), over = () => document.querySelectorAll(".when").forEach((w) => {
  if (Date.now() - start >= 1e3 * w.dataset.left) { w.hidden = true; w.nextElementSibling.hidden = false; }
});
setInterval(over, 3e4); document.addEventListener("visibilitychange", over);`;


function handler(event) {
  const css = /\.css$/.test(event.request.uri), found = css || /\.js$/.test(event.request.uri);
  return { statusCode: found ? 200 : 404, statusDescription: found ? "OK" : "Not Found", headers: {
    "content-type": { value: (css ? "text/css" : found ? "text/javascript" : "text/plain") + "; charset=utf-8" }, "cache-control": { value: "no-store" },
  }, body: { encoding: "text", data: css ? CSS : found ? JS : "Not found" } };
}
