// Which R2 key a streamed asset is read from.
//
// Production reads the bare key (`game.pck`, `terrain/grass.png`). A STAGING
// deployment reads `staging/<key>` first, because the two sites share one
// bucket: a promote that published staging's pack to the bare key would put an
// unmerged build in front of players. The prefix is the whole isolation.
//
// The pack does NOT fall back. A wrong build that boots is worse than a
// refusal, so a staging host that has no `staging/game.pck` gets a 404 naming
// the fix -- never production's content under staging's shell.
//
// Everything else (the engine binary, terrain tiles, audio, models) DOES fall
// back to the bare key: staging's CI only builds what changed, and a shared
// engine or an unchanged tile is exactly what the bare object is for.
//
// `test_staging_pack_key.mjs` drives the real functions for both directions.

const STAGING_HOST = /^staging\./;

/** Is this request for a staging deployment? (`staging.<project>.pages.dev`) */
export function isStagingHost(requestUrl) {
	try {
		return STAGING_HOST.test(new URL(requestUrl).hostname);
	} catch {
		return false;
	}
}

/** Keys to try for a streamed asset, most specific first. */
export function assetKeys(requestUrl, name) {
	return isStagingHost(requestUrl) ? [`staging/${name}`, name] : [name];
}

/** Keys to try for the content pack: staging's own, or production's, never both. */
export function packKeys(requestUrl, name = "game.pck") {
	return isStagingHost(requestUrl) ? [`staging/${name}`] : [name];
}

/**
 * The cache law for a pack URL.
 *
 * Production content-addresses the pack by `?v=<sha256>`, so a hash URL is
 * immutable for a year. Staging has no published hash to address by -- its CI
 * does not commit `web/game.pck.hash` back (that would leave staging ahead of
 * main and break the fast-forward sync), so a stale `?v=` would pin an old pack
 * forever. A staging host therefore always revalidates.
 */
export function packCacheControl(requestUrl) {
	const day = 86400;
	if (isStagingHost(requestUrl)) return "public, max-age=0, must-revalidate";
	const u = new URL(requestUrl);
	const bare = new URL(requestUrl);
	bare.search = "";
	const isContentAddressed = bare.pathname === "/game/game.pck" && u.searchParams.has("v");
	return isContentAddressed ? "public, max-age=" + day * 365 + ", immutable" : "public, max-age=" + day;
}
