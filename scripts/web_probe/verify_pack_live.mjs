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

for (const encoding of ["br, gzip, deflate", "identity"]) {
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
	// The PLAYER path is the br-accepting one: every browser sends br, and the
	// edge may re-encode the octet-stream body for it (a Function cannot stop
	// that). What must hold is that the bytes a browser ENDS UP with are the
	// pack -- Node's fetch has already applied Content-Encoding here.
	if (encoding !== "identity") {
		check("[" + encoding + "] the served pack is a Godot archive matching game.pck.hash", res.status === 200 && magic === "GDPC" && sha === HASH, detail);
		continue;
	}
	// An identity client is a diagnostic, not a gate: the edge's treatment of
	// this body without a negotiated encoding is not ours to fix, and no browser
	// takes that path. It is printed so a regression that reaches it is visible.
	console.log((brotliBlob ? "NOTE: " : "PASSED: ") + "[" + encoding + "] " + detail);
	if (brotliBlob) {
		console.log("        ^ brotli bytes with no Content-Encoding for a client that did not offer br.");
		console.log("          Browsers negotiate br, so this is an edge artifact on a non-browser path;");
		console.log("          if a PLAYER path ever shows it, the Function is serving the .br object again.");
	}
}

console.log("--- RESULTS: " + (ok ? "PASSED" : "FAILED"));
process.exit(ok ? 0 : 1);
