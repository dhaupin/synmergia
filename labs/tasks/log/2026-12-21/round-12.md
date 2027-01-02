# Session 2026-12-21 (mycelium lane, part 3) - the load loops stop paying per key

Task key: `T069-SYN-96MXM`.

**The next lever was batching, and it was 23 loops.** Every service that keeps a
ledger loaded it with

```gdscript
for key in store.all_keys():
        x[id] = store.get_value(key)
```

one HTTP round trip per entry. On the mycelium bridge a round trip is ~0.75 ms
of the ~0.9 ms a statement costs, so a 300-entry ledger was a 300-trip boot
bill. `DictStore.load_prefix(prefix)` is now the door: the key list and then
ONE batched read, two trips whatever the size, values decoded exactly as
`get_value` decodes them.

Measured through the real bridge (300 keys, `bench` on the wire):

| load | time | rate |
|---|---|---|
| `all_keys()` + N x `get_many([k])` (old) | **186.2 ms** | 1,611 entries/s |
| `all_keys()` + 1 x `get_many(keys)` (new) | **3.8 ms** | 78,148 entries/s |

49x on that leg, and the gap grows with the ledger (old is O(N) trips, new is
O(1)).

Converted (all in one mechanical pass, each site's prefix preserved):
account_rollup, auto_response, achievements, player_lock, same_account_transfer,
skill_academy, vendor buyback, world gateways + events, loot, premium shop,
security restrictions, webhook payments, flywheel, matchmaking_qos, ward_gate
embargo, death_features (stats + streaks), chat (ignored + settings), faction
(three prefixes), fairness (three), territory (runtime state, and its ERASE loop
now `erase_batch`), quest_service.

`test_dict_store_load_all` (adapters, `[frame]`) pins the law: 2 reads for 50
keys, the OLD loop's 51 as the negative control, values identical to
`get_value`, an exact prefix filter, and an absent prefix costing no value read.
Smoke 23/23, the 22 affected service tests green, adapter tests green.

### The save side, and the dead counter it uncovered

`DictStore.save_batch(entries)` is the mirror door: every value encoded exactly
as `set_value` encodes it, ONE `set_many` call. It had to be a new method --
`set_batch` only stores non-empty Dictionaries and ERASES anything else, which
is pinned as a negative control in the test (a scalar handed to `set_batch`
disappears; `save_batch` keeps it).

One real caller: `CoordinatorService._persist_state` wrote FIVE keys per call,
and that call fires on every shard registration and player presence change --
3.92 ms -> 0.99 ms (4x). Its `_load_state` now reads the same prefix in two
trips instead of five.

The save-side survey found the rest already right: market board, zone
instances and world events are written as ONE aggregate key, and every
`_persist_*` is a write-or-erase pair on one key. There is no other N-key save.

**The test found a dead reader.** The KV envelope JSON-types every number, so
`42` written by `set_value` reads back as `42.0` -- and
`CoordinatorService._load_state` asked `if hlc_data is int:`, which never
matched, so the HLC logical clock restarted at 0 on every boot. The reader now
accepts a number and `int()`s it. `test_dict_store_load_all` leg
`an_int_reads_back_as_a_float` pins the envelope law for both doors so the next
`is int` reader fails here instead of silently doing nothing.

### The WAL row assembler moves to Rust (mycelium side)

`mycelium/store/wal.py` encoded a `put_many` frame one row at a time in Python:
key prefix, payload length, the float32 copy, then a CRC32 over the body. That
loop was the bulk-write bill -- 77 of a 124 ms 5,000-row encode.

`crates/mycelium-core/src/wal.rs` now owns the row assembly, exposed as
`encode_wal_put` / `encode_wal_put_many_json` and reached through the same
`MYCELIUM_NATIVE` switch as the codec and scan lanes (auto / off / on / shadow,
with the Python encoder as fallback AND as the shadow oracle).

The payload JSON did NOT move, and that is the design, not a shortcut. CPython's
`json.dumps` escaping and float repr are the bytes every existing WAL was
written with, so a second implementation could only drift. Instead the whole
batch's payloads go through ONE `json.dumps` (one call instead of one per row)
and a structural scan in Rust cuts the array back into per-row slices -- byte
identical by construction. A ragged batch (the frame format allows a different
width per row, a matrix does not) stays on the Python path rather than being
refused.

Receipts on this host, 5,000 rows at 32D:
- `encode_record`: 27.2 ms -> 7.8 ms (3.5x)
- `MyceliumDB.put_many`: 43.4 ms -> 22.7 ms (1.9x)
- a 5,000-row `INSERT ... VALUES (...),(...)` through the bridge's HTTP door:
  172.5 ms -> 157.4 ms (1.10x) -- the SQL parse, payload clone and index work
  is the rest of that bill, which is the engine lane's, not the log's.

`tests/test_wal_native.py` pins byte equality across every record shape, a
200-payload randomized corpus (unicode, control characters, big ints, floats,
nesting, nulls), the ragged fallback, and a shadow run that must fail on a
drifted frame. Rust unit tests pin the frame layout, the v1/v2 header split, the
`null` sentinel, and the array splitter's string/nesting handling.
