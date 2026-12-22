// test_pck_brotli.mjs -- #336: game.pck.js serves a brotli full GET, and keeps
// Range on the RAW pack (Range + Content-Encoding is invalid). Drives the real
// onRequest with fake R2 objects, no mocks of the function itself.
import { onRequest } from "../../functions/game/game.pck.js";

const fakeObj = (tag) => ({ body: "BODY", httpEtag: '"' + tag + '"', etag: tag, size: 100, range: null });
const bucket = (objects) => ({ get: async (k) => objects[k] || null, head: async (k) => objects[k] || null });

async function call(headers, objects) {
const request = new Request("https://site/game/game.pck?v=abc", { headers });
const ctx = {
request,
env: {
R2_GAME_WASM: bucket(objects),
ASSETS: { fetch: async () => new Response("x", { status: 404 }) },
},
};
return onRequest(ctx);
}

let ok = true;
const check = (label, cond) => {
console.log((cond ? "PASSED: " : "FAILED: ") + label);
ok = ok && cond;
};

let r = await call({ "accept-encoding": "gzip, br" }, { "game.pck.br": fakeObj("br"), "game.pck": fakeObj("raw") });
check("full GET + br serves Content-Encoding: br + Vary", r.status === 200 && r.headers.get("content-encoding") === "br" && r.headers.get("vary") === "Accept-Encoding");

r = await call({ "accept-encoding": "br", range: "bytes=0-9" }, { "game.pck.br": fakeObj("br"), "game.pck": fakeObj("raw") });
check("Range request stays RAW (no Content-Encoding)", r.status !== 500 && r.headers.get("content-encoding") === null);

r = await call({ "accept-encoding": "br" }, { "game.pck": fakeObj("raw") });
check("no .br uploaded -> raw fallback", r.status === 200 && r.headers.get("content-encoding") === null);

r = await call({ "accept-encoding": "gzip" }, { "game.pck.br": fakeObj("br"), "game.pck": fakeObj("raw") });
check("client without br -> raw", r.headers.get("content-encoding") === null);

console.log("--- RESULTS: " + (ok ? "PASSED" : "FAILED"));
process.exit(ok ? 0 : 1);
