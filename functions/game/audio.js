// Pages Function: stream the audio WAVs from R2.
//
// The WAVs (~3.1 MB) are excluded from the web pack and fetched on demand by
// AudioService (game/core/autoload/audio_service.gd) instead of shipping them
// inside game.pck (#336).
//
// Order of preference:
//   1. R2 object `audio/<name>.wav` (CI uploads on every push to main).
//   2. Bundled copy from dist/game/audio/<name>.wav (local build preview).
//
// The name is validated (relative path components [a-z0-9_]+, no dots) so the
// R2 key can never escape the audio/ prefix.
import { RateLimiter, rateGate } from "../rate-limiter.js";
import { assetKeys, isPreviewHost, proxyToProduction } from "./r2-key.js";
const ONE_DAY = 86400;
const AUDIO_LIMIT = new RateLimiter({ maxRequests: 240, windowMs: 60000 });
const NAME_RE = /^[a-z0-9_]+(\/[a-z0-9_]+)*$/;

export const onRequest = async (ctx) => {
	const throttled = rateGate(AUDIO_LIMIT, ctx.request, "audio");
	if (throttled) return throttled;

	const url = new URL(ctx.request.url);
	const name = (url.searchParams.get("s") || "").replace(/\.wav$/, "");
	if (!NAME_RE.test(name)) {
		return new Response("audio not found: " + name, {
			status: 404,
			headers: { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" },
		});
	}
	const key = "audio/" + name + ".wav";
	// staging/ first on a staging host, then the shared object.

	const bucket = ctx.env.R2_GAME_WASM;
	if (bucket) {
		let object = null;
		for (const candidate of assetKeys(ctx.request.url, key)) {
			object = await bucket.get(candidate);
			if (object) break;
		}
		if (object) {
			const headers = new Headers();
			headers.set("Content-Type", "audio/wav");
			headers.set("ETag", object.httpEtag);
			headers.set("Cache-Control", "public, max-age=" + ONE_DAY);
			return new Response(object.body, { headers });
		}
	}

	// A PREVIEW deployment cannot read the bucket at all (Cloudflare Pages' free
	// tier binds R2 to the production environment only), so it serves the
	// production deployment's response for the SAME path: one server-to-server
	// fetch, no CORS, no shell change. A plan that binds R2 on Preview never
	// reaches this -- the `staging/` object above wins.
	if (isPreviewHost(ctx.request.url)) {
	        const proxied = await proxyToProduction(ctx.request);
	        if (proxied) return proxied;
	}

	// Fallback: the bundled copy (local build preview).
	const assetResp = await ctx.env.ASSETS.fetch(new Request(url.origin + "/game/audio/" + name + ".wav", { method: "GET" }));
	if (assetResp.status === 200) {
		const out = new Response(assetResp.body, assetResp);
		out.headers.set("Cache-Control", "no-store, must-revalidate");
		out.headers.set("X-Content-Type-Options", "nosniff");
		return out;
	}

	return new Response("audio missing from both R2 and the bundled assets: " + name, {
		status: 404,
		headers: { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" },
	});
};
