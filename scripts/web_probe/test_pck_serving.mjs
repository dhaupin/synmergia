// test_pck_serving.mjs -- the pack is served as a PACK.
//
// The law this pins was learned in production: #336 published a pre-compressed
// `game.pck.br` and served it with `Content-Encoding: br` on a full GET. The
// edge normalizes Accept-Encoding upstream, so the branch fired for clients
// that cannot decode it and every visitor received brotli bytes where Godot
// expected a GDPC archive ("Cannot open resource pack"). The old
// `test_pck_brotli.mjs` asserted that behaviour, and nothing ran it.
//
// So the receipt is a PACK, not a header: every full GET must answer with the
// raw object (GDPC magic, no Content-Encoding), even when a `.br` object exists
// in the bucket and the client advertises br. Drives the real onRequest with
// fake R2 objects; no mocks of the function itself.
import { onRequest } from "../../functions/game/game.pck.js";

const PACK = new Uint8Array([0x47, 0x44, 0x50, 0x43, 0x02, 0, 0, 0, 0, 0, 0, 0]);
const BLOB = new Uint8Array([0xcb, 0xff, 0xff, 0x89, 0x47, 0x44, 0x50, 0x43]);
const GDPC = [0x47, 0x44, 0x50, 0x43].join(",");

const rawObj = { body: PACK, httpEtag: '"raw"', etag: "raw", size: PACK.length, range: null };
const brObj = { body: BLOB, httpEtag: '"br"', etag: "br", size: BLOB.length, range: null };

const bucket = (objects) => ({
	get: async (k, opts) => {
		const o = objects[k] || null;
		if (o && opts && opts.range) {
			const from = opts.range.offset || 0;
			const len = opts.range.length || o.body.length;
			return { ...o, body: o.body.slice(from, from + len), range: { offset: from, length: len } };
		}
		return o;
	},
	head: async (k) => objects[k] || null,
});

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

const magicOf = async (r) => new Uint8Array(await r.arrayBuffer()).subarray(0, 4).join(",");

let ok = true;
const check = (label, cond) => {
	console.log((cond ? "PASSED: " : "FAILED: ") + label);
	ok = ok && cond;
};

// 1. A br client gets the PACK, never a pre-compressed body.
let r = await call({ "accept-encoding": "gzip, br" }, { "game.pck": rawObj });
check("full GET + br -> raw pack, no Content-Encoding", r.status === 200 && r.headers.get("content-encoding") === null && (await magicOf(r)) === GDPC);

// 2. NEGATIVE CONTROL: a .br object in the bucket must be ignored. This is the
// leg that fails first if the #336 branch grows back.
r = await call({ "accept-encoding": "br" }, { "game.pck.br": brObj, "game.pck": rawObj });
check("a .br object in the bucket is IGNORED (pack still served raw)", r.status === 200 && r.headers.get("content-encoding") === null && (await magicOf(r)) === GDPC);

// 3. Range still answers from the raw object, with Content-Range.
r = await call({ range: "bytes=0-3" }, { "game.pck": rawObj });
check("Range -> 206 from the raw pack with Content-Range", r.status === 206 && (r.headers.get("content-range") || "").startsWith("bytes 0-3/"));

// 4. Nothing to serve names the fix instead of answering an empty 200.
r = await call({}, {});
check("no object + no asset -> 404 naming r2:put:pck", r.status === 404 && (await r.text()).includes("r2:put:pck"));

console.log("--- RESULTS: " + (ok ? "PASSED" : "FAILED"));
process.exit(ok ? 0 : 1);
