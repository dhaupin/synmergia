# T0G2RV-SYN-01Q6P -- BOARD: staging publishes a playable web build, and a lane claims its own row

Three standing items from dhaupin, and the board change that makes them normal.

**1. Staging publishes a playable web build.** The link is
`https://staging.synmergia.pages.dev/` -- the Cloudflare Pages branch alias of
`staging`, a PREVIEW deployment of the same project, so no second site.

It was not playable when I looked: `/game/game.wasm` answered **503 `R2_GAME_WASM
binding missing`** and `/game/game.pck` answered **404** (production answered
200/38.8 MB and 200/36.3 MB). The preview environment has no R2 binding, and
there is no `wrangler.toml` in the tree, so that binding is dashboard-only.

Repo side, so the lane is one click away from working: one bucket serves both
sites, so the OBJECT KEY is the whole isolation. `functions/game/r2-key.js` now
answers which keys a request may read -- production the bare key, a `staging.`
host `staging/<key>` first -- and all five Functions use it (pack, wasm, terrain,
audio, models). The pack does NOT fall back: a staging host with no
`staging/game.pck` refuses by name instead of serving production's content under
staging's shell. The engine binary, terrain, audio and models DO fall back,
because staging's CI only builds what changed. `web-ci.yml` now publishes on push
to `staging` as well as `main`, under that prefix, and the hash commit-back stays
main-only (a hash commit on staging would leave it ahead of main and break
`staging-ff-sync.yml`; a staging host revalidates the pack instead). The lane
also closed a hole: `functions/**` matched NO workflow, so a Functions change ran
nothing -- it is in the paths now, with the new test beside the shell law.

Receipt: `scripts/web_probe/test_staging_pack.mjs` drives the real `onRequest`
of three Functions -- staging reads `staging/game.pck`, production reads its own
under the same bucket, a staging host with no staging pack 404s, staging
revalidates while production stays immutable, and wasm/terrain fall back. 9/9
pass; fails-first proven by forcing `isStagingHost` false (three legs red).
`test_pck_serving.mjs` still passes (1/1).

**2. `next --claim` is the door, and the row IS the brief.** The board already
carried everything a lane needs (`next` prints both open rows with full titles);
what was missing was the rule that a lane PICKS its work. AGENTS.md said the
opposite -- "the worker receives the key in its launch prompt and stops if it is
missing; it never picks its own" -- which is the hand-written brief this item
retires. `AGENTS.md` and `labs/TASKS.md` now say: `next labs/tasks --claim <tag>`,
and if a row cannot be started as written, fix the ROW
(`set <KEY> --title ...`), never a brief somewhere else.

**3. The claim rule, in AGENTS.md.** One row at a time; claim before work; close
with the PR link (`close <KEY> --link '#565'` -- a REF, not a URL; the CLI
refuses a full URL by name); run the focused gate sets for
the touched files before merging (`scripts/test_select.sh` names them, JOBS=2,
one set at a time, the full sweep is CI's).

Dogfooded on this round: minted `T0G2RV-SYN-01Q6P`, claimed it, and closed it
with this PR's link -- so the row this work is filed under is the row the process
produced, not a brief someone wrote.

Known follow-up: the lane file's generated header still says "What shipped
belongs in `log/<date>.md`", which the round-file change made stale. That text is
rendered by the CLI, so it belongs in appstruct (`store.ts`), not here.
