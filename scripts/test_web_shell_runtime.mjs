#!/usr/bin/env node
// test_web_shell_runtime.mjs -- the shipped shell's file law, without a browser.
//
// `scripts/check_web_shell.py` holds a hand-written list of the files the page
// loads. A list is a claim, and a claim drifts: a new <script> tag, or a loader
// that fetches one more asset, can reach the live site while the list still
// names the old set. This gate parses the page and the config, then asks git
// whether each file is really in the checkout Pages copies.
//
// The failure it guards is already in the repo's history (2026-12-11):
// `web/game.js` sat in `.gitignore`, so `/game/game.js` answered 404, the page
// found no `Engine`, and every visit said "game.js failed to load (Engine
// unavailable)" while `game.wasm` and `game.pck` answered 200 from R2.
//
// Laws:
//   1. Every local file `web/index.html` loads (src/href) is on disk AND tracked.
//   2. Every local asset `web/config.js` names is on disk AND tracked, unless it
//      is one of the two R2-streamed files.
//   3. No loaded shell file is covered by a `.gitignore` rule (tracked is not
//      enough: a file can be tracked and still ignored for new copies).
//   4. `web/game.pck` and `web/game.wasm` are NOT tracked (25 MiB cap / pack
//      churn); the cache-buster `web/game.pck.hash` IS tracked and looks like a
//      hash.
//   5. `web/game.js` really defines `window.Engine` (a stub named game.js would
//      pass a presence check and still fail in the browser).
//   6. The page asks for the content-addressed pack (`game.pck.hash`), so a
//      refresh re-validates ~65 bytes, not the multi-MB pack.
//   7. check_web_shell.py's TRACKED list covers every file this gate found. The
//      two gates cannot disagree: a file loaded but unlisted FAILS here.
//
// Usage: node scripts/test_web_shell_runtime.mjs   (exit 0 clean, 1 per breach)

import { execFileSync } from "node:child_process";
import { existsSync, readFileSync, statSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = dirname(dirname(fileURLToPath(import.meta.url)));
const R2_SERVED = new Set(["web/game.wasm", "web/game.pck"]);

const fails = [];
const notes = [];

function fail(message) {
	fails.push(message);
}

function read(rel) {
	return readFileSync(join(ROOT, rel), "utf8");
}

function git(args) {
	try {
		return { ok: true, out: execFileSync("git", ["-C", ROOT, ...args], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }) };
	} catch (err) {
		return { ok: false, out: String(err.stdout || "") };
	}
}

function isTracked(rel) {
	return git(["ls-files", "--error-unmatch", "--", rel]).ok;
}

function isIgnored(rel) {
	// exit 0 means a .gitignore rule covers it -- the dead-client shape.
	return git(["check-ignore", "-q", "--", rel]).ok;
}

function exists(rel) {
	return existsSync(join(ROOT, rel)) && statSync(join(ROOT, rel)).isFile();
}

function isExternal(ref) {
	return (
		/^(?:[a-z]+:)?\/\//i.test(ref) ||
		ref.startsWith("data:") ||
		ref.startsWith("mailto:") ||
		ref.startsWith("#")
	);
}

// Strip a query or fragment before resolving on disk: `game.pck?v=<hash>` is a
// URL, not a file name.
function bare(ref) {
	return ref.split("?")[0].split("#")[0];
}

