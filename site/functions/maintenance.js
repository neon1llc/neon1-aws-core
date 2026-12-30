// site/functions/maintenance.js - CloudFront Function that answers every address of a neon1 product with its
// maintenance page: 503, Retry-After, never cached, never indexed. A product is under maintenance while its path is
// routed here (site/maintenance.tf), or while its switch is on (scripts/maintenance.sh). Its text and window are below; the "maintenance:<product>" key in the release store
// changes any of them at once (scripts/maintenance.sh). Once the window is over the page says the work is taking longer.
// /maintenance/ explains a window and lists what is scheduled.
// The bar, footer, and background are the site's own (/shared/site-frame.js), as on every sign-in page. The page's styles and
// the logo's flicker come from maintenance-files.js, which has its own 10 KB. Terraform leaves comment lines out of both

import cf from 'cloudfront';
const kvs = cf.kvs();


const CALL = ["book a call", "https://calendly.com/book-neon1/initial"], INFO = ["neon1 maintenance", "/maintenance/"];

// neon1's own mark, four nested tracks per letter (neon1-site brand/brand.json, neon1)
const NEON1 = '<svg viewBox="4.2 4.2 55.6 57.6" stroke-width=3.6 aria-hidden=true><path class=t3 d="M6 6a24 24 0 0 1 24 24v30M34 6a24 24 0 0 1 24 24v30"/><path class=t2 d="M6 12a18 18 0 0 1 18 18v30M34 12a18 18 0 0 1 18 18v30"/>' +
  '<path class=t1 d="M6 18a12 12 0 0 1 12 12v30M34 18a12 12 0 0 1 12 12v30"/><path class=t0 d="M6 24a6 6 0 0 1 6 6v30M34 24a6 6 0 0 1 6 6v30"/></svg>';

// Times are Eastern, written with their offset. A product with no window here gets one from scripts/maintenance.sh.
// A reason is optional, and shows under the detail line.
// login gives its page the read-only login, for a product people sign in to; unlisted keeps it off /maintenance/.
// The marks are from neon1-site brand/brand.json
const PRODUCTS = {
  neon1: { about: "Independent engineering and technology consulting.", mark: NEON1 },
  "1NEON": {
    about: "neon1's client portal, for projects, agreements, invoices, and messages.", login: true,
    mark: '<svg viewBox="2 2 60 60" stroke-width=4 aria-hidden=true><circle class=t3 cx=32 cy=32 r=28 /><circle class=t2 cx=32 cy=32 r=20 /><circle class=t1 cx=32 cy=32 r=12 /><circle class=t0 cx=32 cy=32 r=4 /></svg>',
  },
  neo: { name: "Neo", about: "neon1's assistant, for questions about neon1 and its work.", mark: NEON1 },
  admin: {
    name: "neon1 admin", about: "neon1's own workspace.", login: true, unlisted: true,
    mark: '<svg viewBox="1.2 1.2 61.6 61.6" stroke-width=3.6 aria-hidden=true><path class=t2 d="M26.56 10.17L27.71 3.32A29 29 0 0 1 36.29 3.32L37.44 10.17A22.5 22.5 0 0 1 43.59 12.71L49.25 8.69A29 29 0 0 1 55.31 14.75L51.29 20.41A22.5 22.5 0 0 1 53.83 26.56L60.68 27.71A29 29 0 0 1 60.68 36.29L53.83 37.44A22.5 22.5 0 0 1 51.29 43.59L55.31 49.25A29 29 0 0 1 49.25 55.31L43.59 51.29A22.5 22.5 0 0 1 37.44 53.83L36.29 60.68A29 29 0 0 1 27.71 60.68L26.56 53.83A22.5 22.5 0 0 1 20.41 51.29L14.75 55.31A29 29 0 0 1 8.69 49.25L12.71 43.59A22.5 22.5 0 0 1 10.17 37.44L3.32 36.29A29 29 0 0 1 3.32 27.71L10.17 26.56A22.5 22.5 0 0 1 12.71 20.41L8.69 14.75A29 29 0 0 1 14.75 8.69L20.41 12.71A22.5 22.5 0 0 1 26.56 10.17Z"/><path class=t1 stroke-width=2.8 d="M20 22.5a10.5 10.5 0 0 1 10.5 10.5v9.5M33.5 22.5a10.5 10.5 0 0 1 10.5 10.5v9.5"/><path class=t0 stroke-width=2.8 d="M20 28a5 5 0 0 1 5 5v9.5M33.5 28a5 5 0 0 1 5 5v9.5"/></svg>',
  },
  bright: {
    from: "2026-12-28T16:00-05:00",
    until: "2026-12-29T04:00-05:00",
    about: "Courses in math, physics, electromagnetism, coding, and computer logic, and one-on-one tutoring.",
    login: true, wordmark: true,
    // The wordmark, three nested tracks and a star (bright-wordmark). t0 is the inner track
    mark: '<svg viewBox="-3 -4 163 70" stroke-width=2.4 role=img aria-label=bright>' +
      '<path class=t2 d="M0 6V30a14 14 0 1 0 28 0a14 14 0 1 0 -28 0M34 44V30a14 14 0 0 1 14 -14M68 30a14 14 0 1 0 28 0a14 14 0 1 0 -28 0M96 16V48A14 14 0 0 1 69.88 55M102 6V44M102 30a14 14 0 0 1 28 0V44M142 8V30a14 14 0 0 0 14 14M54 16V44M136 24H156"/>' +
      '<path class=t1 d="M4 6V30a10 10 0 1 0 20 0a10 10 0 1 0 -20 0M38 44V30a10 10 0 0 1 10 -10M72 30a10 10 0 1 0 20 0a10 10 0 1 0 -20 0M92 16V48A10 10 0 0 1 73.34 53M106 6V44M106 30a10 10 0 0 1 20 0V44M146 8V30a10 10 0 0 0 10 10M58 16V44M136 20H156"/>' +
      '<path class=t0 d="M8 6V30a6 6 0 1 0 12 0a6 6 0 1 0 -12 0M42 44V30a6 6 0 0 1 6 -6M76 30a6 6 0 1 0 12 0a6 6 0 1 0 -12 0M88 16V48A6 6 0 0 1 76.8 51M110 6V44M110 30a6 6 0 0 1 12 0V44M150 8V30a6 6 0 0 0 6 6M62 16V44M136 16H156"/>' +
      '<path class=star d="M58 -1.2Q59.612 3.388 64.2 5Q59.612 6.612 58 11.2Q56.388 6.612 51.8 5Q56.388 3.388 58 -1.2Z"/></svg>',
  },
};


