// site/functions/amplify-path.js - CloudFront Function for neon1.tech/amplify/v1/*, the visitor-monitoring
// collector (neon1-amplify). Only its public routes pass, under the API's own /v1 path; anything
// else under /amplify answers 404 without reaching the API. With the standby switch on it answers 503.

import cf from 'cloudfront';


const kvs = cf.kvs();


// The collector's public routes; owner routes stay reachable only on the API's own domain
const ROUTES = { "/amplify/v1/consent": true, "/amplify/v1/events": true, "/amplify/v1/visit": true, "/amplify/v1/replay": true, "/amplify/v1/choice": true, "/amplify/v1/device": true, "/amplify/v1/device/code": true };


// 503 in standby, 404 off those routes, otherwise the request with /amplify removed
function handler(event) {
  const request = event.request;
  if (!ROUTES[request.uri]) return answer(404, "not_found");
  return kvs.get("standby").then(
    function (v) { return v === "on" ? answer(503, "standby") : route(request); },
    function () { return route(request); }
  );
}


// The API's own path for the route
function route(request) {
  request.uri = request.uri.slice(8);
  return request;
}


// A short JSON body, never cached
function answer(status, code) {
  return {
    statusCode: status,
    statusDescription: status === 404 ? "Not Found" : "Service Unavailable",
    headers: {
      "content-type": { value: "application/json" },
      "cache-control": { value: "no-store" }
    },
    body: JSON.stringify({ error: code })
  };
}
