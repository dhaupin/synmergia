// test_staging_pack.mjs -- a staging deployment serves STAGING's pack.
//
// One R2 bucket serves both sites, so the object key is the whole isolation.
// Production reads `game.pck`; a staging deployment reads `staging/game.pck`.
// Getting it wrong one way (publishing a promote to the bare key) puts an
// unmerged build in front of players. Getting it wrong the other way (a staging
// host falling back to `game.pck`) shows a build that is not the one under test.
// Both directions are pinned here, plus the fallback that IS wanted: the engine
// binary and unchanged tiles may come from the shared key.
//
// A PREVIEW deployment has no R2 binding at all on the free tier, so the second
// half of this file pins the other door: the preview PROXIES the same path to
// the production deployment (one server-to-server fetch), and the shared
// bucket's bare key is never served to it. That is what makes a promote
// playable with no dashboard step.
//
// Drives the real onRequest of the streamed families; no mock of the functions.
// Only `fetch` is stubbed, because a preview's proxy is the thing under test.
import { onRequest as pck } from "../../functions/game/game.pck.js";
import { onRequest as wasm } from "../../functions/game/game.wasm.js";
import { onRequest as terrain } from "../../functions/game/terrain.js";

const PROD = "https://synmergia.pages.dev";
const STAGE = "https://staging.synmergia.pages.dev";

const pack = (tag) => new Uint8Array([0x47, 0x44, 0x50, 0x43, tag]);
const obj = (tag) => ({ body: pack(tag), httpEtag: '"' + tag + '"', etag: String(tag), size: 5, range: null });

const bucket = (objects) => ({
get: async (key, opts) => {
const o = objects[key] || null;
if (o && opts && opts.range) {
const from = opts.range.offset || 0;
const len = opts.range.length || o.body.length;
return { ...o, body: o.body.slice(from, from + len), range: { offset: from, length: len } };
}
return o;
},
head: async (key) => objects[key] || null,
});

const ctxFor = (url, objects) => ({
request: new Request(url),
env: { R2_GAME_WASM: bucket(objects), ASSETS: { fetch: async () => new Response("x", { status: 404 }) } },
});

const magic = async (r) => new Uint8Array(await r.arrayBuffer()).subarray(0, 5).join(",");

let ok = true;
const check = (label, cond) => {
console.log((cond ? "PASSED: " : "FAILED: ") + label);
ok = ok && cond;
};

// 1. A staging host reads staging/game.pck even when production's pack is present.
let r = await pck(ctxFor(STAGE + "/game/game.pck", { "staging/game.pck": obj(0xa1), "game.pck": obj(0xb2) }));
check("staging host -> staging/game.pck", r.status === 200 && (await magic(r)) === pack(0xa1).join(",") && r.headers.get("x-synmergia-pack-source") === "staging/game.pck");

// 2. NEGATIVE CONTROL: production reads its own pack, never staging's.
r = await pck(ctxFor(PROD + "/game/game.pck", { "staging/game.pck": obj(0xa1), "game.pck": obj(0xb2) }));
check("production host -> game.pck, never staging's", r.status === 200 && (await magic(r)) === pack(0xb2).join(",") && r.headers.get("x-synmergia-pack-source") === "game.pck");

// 3. A staging host with no staging pack PROXIES to the production deployment.
//    The shared bucket's bare `game.pck` must never be served to it: the proxy
//    answers with a different tag (0x77) than that object (0xb2), so a fallback
//    to the bare key would be caught here.
let fetched = [];
const realFetch = globalThis.fetch;
globalThis.fetch = async (url, init) => {
fetched.push(String(url));
return new Response(pack(0x77), { status: 200, headers: { "content-type": "application/octet-stream", "content-length": "5" } });
};
r = await pck(ctxFor(STAGE + "/game/game.pck", { "game.pck": obj(0xb2) }));
check("staging host + no staging pack -> proxies to production", r.status === 200 && (await magic(r)) === pack(0x77).join(",") && r.headers.get("x-synmergia-pack-source") === "production-proxy");
check("the proxy asks production for the SAME path", fetched.length === 1 && fetched[0] === PROD + "/game/game.pck");
check("the proxy keeps a preview revalidating", (r.headers.get("cache-control") || "").includes("must-revalidate"));

