// Pages Function: stream the actor GLB models from R2.
//
// The players/enemies/npcs GLBs (~3.5 MB) are excluded from the web pack and
// fetched on demand by ModelStreamService
// (game/core/autoload/model_stream_service.gd) instead of shipping them inside
// game.pck (#336). Gear (0.05 MB) and markers (0.93 MB) stay packed: gear
// mounts synchronously on every equip and markers are static world props.
//
// Order of preference:
//   1. R2 object `models/<family>/<name>.glb` (CI uploads on every push to main).
//   2. Bundled copy from dist/game/models/<family>/<name>.glb (local preview).
//
// The path is validated (family in players|enemies|npcs, components [a-z0-9_]+,
// no dots) so the R2 key can never escape the models/ prefix.
import { RateLimiter, rateGate } from "../rate-limiter.js";
import { assetKeys, isPreviewHost, proxyToProduction } from "./r2-key.js";
const ONE_DAY = 86400;
const MODEL_LIMIT = new RateLimiter({ maxRequests: 240, windowMs: 60000 });
const PATH_RE = /^(players|enemies|npcs)\/[a-z0-9_]+(\/[a-z0-9_]+)*$/;

export const onRequest = async (ctx) => {
        const throttled = rateGate(MODEL_LIMIT, ctx.request, "models");
        if (throttled) return throttled;

        const url = new URL(ctx.request.url);
        const name = (url.searchParams.get("s") || "").replace(/\.glb$/, "");
        if (!PATH_RE.test(name)) {
                return new Response("model not found: " + name, {
                        status: 404,
                        headers: { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" },
                });
        }
        const key = "models/" + name + ".glb";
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
                        headers.set("Content-Type", "model/gltf-binary");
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
        const assetResp = await ctx.env.ASSETS.fetch(new Request(url.origin + "/game/models/" + name + ".glb", { method: "GET" }));
        if (assetResp.status === 200) {
                const out = new Response(assetResp.body, assetResp);
                out.headers.set("Content-Type", "model/gltf-binary");
                out.headers.set("Cache-Control", "no-store, must-revalidate");
                out.headers.set("X-Content-Type-Options", "nosniff");
                return out;
        }

        return new Response("model missing from both R2 and the bundled assets: " + name, {
                status: 404,
                headers: { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" },
        });
};
