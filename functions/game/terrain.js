// Pages Function: stream the terrain skin tiles from R2.
//
// The 14 terrain tiles (7 albedo + 7 normal, 512x512 RGBA) are the largest
// single content item in the pack (~6.7 MB after the T041 adaptive-PNG pass).
// Serving them here lets the clipmap fetch them on demand instead of shipping
// them inside game.pck (#342).
//
// Order of preference:
//   1. R2 object `terrain/<tile>.png` (CI uploads on every push to main).
//   2. Bundled copy from dist/game/terrain/<tile>.png (local build preview).
//
// The tile name is validated (albedo `<slot>` or normal `<slot>_n`) so the R2
// key can never escape the terrain/ prefix.
import { RateLimiter, rateGate } from "../rate-limiter.js";
import { assetKeys, isPreviewHost, proxyToProduction } from "./r2-key.js";
const ONE_DAY = 86400;
const TILE_LIMIT = new RateLimiter({ maxRequests: 120, windowMs: 60000 });
const SLOTS = new Set(["grass", "dirt", "rock", "sand", "litter", "scree", "snow", "detail"]);
const TILE_RE = /^([a-z]+)(_n)?$/;

export const onRequest = async (ctx) => {
	const throttled = rateGate(TILE_LIMIT, ctx.request, "terrain");
	if (throttled) return throttled;

	const url = new URL(ctx.request.url);
	const tile = url.searchParams.get("tile") || "";
	const m = TILE_RE.exec(tile);
	if (!m || !SLOTS.has(m[1])) {
		return new Response("terrain tile not found: " + tile, {
			status: 404,
			headers: { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" },
		});
	}
	const key = "terrain/" + tile + ".png";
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
			headers.set("Content-Type", "image/png");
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
	const assetResp = await ctx.env.ASSETS.fetch(new Request(url.origin + "/game/terrain/" + tile + ".png", { method: "GET" }));
	if (assetResp.status === 200) {
		const out = new Response(assetResp.body, assetResp);
		out.headers.set("Cache-Control", "no-store, must-revalidate");
		out.headers.set("X-Content-Type-Options", "nosniff");
		return out;
	}

	return new Response("terrain tile missing from both R2 and the bundled assets: " + tile, {
		status: 404,
		headers: { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" },
	});
};