// 4. A preview with NO binding at all (the free tier) is the same door: the
//    Function runs, `env.R2_GAME_WASM` is undefined, and the pack still arrives.
r = await pck({ request: new Request(STAGE + "/game/game.pck"), env: { ASSETS: { fetch: async () => new Response("x", { status: 404 }) } } });
check("staging host + no R2 binding -> proxies, not 503", r.status === 200 && (await magic(r)) === pack(0x77).join(","));

// 5. NEGATIVE CONTROL: production with no binding still refuses by name -- the
//    proxy is a PREVIEW door, and production must never point at itself.
r = await pck({ request: new Request(PROD + "/game/game.pck"), env: { ASSETS: { fetch: async () => new Response("x", { status: 404 }) } } });
const refusal = await r.text();
check("production + no R2 binding -> 404 naming the fix", r.status === 404 && refusal.includes("r2:put:pck"));

// 6. The engine binary and terrain proxy too (they are the same door).
fetched = [];
r = await wasm({ request: new Request(STAGE + "/game/game.wasm"), env: { ASSETS: { fetch: async () => new Response("x", { status: 404 }) } } });
check("staging wasm proxies without a binding", r.status === 200 && (await magic(r)) === pack(0x77).join(",") && fetched[0] === PROD + "/game/game.wasm");
fetched = [];
r = await terrain({ request: new Request(STAGE + "/game/terrain?tile=grass"), env: { ASSETS: { fetch: async () => new Response("x", { status: 404 }) } } });
check("staging terrain proxies without a binding", r.status === 200 && (await magic(r)) === pack(0x77).join(",") && fetched[0] === PROD + "/game/terrain?tile=grass");
globalThis.fetch = realFetch;

// 7. Cache law: staging always revalidates (no published hash to address by),
//    production keeps the immutable content-addressed URL.
r = await pck(ctxFor(STAGE + "/game/game.pck?v=abc", { "staging/game.pck": obj(0xa1) }));
check("staging pack revalidates", (r.headers.get("cache-control") || "").includes("must-revalidate"));
r = await pck(ctxFor(PROD + "/game/game.pck?v=abc", { "game.pck": obj(0xb2) }));
check("production pack stays immutable", (r.headers.get("cache-control") || "").includes("immutable"));

// 8. The engine binary MAY come from the shared key: staging's CI does not
//    export a wasm on every push, and a shared engine is the right object.
r = await wasm(ctxFor(STAGE + "/game/game.wasm", { "game.wasm": obj(0xc3) }));
check("staging wasm falls back to the shared game.wasm", r.status === 200 && (await magic(r)) === pack(0xc3).join(","));
r = await wasm(ctxFor(STAGE + "/game/game.wasm", { "staging/game.wasm": obj(0xd4), "game.wasm": obj(0xc3) }));
check("staging wasm prefers staging/game.wasm", r.status === 200 && (await magic(r)) === pack(0xd4).join(","));

// 9. Terrain tiles follow the same rule: a changed tile wins, an unchanged one falls back.
r = await terrain(ctxFor(STAGE + "/game/terrain?tile=grass", { "staging/terrain/grass.png": obj(0xe5), "terrain/grass.png": obj(0xf6) }));
check("staging terrain reads staging/terrain/grass.png", r.status === 200 && (await magic(r)) === pack(0xe5).join(","));
r = await terrain(ctxFor(STAGE + "/game/terrain?tile=rock", { "terrain/rock.png": obj(0xf6) }));
check("staging terrain falls back to the shared tile", r.status === 200 && (await magic(r)) === pack(0xf6).join(","));

console.log(ok ? "\nALL PASSED" : "\nFAILED");
process.exit(ok ? 0 : 1);
