// Pages Function: stream the Godot CONTENT pack (game.pck) from R2.
//
// Migrated off the Pages asset tree (2026-10-19): CI commit-backs were
// growing the repo by ~6 MB per content change, and game.pck will
// eventually cross the Pages 25 MiB per-file cap (game.wasm already
// did — see functions/game/game.wasm.js). R2 is the serving home; a local
// build still bundles a copy into dist/game/ as a preview convenience.
//
// Order of preference:
//   1. R2 object `game.pck` via the R2_GAME_WASM binding (CI keeps it
//      fresh on every push to main, BEFORE it publishes the hash; local
//      uploads via npm run r2:put:pck).
//   2. Bundled copy: a local build still copies web/game.pck into
//      dist/game/, so `npm run build` previews work without a bucket.
//      It is NOT in git any more (it added ~9 MB of history per content
//      push), so on a deployed site this leg only exists when someone
//      built locally; otherwise the 404 below names the fix.
//
// The hash flow is unchanged: game.pck.hash keeps shipping from the
// bundled assets (it is tiny and boot law requires it no-cache), so
// the shell still fetches game.pck?v=<hash>. This function ignores
// the query for R2 lookup (the cache key) but honors it for edge
// caching semantics per the worker prior-art in web/worker.js.
//
// QoS law (WAF-off fallback): same per-IP limiter as the wasm
// Function (../rate-limiter.js) — sized for solo play; fail-open.
import { RateLimiter, rateGate } from "../rate-limiter.js";
import { revalidationPrecondition, r2GetOptions, isNotModified } from "../r2-revalidate.js";
import { packKeys, packCacheControl, isPreviewHost, proxyToProduction } from "./r2-key.js";
const PCK_LIMIT = new RateLimiter({ maxRequests: 60, windowMs: 60000 });

function parseRange(header) {
	const m = /^bytes=(\d*)-(\d*)$/.exec(header || "");
	if (!m) return null;
	const [, a, b] = m;
	if (a === "" && b === "") return null;
	if (a === "") return { suffix: parseInt(b, 10) };
	if (b === "") return { offset: parseInt(a, 10) };
	const offset = parseInt(a, 10);
	const length = parseInt(b, 10) - offset + 1;
	return length > 0 ? { offset, length } : null;
}

export const onRequest = async (ctx) => {
	const throttled = rateGate(PCK_LIMIT, ctx.request, "game.pck");
	if (throttled) return throttled;

	const bucket = ctx.env.R2_GAME_WASM;
	// A staging deployment reads `staging/game.pck` and nothing else: its CI
	// publishes that object on every push to staging, and falling back to the bare
	// key would serve production's content under staging's shell.
	const keys = packKeys(ctx.request.url);

	if (bucket) {
		const range = parseRange(ctx.request.headers.get("range"));
		// NEVER hand out a pre-compressed body with a Content-Encoding header.
		// #336 served a `game.pck.br` object with `Content-Encoding: br` on a
		// full GET; the edge normalizes Accept-Encoding upstream, so the branch
		// fired for clients that cannot decode it, and every visitor received
		// brotli bytes where the engine expected a GDPC pack ("Cannot open
		// resource pack"). The raw object is 39.6 MB against 35.9 MB brotli:
		// a 9% saving is not worth a dead client. `test_pck_serving.mjs` pins
		// that a `.br` object in the bucket is ignored.
		// A revalidation whose ETag still matches gets metadata only (no body).
		let object = null;
		let servedKey = keys[0];
		for (const key of keys) {
			object = await bucket.get(key, r2GetOptions(range, await revalidationPrecondition(bucket, key, ctx.request)));
			if (object) {
				servedKey = key;
				break;
			}
		}

		if (object) {
			const headers = new Headers();
			headers.set("Content-Type", "application/octet-stream");
			headers.set("ETag", object.httpEtag);
			const cacheControl = packCacheControl(ctx.request.url);
			// Unchanged since the browser's copy: 304 (../r2-revalidate.js),
			// checked before the Range branch -- a met precondition has no
			// body, so a ranged revalidation must not become an empty 206.
			if (isNotModified(object)) {
				headers.set("Cache-Control", cacheControl);
				return new Response(null, { status: 304, headers });
			}
			if (range && object.range && typeof object.range.offset === "number") {
				headers.set(
					"Content-Range",
					"bytes " + object.range.offset + "-" + (object.range.offset + object.range.length - 1) + "/" + object.size
				);
				headers.set("Accept-Ranges", "bytes");
				// Status in the init: Response.status is a read-only getter
				// (assigning it throws in strict mode -> a 500 per Range).
				return new Response(object.body, { status: 206, headers });
			}
			// Content-addressed by the ?v= hash, so the URL is the cache
			// key — an immutable entry per release, per _headers semantics.
			headers.set("Cache-Control", cacheControl);
			headers.set("X-Synmergia-Pack-Source", servedKey);
			return new Response(object.body, { headers });
		}
	}

	// A PREVIEW deployment cannot read the bucket at all (Cloudflare Pages' free
	// tier binds R2 to the production environment only), so it serves the
	// production deployment's response for the SAME path: one server-to-server
	// fetch, no CORS, no shell change. A plan that binds R2 on Preview never
	// reaches this -- the `staging/` object above wins.
	if (isPreviewHost(ctx.request.url)) {
	        const proxied = await proxyToProduction(ctx.request, packCacheControl(ctx.request.url));
	        if (proxied) return proxied;
	}

	// Fallback: stream the bundled (possibly stale) copy from dist/.
	// env.ASSETS routes past the function; a LOCAL build still copies
	// web/game.pck into dist/game/ (it is gitignored, so a deployed site
	// has no bundled copy unless someone built locally).
	const assetResp = await ctx.env.ASSETS.fetch(new Request(ctx.request.url.split("?")[0], { method: "GET" }));
	if (assetResp.status === 200) {
		const out = new Response(assetResp.body, assetResp);
		out.headers.set("Cache-Control", "no-store, must-revalidate");
		out.headers.set("X-Content-Type-Options", "nosniff");
		out.headers.set("X-Synmergia-Pack-Source", "bundled-fallback");
		return out;
	}

		if (isPreviewHost(ctx.request.url)) {
		        return new Response(
		                "staging/game.pck is not in R2, and the production deployment has no pack "
		                + "either. The publish step runs on every push to staging "
		                + "(.github/workflows/web-ci.yml).",
		                { status: 404, headers: { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" } }
		        );
		}
	return new Response(
		"game.pck missing from both R2 and the bundled assets. Run: npm run r2:put:pck (DEPLOY_WEB.md §3b).",
		{ status: 404, headers: { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" } }
	);
};
