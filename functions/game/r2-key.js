// Which R2 key a streamed asset is read from, and what a PREVIEW deployment
// does when it cannot read the bucket at all.
//
// Production reads the bare key (`game.pck`, `terrain/grass.png`). A preview
// deployment reads `staging/<key>` first, because the two sites share one
// bucket: a promote that published staging's pack to the bare key would put an
// unmerged build in front of players. The prefix is the whole isolation.
//
// The pack does NOT read the BARE KEY: a wrong build that boots is worse than a
// loud miss, so a preview host never takes production's object out of the shared
// bucket by accident.
//
// A preview cannot read the bucket in the first place: Cloudflare Pages' free
// tier binds R2 to the PRODUCTION environment only, so `staging.<project>
// .pages.dev` runs these Functions with `env.R2_GAME_WASM` undefined. A preview
// therefore PROXIES to the production deployment for the same path -- one
// server-to-server fetch, so the browser stays same-origin (no CORS, no shell
// change) and every family is covered by the same door. That is what makes a
// promote playable without a dashboard step; a plan that binds R2 on Preview
// never reaches the proxy, because the `staging/` object above wins.
//
// `test_staging_pack.mjs` drives the real functions for both directions.

/** The production deployment of this Pages project. */
export const PRODUCTION_ORIGIN = "https://synmergia.pages.dev";

/**
 * Is this request for a PREVIEW deployment?
 *
 * `synmergia.pages.dev` is the project's own production host (three labels).
 * Every branch alias and every per-deployment hash preview adds a label
 * (`staging.synmergia.pages.dev`, `<hash>.synmergia.pages.dev`), and none of
 * them has the R2 binding on the free tier.
 */
export function isPreviewHost(requestUrl) {
        try {
                const host = new URL(requestUrl).hostname;
                return host.endsWith(".pages.dev") && host.split(".").length >= 4;
        } catch {
                return false;
        }
}

/** Keys to try for a streamed asset, most specific first. */
export function assetKeys(requestUrl, name) {
        return isPreviewHost(requestUrl) ? [`staging/${name}`, name] : [name];
}

/** Keys to try for the content pack: a preview's own, or production's, never both. */
export function packKeys(requestUrl, name = "game.pck") {
        return isPreviewHost(requestUrl) ? [`staging/${name}`] : [name];
}

/**
 * The cache law for a pack URL.
 *
 * Production content-addresses the pack by `?v=<sha256>`, so a hash URL is
 * immutable for a year. A preview has no published hash to address by -- its CI
 * does not commit `web/game.pck.hash` back (that would leave staging ahead of
 * main and break the fast-forward sync), so a stale `?v=` would pin an old pack
 * forever. A preview host therefore always revalidates.
 */
export function packCacheControl(requestUrl) {
        const day = 86400;
        if (isPreviewHost(requestUrl)) return "public, max-age=0, must-revalidate";
        const u = new URL(requestUrl);
        const bare = new URL(requestUrl);
        bare.search = "";
        const isContentAddressed = bare.pathname === "/game/game.pck" && u.searchParams.has("v");
        return isContentAddressed ? "public, max-age=" + day * 365 + ", immutable" : "public, max-age=" + day;
}

/** The same request, aimed at the production deployment. */
export function productionUrl(requestUrl) {
        const u = new URL(requestUrl);
        u.protocol = "https:";
        u.host = new URL(PRODUCTION_ORIGIN).host;
        return u.toString();
}

/**
 * Serve a preview request from the production deployment.
 *
 * Returns null when production answers anything but a body (a 404 there means
 * the object is missing for everyone, and the caller's own refusal says more
 * than a forwarded one). Range requests are forwarded, so a ranged pack read
 * stays ranged; the response streams rather than buffers, because the pack is
 * ~36 MB and the wasm ~39 MB.
 */
export async function proxyToProduction(request, cacheControl) {
        const headers = new Headers();
        const range = request.headers.get("range");
        if (range) headers.set("range", range);
        let upstream;
        try {
                upstream = await fetch(productionUrl(request.url), { method: "GET", headers, redirect: "follow" });
        } catch {
                return null;
        }
        if (upstream.status !== 200 && upstream.status !== 206) return null;
        const out = new Headers();
        for (const name of ["content-type", "content-length", "content-range", "accept-ranges", "etag", "last-modified"]) {
                const value = upstream.headers.get(name);
                if (value) out.set(name, value);
        }
        out.set("Cache-Control", cacheControl || "public, max-age=0, must-revalidate");
        out.set("X-Synmergia-Pack-Source", "production-proxy");
        return new Response(upstream.body, { status: upstream.status, headers: out });
}
