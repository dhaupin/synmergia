### Added

- **Checked-in leaf manifest and drift guard (T141-SYN-M8BQZ).** Added `game/data/leaf_manifest.json` (104 runtime-config leaves) with each leaf's path, reader file + symbol, reason, and declaring round, generated from `scripts/gen-relations.mjs`. Added `scripts/check_leaf_manifest.mjs` (`npm run check:leaf-manifest`) and chained it into `npm run check:data`; it reads the live tree and fails on an undeclared new leaf, a missing record, a missing reader file/symbol, or a leaf that gained a graph edge.

### Changed

- **Dead-reader cuts (T141-SYN-M8BQZ).** Round 10 cut seven unread runtime-config records: `item_tallow_candle`, `block_ref_cube` (and its smoke calibration `.glb`, with `scripts/blender_smoke_test.sh` now staging outside `data/models`, `test_model_lod` registry pin 104 -> 103), `target_dwelling`, `gate_qos_trade`, `gate_qos_item_action`, and the `arena`/`raid` instance TTL leaves. Graph: 58 families, 1436 records, 3597 Codex edges, 104 orphans/leaves, 0 non-leaf orphans, 0 dangling, baselines `[]`; leaf manifest guard OK.