// A local ref in web/index.html is relative to web/.
function webPath(ref) {
	return "web/" + bare(ref).replace(/^\.\//, "").replace(/^\//, "");
}

// --- 1. What the page loads, straight from the page -----------------------
const page = read("web/index.html");
const pageRefs = new Map();
// Only tags that LOAD something. A bare `src=`/`href=` scan also matches an
// anchor (`<a href="control.html">`), and an anchor is not a file the page
// needs in the bundle.
for (const tag of page.matchAll(/<(script|link|img|source|video|audio|iframe)\b[^>]*>/gi)) {
	const attr = tag[0].match(/\b(?:src|href)\s*=\s*["']([^"']+)["']/i);
	if (!attr) continue;
	const ref = attr[1].trim();
	if (isExternal(ref)) {
		notes.push(`external: ${ref}`);
		continue;
	}
	pageRefs.set(webPath(ref), ref);
}
if (pageRefs.size === 0) fail("web/index.html names no local file -- the parser or the page is broken");

for (const [rel, ref] of pageRefs) {
	if (!exists(rel)) {
		fail(`${rel} (loaded as "${ref}") is missing on disk -- the page asks for a file the checkout does not have`);
		continue;
	}
	if (R2_SERVED.has(rel)) {
		fail(`${rel} is loaded as a shell file but is streamed from R2 -- Pages serves it only by the function`);
		continue;
	}
	if (!isTracked(rel)) {
		fail(`${rel} (loaded as "${ref}") is NOT tracked by git -- Pages copies the checkout, so this is a 404 on the live site`);
	}
	if (isIgnored(rel)) {
		fail(`${rel} (loaded as "${ref}") is covered by a .gitignore rule -- a tracked file under an ignore rule is a dead client on the next export`);
	}
}

// --- 2. What the config names, straight from the config -------------------
const config = read("web/config.js");
const configRefs = new Map();
for (const match of config.matchAll(/["']([\w./-]+\.(?:wasm|pck))["']/g)) {
	configRefs.set("web/" + match[1].replace(/^\.\//, ""), match[1]);
}
for (const [rel, name] of configRefs) {
	if (R2_SERVED.has(rel)) {
		// Expected path: the engine fetches this from R2 through the function.
		continue;
	}
	if (!exists(rel)) {
		fail(`web/config.js names "${name}" but ${rel} is neither on disk nor an R2-streamed file`);
	} else if (!isTracked(rel)) {
		fail(`web/config.js names "${name}" and ${rel} exists but is NOT tracked`);
	}
}

// --- 3. The engine itself --------------------------------------------------
const loader = read("web/game.js");
const definesEngine =
	loader.includes("window['Engine'] = Engine") ||
	loader.includes('window["Engine"] = Engine') ||
	loader.includes("window.Engine = Engine");
if (!definesEngine) {
	fail("web/game.js does not define window.Engine -- it is not a Godot web loader");
}

// --- 4. The cache-buster and the two R2 files ----------------------------
const hashPath = "web/game.pck.hash";
if (!exists(hashPath)) {
	fail(`${hashPath} is missing -- the page cannot content-address the pack`);
} else {
	if (!isTracked(hashPath)) fail(`${hashPath} is not tracked -- CI rewrites it, the site reads it`);
	const value = read(hashPath).trim();
	if (!/^[0-9a-f]{16,128}$/i.test(value)) {
		fail(`${hashPath} does not look like a hash (got "${value.slice(0, 24)}")`);
	}
	if (!page.includes("game.pck.hash")) {
		fail("web/index.html never reads game.pck.hash -- a refresh would re-download the pack");
	}
}
for (const rel of R2_SERVED) {
	if (isTracked(rel)) {
		fail(`${rel} is tracked but must stay out of git (Pages 25 MiB cap / pack churn); it is streamed from R2`);
	}
}

// --- 5. The hand-written list in the python gate must not drift ----------
const py = read("scripts/check_web_shell.py");
const listed = new Set();
for (const match of py.matchAll(/"(web\/[\w./-]+)"/g)) listed.add(match[1]);
if (listed.size === 0) fail("scripts/check_web_shell.py lists no tracked file -- the list moved or changed shape");
for (const rel of pageRefs.keys()) {
	if (!listed.has(rel)) {
		fail(`${rel} is loaded by web/index.html but is NOT in scripts/check_web_shell.py's TRACKED list -- the two gates disagree`);
	}
}

// --- verdict -------------------------------------------------------------
if (fails.length > 0) {
	console.log("web shell runtime gate: FAIL");
	for (const line of fails) console.log("  - " + line);
	console.log("fix: put the file in git (Pages copies the checkout) or stream it from R2;");
	console.log("     then add it to scripts/check_web_shell.py's TRACKED list.");
	process.exit(1);
}
console.log(
	`web shell runtime gate: OK (${pageRefs.size} page files, ${configRefs.size} config assets, ${listed.size} listed, ${R2_SERVED.size} R2-served)`
);
process.exit(0);
