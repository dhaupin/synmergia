# T083-SYN-K7BC7 -- the pack is served as a PACK (outage fix + first browser receipt)

Task key: T083-SYN-K7BC7

## What was broken

`https://synmergia.pages.dev/game/` could not boot for any visitor:
`ERROR: Cannot open resource pack 'game.pck?v=<hash>'` (`project_settings.cpp:691`),
then `Couldn't load project data at path "/"`.

`functions/game/game.pck.js` (shipped by #336) answered a br-accepting client
with a pre-compressed `game.pck.br` object plus `Content-Encoding: br`. The edge
normalizes `Accept-Encoding` upstream, so that branch fired for clients that
cannot decode it, and what arrived was the brotli blob itself.

Measured, three ways:

| probe | bytes | first 4 bytes | sha256 |
|---|---|---|---|
| `curl` identity, `?v=<hash>` | 35,920,434 | `cb ff ff 89` (brotli) | `f9ff1708...` |
| `curl -H 'Accept-Encoding: br'` | 35,920,709 | brotli (edge re-encode) | n/a |
| chromium `fetch().arrayBuffer()` | 35,920,434 | `cb ff ff 89` | `f9ff1708...` |
| Range `bytes=0-7` (reads the RAW object) | 8 of 39,603,132 | `GDPC` | -- |

`brotli_decode(served) == 39,603,132 bytes, magic GDPC, sha256 ee06d0c8... ==
web/game.pck.hash` -- so the R2 object was always correct and only the serving
branch was wrong.

## The fix

- `functions/game/game.pck.js`: the `Content-Encoding: br` branch and
  `acceptsBrotli()` are deleted. A full GET serves the raw object; Range and
  revalidation are unchanged.
- `.github/workflows/web-ci.yml`: no `.br` copy is published any more, and the
  R2 object is read back after upload and checked (GDPC magic + sha256 == the
  hash it just wrote) instead of assumed.
- `scripts/web_probe/test_pck_serving.mjs` replaces `test_pck_brotli.mjs` (which
  asserted the broken behaviour and was wired into nothing). It drives the real
  `onRequest` and pins: a br client gets the raw pack; **a `.br` object in the
  bucket is IGNORED** (the fails-first control -- re-injecting the #336 branch
  fails this leg); Range stays 206 from the raw pack; nothing-to-serve is a 404.
- `scripts/web_probe/verify_pack_live.mjs` (`npm run verify:pack`) fetches the
  DEPLOYED pack and asserts GDPC magic + `sha256 == web/game.pck.hash`, naming
  the brotli signature when it sees one.
- `lane-ci.yml` runs `test:pck-serving` on `functions/game/game.pck.js` changes.

## The receipt (first working browser boot)

Served the checkout's `web/` shell + the RAW pack over local HTTP with
COOP/COEP, chromium (playwright-core, software GL), and drove the real journey
through the in-page agent door (`observe`/`act`, labels matched on `action`):

```
Start playing -> ui:MainMenu/MenuButtons/StartButton
Continue offline -> ui:Login/Center/Panel/Form/Buttons/OfflineButton
Create New -> ui:Lobby/Center/Panel/VBox/Buttons/CreateButton
Choose Human -> .../species_human/Margin/VBox/SelectBtn
Play Warrior -> .../class_human_warrior/Margin/VBox/SelectBtn
Enter World -> ui:CharacterSelect/PlayButton
in_world: true, player: Hero / human_warrior / lvl 1 / hp 100 / on_ground true
```

`perf()` (R0's hook), main menu then in-world at spawn:

| stage | draw_calls | objects | primitives | nodes | video_mem_mb |
|---|---|---|---|---|---|
| main menu | 14 | 3,733 | 516 | 215 | 26.3 |
| in world (starter village) | **904** | 23,693 | 335,061 | 5,185 | 92.6 |

`fps`/`frame_ms` from this lane are SOFTWARE GL (SwiftShader) and are not a
performance claim -- only the counts are.

## Consequence for the dress decision

904 draw calls at spawn, against R0's headless bill of ~2,100 scene-dress meshes
/ 510 materials. The cull-vs-merge question is now answerable with numbers
rather than guesses: the merge's ceiling is visible, and the cull's benefit can
be measured by the same `perf()` call before/after.

## Reproduce

```bash
npm run test:pck-serving                     # the serving law (fails-first proven)
npm run verify:pack                          # the DEPLOYED bytes (fails until the fix deploys)
```
