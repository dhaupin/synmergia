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
// Drives the real onRequest of the streamed families; no mock of the functions.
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

// 3. A staging host with no staging pack refuses by name; it must not serve production's.
r = await pck(ctxFor(STAGE + "/game/game.pck", { "game.pck": obj(0xb2) }));
const refusal = await r.text();
check("staging host + no staging pack -> 404 naming the fix", r.status === 404 && refusal.includes("staging/game.pck"));

// 4. Cache law: staging always revalidates (no published hash to address by),
//    production keeps the immutable content-addressed URL.
r = await pck(ctxFor(STAGE + "/game/game.pck?v=abc", { "staging/game.pck": obj(0xa1) }));
check("staging pack revalidates", (r.headers.get("cache-control") || "").includes("must-revalidate"));
r = await pck(ctxFor(PROD + "/game/game.pck?v=abc", { "game.pck": obj(0xb2) }));
check("production pack stays immutable", (r.headers.get("cache-control") || "").includes("immutable"));

// 5. The engine binary MAY come from the shared key: staging's CI does not
//    export a wasm on every push, and a shared engine is the right object.
r = await wasm(ctxFor(STAGE + "/game/game.wasm", { "game.wasm": obj(0xc3) }));
check("staging wasm falls back to the shared game.wasm", r.status === 200 && (await magic(r)) === pack(0xc3).join(","));
r = await wasm(ctxFor(STAGE + "/game/game.wasm", { "staging/game.wasm": obj(0xd4), "game.wasm": obj(0xc3) }));
check("staging wasm prefers staging/game.wasm", r.status === 200 && (await magic(r)) === pack(0xd4).join(","));

// 6. Terrain tiles follow the same rule: a changed tile wins, an unchanged one falls back.
r = await terrain(ctxFor(STAGE + "/game/terrain?tile=grass", { "staging/terrain/grass.png": obj(0xe5), "terrain/grass.png": obj(0xf6) }));
check("staging terrain reads staging/terrain/grass.png", r.status === 200 && (await magic(r)) === pack(0xe5).join(","));
r = await terrain(ctxFor(STAGE + "/game/terrain?tile=rock", { "terrain/rock.png": obj(0xf6) }));
check("staging terrain falls back to the shared tile", r.status === 200 && (await magic(r)) === pack(0xf6).join(","));

console.log(ok ? "\nALL PASSED" : "\nFAILED");
process.exit(ok ? 0 : 1);