// "2026-12-29T04:00-05:00" as milliseconds, or NaN
function at(iso) {
  const m = /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)-0([45]):00$/.exec(iso);
  return m ? Date.UTC(+m[1], m[2] - 1, +m[3], +m[4] + +m[6], +m[5]) : NaN;
}


// The window as a person reads it: Dec 28, 4 PM to Dec 29, 2026, 4 AM ET
function range(from, until) {
  function part(iso) {
    const m = /^(\d+)-(\d+)-(\d+)T(\d+):(\d+)/.exec(iso), h = +m[4];
    return { day: "JanFebMarAprMayJunJulAugSepOctNovDec".substr(m[2] * 3 - 3, 3) + " " + +m[3], year: m[1], time: (h % 12 || 12) + (m[5] === "00" ? "" : ":" + m[5]) + (h < 12 ? " AM" : " PM") };
  }
  const a = part(from), b = part(until), sameYear = a.year === b.year;
  if (sameYear && a.day === b.day) return a.day + ", " + a.year + ", " + a.time + " to " + b.time + " ET";
  return a.day + (sameYear ? "" : ", " + a.year) + ", " + a.time + " to " + b.day + ", " + b.year + ", " + b.time + " ET";
}


function text(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/"/g, "&quot;"); }


function reply(status, words, type, body, more) {
  const headers = { "content-type": { value: type + "; charset=utf-8" }, "cache-control": { value: "no-store" }, "x-robots-tag": { value: "noindex" } };
  for (const k in more) headers[k] = { value: more[k] };
  return { statusCode: status, statusDescription: words, headers: headers, body: { encoding: "text", data: body } };
}


// The frame both pages share: the site's bar and footer around a stripe, if any, and a section that fills the screen
function shell(title, about, product, base, stripe, main) {
  return '<!doctype html><html lang=en><head><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1,viewport-fit=cover"><meta name=darkreader-lock>' +
    "<title>" + title + '</title><meta name=robots content=noindex><meta name=description content="' + text(about) + '"><link rel=icon href=/favicon.svg>' +
    "<link rel=stylesheet href=/shared/neon1.css><link rel=stylesheet href=/shared/pairs.css><link rel=stylesheet href=" + base + "maintenance.css>" +
    "<script type=module src=/shared/site-frame.js blocking=render></script><script type=module src=" + base + "maintenance.js blocking=render></script>" +
    "</head><body><n1-frame product=" + product.toLowerCase() + " landing>" + stripe + "<main id=main>" + main + "</main></n1-frame></body></html>";
}


// lowercase links between backslashes, as in the site's footer: a line under neon1's own, an arrow on the rest
function anchors(list, between) {
  return list.map(function (l) {
    return '<a href="' + text(l[1]) + '"' + (/^https/.test(l[1]) ? " class=out target=_blank rel=noopener" : /^mailto/.test(l[1]) ? " class=out" : "") + ">" + text(l[0]) + "</a>";
  }).join(between);
}


function links(list) { return "<p class=links data-landing-quiet>" + anchors(list, "<span aria-hidden=true>\\</span>") + "</p>"; }


// The window's words, and the ones that take their place when it ends. A window that can't be read counts as over, so no
// wrong time is ever shown
function when(p, now) {
  const left = Math.ceil((at(p.until) - now) / 1000), open = left > 0 && at(p.from) > 0;
  return { left: open ? left : 0, html: (open ? "<span class=when data-left=" + left + ">" + range(p.from, p.until) + "</span>" : "") +
    "<span class=late role=status" + (open ? " hidden" : "") + ">This work is taking longer than planned.</span>" };
}


function why(p) { return p.reason ? "<p class=why>" + text(p.reason) + "</p>" : ""; }


// Every address of a product shows this, except the sign-in of a product that has one: that shows its read-only login.
// No read-only sign-in exists yet, so the form sends and keeps nothing (its field has no name), and says it isn't open
function page(name, p, base, now, login) {
  const w = when(p, now), title = p.name || name;
  function mark() { return '<h1 class="mark' + (p.wordmark ? "" : " icon") + '" data-landing-quiet>' + p.mark + (p.wordmark ? "" : "<span>" + title + "</span>") + "</h1>"; }
  function down(what, main) {
    return reply(503, "Service Unavailable", "text/html", shell(title + " · " + what, p.about, name, base, "<p class=tape><strong>" + title + " maintenance.</strong> " + w.html + "</p>", main), { "retry-after": String(w.left || 3600) });
  }
  // The read-only login is the box every neon1 login uses; the frame brings its styles (neon1-site docs/DESIGN.md "The login box")
  if (login && p.login) return down("read-only login",
    '<section class=n1-login data-landing-center><h1 class=n1-logo aria-label="' + title + '" data-landing-quiet>' + p.mark + "</h1><h2 class=n1-name>Read-only login</h2><p class=n1-lead>For existing users during maintenance.</p>" +
    '<form><div class=n1-field><label for=email>Email address</label><input id=email type=email required autocomplete=username></div><button class=n1-go>Continue</button><p class="n1-hint said" role=status></p></form></section>' +
    '<nav class=n1-links aria-label="Public pages" data-landing-quiet>' + anchors([INFO, CALL], "") + "</nav>");
  return down("scheduled maintenance",
    mark() + "<div class=under data-landing-center data-landing-quiet><p>" + text(p.about).replace(/-/g, "-&#8288;") + "</p>" + why(p) + links([INFO, p.login ? ["read-only login", base + "signin/"] : CALL]) + "</div>");
}


// What a window means, what is scheduled, and how to reach neon1
function overview(list, now) {
  return reply(200, "OK", "text/html", shell("neon1 maintenance", "Scheduled maintenance on neon1's products.", "neon1", "/maintenance/", "",
    "<div class=card data-landing-center><h1>neon1 maintenance</h1><p>During a maintenance window, a neon1 product is closed while it's worked on. If the work runs long, its page says so.</p><h2>Scheduled</h2>" +
    (list.map(function (e) { return "<p><strong>" + (e.p.name || e.name) + "</strong><br>" + when(e.p, now).html + "</p>" + why(e.p); }).join("") || "<p>Nothing is scheduled.</p>") +
    "<h2>Contact</h2>" + links([CALL, ["email", "mailto:hello@neon1.tech"]]) + "</div>"));
}


function go(location) {
  return { statusCode: 302, statusDescription: "Found", headers: { location: { value: location }, "cache-control": { value: "no-store" } } };
}


// CloudFront refuses an await inside a call's arguments, so each one gets a variable first.
// A key's value in the store, or "" when it has none or the store can't answer
async function read(key) {
  try { const value = await kvs.get(key); return String(value); } catch (e) { return ""; }
}


// A product's text and window, with what the store changes laid over it
async function product(name) {
  const kept = await read("maintenance:" + name);
  let set = {};
  try { set = JSON.parse(kept) || {}; } catch (e) { /* no key, or not JSON: the text above */ }
  return Object.assign({}, PRODUCTS[name], set);
}


async function handler(event) {
  const request = event.request, host = request.headers.host ? request.headers.host.value : "";
  // One host, as everywhere on the site, and the standby switch (site-router.js) outranks this page
  if (host === "www.neon1.tech") return go("https://neon1.tech" + request.uri);
  const standby = await read("standby");
  if (host === "neon1.tech" && standby === "on") return go("https://standby.neon1.tech/0.02114327026183836867574769946219965694743118463914");
  // dev shows every product's page under /maintenance/, since its own paths hold the real thing. Only a signed-in device
  // sees it there; the cookie's presence is enough, since the page is public in production
  if (host === "dev.neon1.tech" && !(request.cookies && request.cookies.n1dev)) return reply(404, "Not Found", "text/plain", "Not found");
  if (/^\/maintenance\/?$/.test(request.uri)) {
    const list = [];
    for (const n in PRODUCTS) { const each = await product(n); if (each.until && !each.done && !each.unlisted) list.push({ name: n, p: each }); }
    return overview(list, Date.now());
  }
  const m = /^((?:\/maintenance)?\/([A-Za-z0-9]+))(\/.*)?$/.exec(request.uri), name = m && m[2];
  if (!name || !Object.prototype.hasOwnProperty.call(PRODUCTS, name)) return reply(404, "Not Found", "text/plain", "Not found");
  const p = await product(name);
  // dev shows a product with no window in bright's, to look at
  if (!p.until && host === "dev.neon1.tech") { p.from = PRODUCTS.bright.from; p.until = PRODUCTS.bright.until; }
  return page(name, p, m[1] + "/", Date.now(), /^\/signin\/?$/.test(m[3]));
}
