// site/functions/standby-guard.js - CloudFront Function for the APIs behind neon1.tech (/1NEON/api/*
// /chat/api/*, and /bright/api/*). With the standby switch on, or a product's maintenance switch, they answer 503
// instead of reaching their backends; otherwise the request passes untouched. Both switches are keys in the release store.

import cf from 'cloudfront';


const kvs = cf.kvs();


// Whether a switch value is a standby screen (the same values as site-router.js)
function isOn(v) {
  return v === "on";
}


// 503 while standby is on, or while the path's product is under maintenance ("on" in its "maintenance:<product>" key,
// scripts/maintenance.sh); the request untouched otherwise, or when the store can't answer
async function handler(event) {
  const path = event.request.uri.split("/")[1], name = path === "chat" ? "neo" : path;
  let standby = "", closed = false;
  try { standby = await kvs.get("standby"); } catch (e) { /* no key: off */ }
  if (isOn(standby)) return down({ error: "standby" });
  try { const kept = await kvs.get("maintenance:" + name); closed = JSON.parse(kept).on === true; } catch (e) { /* no key, or not JSON: off */ }
  return closed ? down(name === "neo" ? { error: "Neo is under maintenance. Try again later.", code: "maintenance" } : { error: "maintenance", message: "Under maintenance. Try again later." }) : event.request;
}


// A short JSON body, never cached, in the shape each product's page reads: Neo shows "error", 1NEON and bright "message"


function down(body) {
  return {
    statusCode: 503,
    statusDescription: "Service Unavailable",
    headers: {
      "content-type": { value: "application/json" },
      "cache-control": { value: "no-store" },
      "retry-after": { value: "3600" },
    },
    body: { encoding: "text", data: JSON.stringify(body) },
  };
}
