### Added

- **A promote publishes a playable staging client (#565).** `https://staging.synmergia.pages.dev/` is the Pages branch alias of `staging`; `web-ci.yml` now publishes the pack on every push to `staging` as well as `main`, under a `staging/` prefix in the same bucket. `functions/game/r2-key.js` is the one reader of that key: production reads the bare key, a `staging.` host reads `staging/<key>` first. The pack never falls back (a staging host with no `staging/game.pck` refuses by name); the engine binary, terrain, audio and models do, because staging's CI only builds what changed. A staging host revalidates the pack, so no hash commit-back is needed and `staging-ff-sync.yml` stays clean. `functions/**` now triggers a workflow at all.

### Changed

- **A lane claims its own row (#565).** `creadev-tasks next labs/tasks --claim <tag>` is the door: one row at a time, claim before work, close with the PR link, and run the focused gate sets for the touched files before merging. The row is the brief -- a row that cannot be started as written gets its title fixed, not a brief written elsewhere.

### Fixed

- **The Pages PREVIEW environment has no R2 binding**, so `/game/game.wasm` answered `503 R2_GAME_WASM binding missing` and `/game/game.pck` answered 404 on `staging.synmergia.pages.dev`. The repo side is ready (`DEPLOY_WEB.md` section 4b); the binding itself is one dashboard step (Settings -> Bindings -> R2 -> Preview).
