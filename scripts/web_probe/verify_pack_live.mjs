// verify_pack_live.mjs -- the deployed pack IS the pack.
//
// `test_pck_serving.mjs` proves the Function's logic; this proves the bytes a
// visitor actually receives. They are different questions, and #336 answered
// the first while failing the second: a pre-compressed `game.pck.br` served
// with `Content-Encoding: br` reached clients as brotli bytes, and every
// visitor got "Cannot open resource pack" from the engine while the Function
// test stayed green.
//
// Usage: node scripts/web_probe/verify_pack_live.mjs [baseUrl]
//        (default https://synmergia.pages.dev/game)
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, "..", "..");
const BASE = (process.argv[2] || "https://synmergia.pages.dev/game").replace(/\/$/, "");
const HASH = fs.readFileSync(path.join(ROOT, "web", "game.pck.hash"), "utf8").trim();

let ok = true;
const check = (label, cond, extra = "") => {
	console.log((cond ? "PASSED: " : "FAILED: ") + label + (extra ? " -- " + extra : ""));
	ok = ok && cond;
};

for (const encoding of ["identity", "br"]) {
	const res = await fetch(BASE + "/game.pck?v=" + HASH, { headers: { "accept-encoding": encoding } });
	const buf = Buffer.from(await res.arrayBuffer());
	const magic = buf.subarray(0, 4).toString("latin1");
	const sha = crypto.createHash("sha256").update(buf).digest("hex");
	const brotliBlob = buf.subarray(0, 4).toString("hex") === "cbffff89";
	const detail =
		"status=" + res.status +
		" bytes=" + buf.length +
		" ce=" + res.headers.get("content-encoding") +
		" magic=" + (brotliBlob ? "brotli-blob" : JSON.stringify(magic)) +
		" sha256=" + sha.slice(0, 12) + " want=" + HASH.slice(0, 12);
	check("[" + encoding + "] the served pack is a Godot archive matching game.pck.hash", res.status === 200 && magic === "GDPC" && sha === HASH, detail);
	if (brotliBlob) {
		console.log("        ^ the body is BROTLI-COMPRESSED: the Function served the .br object with no usable");
		console.log("          Content-Encoding. Serve the raw object; do not hand the edge a pre-compressed body.");
	}
}

console.log("--- RESULTS: " + (ok ? "PASSED" : "FAILED"));
process.exit(ok ? 0 : 1);
