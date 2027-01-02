# T0G2SJ-SYN-WSM9N -- BOARD: a preview proxies the pack, the engine and the tiles from production

dhaupin checked Cloudflare: **preview-environment bindings and secrets are not
available on the Pages free tier**, so the Preview R2 binding plan is dead, and a
second Pages project would need a hand-made project (the lanes have no Cloudflare
credentials). So the preview takes the door that needs no dashboard at all.

**What ships: a preview proxies to production.** `proxyToProduction` in
`functions/game/r2-key.js` fetches the SAME path from
`https://synmergia.pages.dev` and streams the body back. The browser keeps
talking to its own origin, so there is no CORS and no shell change; the hop is
server-to-server. All five streamed families take it -- pack, engine binary,
terrain, audio, models -- so a preview is a complete client rather than a shell
with holes. `X-Synmergia-Pack-Source: production-proxy` is the receipt that a
body came from production, and the pack keeps revalidating on a preview (no hash
to address by).

Two properties worth keeping:

- **The shared bucket's bare key is still never read on a preview.** The proxy
  is a different door from "fall back to `game.pck`": a mis-published pack
  cannot leak into a preview by accident, and the test pins that with two
  different body tags (the proxy answers `0x77`, the bare object `0xb2`).
- **The binding, if it ever exists, wins.** `staging/<key>` is tried first, so a
  plan that binds R2 on Preview reaches the object and never the proxy. No code
  change then.

`isStagingHost` became `isPreviewHost`: the rule is "a `*.pages.dev` host with
four or more labels" (a branch alias or a per-deployment hash), because every
preview lacks the binding, not only `staging.`.

Receipt: `scripts/web_probe/test_staging_pack.mjs` is 15/15 -- the two
directions of the key law, the proxy on all three families, the preview
revalidating, production keeping its immutable URL, and production with no
binding still refusing by name (never proxying to itself). **Fails-first
proven**: `proxyToProduction` returning null reds six legs.

Honest limit: a preview therefore shows the newest PROMOTED content
(production's), not the branch's own pack. That is the trade this route makes --
the alternative was a dashboard step nobody can run from a lane.

The link is `https://staging.synmergia.pages.dev/`; it updates on every push to
`staging` (the Pages preview redeploys, and the pack it serves is production's
until the promote publishes `staging/game.pck`).
