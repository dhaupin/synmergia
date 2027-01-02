# T057 -- entity logs gated + boot/perf audit of the 4 backlog items (walked live)

Walked the full journey (Start -> Continue offline -> Create New -> Human ->
Warrior -> Enter World) to profile the LIVE world, then investigated the four
backlog items. Three of the four dissolved under measurement -- which is the
point of measuring before touching:

1. LIVE world (profiled, NO bottleneck). Headless world: 8 nearby bodies,
   tick 0-1 ms, 60 fps. The earlier tick optimizations hold; the steady-state
   hot path is healthy at current scale. Real scale risk is architectural
   (entity count), not a quick fix.
2. BOOT (5.78 s) is NOT autoloads. Bracketed with Time.get_ticks_msec() probes:
   AdapterRegistry (autoload #1) starts at ~5.53 s, so the entire cost is BEFORE
   any autoload -- Godot engine init + GDScript parse of the 113 autoload
   scripts (2.7 MB) + their preload chains, in DEV/project-run mode. Autoloads
   cost ~280 ms; DataService load 227 ms. Godot 4 dev mode has no persistent
   GDScript bytecode cache; a release EXPORT pre-compiles bytecode, so the
   shipped client does not pay it. It also dominates every test run (~5.5-9 s
   per `--script` boot), which is why the test loop is slow. No safe quick fix:
   reducing it means fewer/smaller autoloads or fewer preloads (architectural).
3. DATA LOAD (810 resources) measured at 227 ms (load_all_data). Small; not
   worth a lazy-load refactor that risks empty catalogs.
4. ENTITY LOGS (shipped, this task). A world load emitted 90 per-entity
   "Registered / Stored spatial state / Restored spatial state" DEBUG lines.
   Gated behind `EntityService.verbose_entities` (default false,
   SYN_ENTITIES_VERBOSE=1). Receipt: same journey emits 90 with the flag, 0
   without. Complements T055's release=INFO (already silent in production);
   this keeps a DEBUG dev run's log clean during a load burst.

Receipts: parse 1373/0; smoke 19/0; test_entity_autoload 8/0; journey entity
lines 90 (verbose=1) vs 0 (verbose=0); live world tick 0-1 ms, 60 fps.
