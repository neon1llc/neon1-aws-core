// site/functions/maintenance-files.js - CloudFront Function that serves the maintenance page's two files, maintenance.css
// and maintenance.js (the page is maintenance.js in this folder). The site's policy allows no inline styles or scripts, and
// a function holds 10 KB, so they are files with a function of their own.


// On the site's tokens. The first screen is the bar, the tape, and the section; the footer starts right below it
var CSS = `:root{--tape:2.25rem}:root:not([data-effects=matrix]){--mono:var(--sans)}*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font:var(--fs-base)/1.6 var(--sans);-webkit-text-size-adjust:100%}
:focus-visible{outline:2px solid var(--focus);outline-offset:2px;border-radius:.375rem}[hidden]{display:none!important}
.tape{position:relative;z-index:2;display:flex;align-items:center;height:var(--tape);overflow:hidden;background:#ffc91f;color:#14110a;box-shadow:0 .125rem .5rem rgb(0 0 0/.28);user-select:none;-webkit-user-select:none}
.tape b{flex:none;padding:0 1.25rem;font:800 1rem/1 var(--sans);letter-spacing:.14em;text-transform:uppercase}
.tape i{flex:none;align-self:stretch;width:7.5rem;background:repeating-linear-gradient(-45deg,#14110a 0 .75rem,#ffc91f .75rem 1.5rem)}
main{min-height:calc(100svh - var(--top,6.5rem));display:flex;flex-direction:column;align-items:center;justify-content:center;gap:var(--sp-6);padding:var(--sp-6) var(--sp-4)}
.mark{position:relative;z-index:2;margin:0;line-height:0;width:min(44rem,100%,80svh)}
.mark svg{width:100%;overflow:visible;fill:none;stroke-width:2.4;stroke-linecap:round;stroke-linejoin:round}
.t0,.star{--c:var(--accent)}.t1{--c:color-mix(in srgb,var(--accent) 72%,var(--bg))}.t2{--c:color-mix(in srgb,var(--accent) 48%,var(--bg))}
:root[data-faulty] :is(.t0,.t1,.t2,.star):not(.lit){--c:color-mix(in srgb,var(--accent) 24%,var(--bg))}:root[data-faulty] .lit{--c:var(--accent)}
.mark path{stroke:var(--c)}.mark .star{fill:var(--c);stroke:none}:root[data-pair-mode=dark] .lit{filter:drop-shadow(0 0 1.5px var(--accent))}
.card{position:relative;z-index:2;width:min(34rem,100%);padding:var(--sp-5) var(--sp-5) var(--sp-4);text-align:center;border-radius:var(--r-lg);background:var(--panel);border:1px solid var(--line-strong);box-shadow:var(--lift-1)}
[data-rain-screen] .card{background:rgb(13 2 8/.8);border-color:rgb(0 255 65/.16)}
h2{margin:var(--sp-4) 0 0;padding-top:var(--sp-4);border-top:1px solid var(--line);font:600 var(--fs-xl)/1.3 var(--mono)}p{margin:var(--sp-2) 0 0;text-wrap:balance}.card>p:first-child{margin:0}.why{color:var(--muted)}
dl{display:flex;flex-wrap:wrap;justify-content:center;gap:var(--sp-2) var(--sp-6);margin:var(--sp-3) 0 0}
dt{font-size:var(--fs-sm);color:var(--muted)}dd{margin:0;font-weight:600}.late{font-weight:600}
.links{color:var(--muted)}.links a{display:inline-flex;align-items:center;min-height:2.75rem;padding:0 var(--sp-2);color:var(--accent);font-weight:600;text-decoration:none}
.links a::after{content:"";width:.7em;height:.7em;margin-left:.18em;background:currentColor;mask:url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16' fill='none' stroke='black' stroke-width='2.2' stroke-linecap='round' stroke-linejoin='round'%3E%3Cpath d='M3.8 12.2 12 4M5.2 4H12v6.8'/%3E%3C/svg%3E") center/contain no-repeat}
@media(min-width:48rem){:root{--tape:2.75rem}}
@media(max-width:30rem){main{gap:var(--sp-5);padding-top:var(--sp-5)}dl{display:grid;gap:var(--sp-1)}dl div{display:grid;grid-template-columns:3rem auto;justify-content:center;align-items:baseline;gap:var(--sp-3);text-align:left}}`;


// The logo's own motion (each track brightens in turn, inner to outer, and dims as the next starts; brand/neon1-brand.mjs in
// neon1-site) as a sign with a bad connection. Every time is random within its step's range, in milliseconds. No second ever
// holds more than three flashes (WCAG 2.3.1), and the logo is still and fully lit for anyone who asked for less motion.
// The script also ends the window's words on a page left open past it
var JS = `const root = document.documentElement, $ = (s) => document.querySelector(s), rand = ([a, b]) => a + Math.random() * (b - a);
const FADE = [140, 300], BLINKS = [1, 4], OFF = [40, 110], ON = [70, 260], HOLD = [600, 1300], REST = [150, 500];
const less = matchMedia("(prefers-reduced-motion: reduce)"), still = () => less.matches || root.dataset.motion === "off";
const wait = (ms) => new Promise((r) => setTimeout(r, ms)), tracks = [".t0", ".t1", ".t2"].map($), star = $(".star");
const flashes = [];
// Waits until a flash now would be at most the third within a second
async function room() {
  const t = performance.now(), third = flashes[flashes.length - 3];
  if (third !== undefined && t - third < 1050) await wait(1050 - (t - third));
  flashes.push(performance.now()); if (flashes.length > 3) flashes.shift();
}
async function line(track, first) {
  const parts = first ? [track, star] : [track], lit = (on) => parts.forEach((p) => p.classList.toggle("lit", on));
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
    for (let i = 0; i < 3 && !still(); i++) await line(tracks[i], i === 0);
    await wait(rand(REST));
  }
}
if (star) run();
// The bar's height follows the screen and the reader's size setting, so the section starts wherever the tape really ends
const fit = () => root.style.setProperty("--top", $("main").getBoundingClientRect().top + scrollY + "px");
fit(); new ResizeObserver(fit).observe(document.body);
const times = $("dl"), late = $(".late"), start = Date.now();
const over = () => { if (times && Date.now() - start >= 1e3 * times.dataset.left) { times.hidden = true; late.hidden = false; } };
setInterval(over, 3e4); document.addEventListener("visibilitychange", over);`;


function handler(event) {
  var css = /\.css$/.test(event.request.uri), found = css || /\.js$/.test(event.request.uri);
  return { statusCode: found ? 200 : 404, statusDescription: found ? "OK" : "Not Found", headers: {
    "content-type": { value: (css ? "text/css" : found ? "text/javascript" : "text/plain") + "; charset=utf-8" }, "cache-control": { value: "no-store" },
  }, body: { encoding: "text", data: css ? CSS : found ? JS : "Not found" } };
}
