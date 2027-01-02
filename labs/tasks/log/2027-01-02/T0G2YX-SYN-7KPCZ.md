# T0G2YX-SYN-7KPCZ -- NET: the tick's bytes ride as base64, and the client leg that decodes them

Row minted after #581 landed the wire-byte budget. Its title said "intern row
paths on the wire -- the table once per peer, rows by index, and the client leg
that resolves it". This round measured the payload BEFORE building that, and
the measurement moved the target: interning is 2% of a tick, while the byte
encoding is 95%. The row is retitled to what the round actually shipped, and
the interning plan is retired ON ITS OWN NUMBER rather than carried as a TODO
-- a path table is a second wire contract and 2% does not buy one.

## What a tick payload actually costs

A probe on the REAL tick row shape (`T3.diff_states` ->
`[path, old_hash, new_hash, value_bytes]`) with 8 changed entity rows:

| part | bytes | share |
|---|---|---|
| path strings | 152 | 2% |
| the two 32-byte hashes | 2,409 | 31% |
| the value blob (`var_to_bytes`) | 5,024 | 64% |
| total payload | 7,803 | |

The wire is `JSON.stringify` (`_serialize_payload`), and JSON types a byte as a
DECIMAL NUMBER: 32 bytes cost ~120 chars, the value blob ~3.5 chars per byte.
So 95% of a tick was binary spelled out as numbers, and the path -- the thing
the last round planned to intern -- was 2%.

**Path interning is therefore not done, and the number is the reason.** A path
table is a second wire contract; 2% is not worth one. (The scoped broadcaster's
`{op, path, v}` rows are a different door -- the scale harness's -- and their
73 B rows are dict-shaped, not this shape.)

## The client leg was broken, and that is the same defect

`T3.apply_diff` wants `PackedByteArray` in slots 1..3. A payload that crosses
JSON delivers them as `Array` of floats, and the assignment failed:

```
SCRIPT ERROR: Trying to assign value of type 'String' to a variable of type 'PackedByteArray'
client root after apply_diff bytes=0 matches_server=false
```

So a diff that crossed the wire never moved the client's tree at all: the root
came back empty and the client would ask for a full resync (which is the door
`_request_full_state_sync` exists for). The round fixes both halves with ONE
pair of functions, because they are one contract:

- `encode_wire_payload` (server): each byte field becomes base64 (4 chars per
  3 bytes); `null` stays `null` (a delete), empty bytes stay `""` (which is not
  `null`), and a non-T3 row passes through untouched.
- `decode_wire_payload` (client, called once at the top of
  `_process_reassembled_world_state`): base64 -> `PackedByteArray`, with a
  round-trip check (a corrupt base64 string decodes to *something*, so only the
  round-trip proves the bytes are the bytes that were sent). A row that will not
  decode is DROPPED and counted -- never applied, because applying it would
  write a value the server never sent.
- The legacy decimal-number form still decodes, so an old sender still lands.

## The receipt

| measurement | before | after |
|---|---|---|
| 4-row tick payload | 3,649 B | **1,400 B (38%)** |
| per row | 912 B | **350 B** |
| client applies the diff | no (root size 0) | **yes (root matches the server's)** |

Fails-first proven: with `payload = decode_wire_payload(payload)` replaced by a
`pass`, `test_net_aoi_scope` reds "the client leg applies a wire diff" and "a
corrupt row is refused by name", and greens again when restored.

Arithmetic (labelled as arithmetic, not measured): 101 visible rows x 100 peers
at 912 B is 9.2 MB/tick; at 350 B it is 3.5 MB/tick. The scope cut from #581
decides how many rows a peer sees; this round decides what a row weighs.

## What this does NOT claim

- No ladder re-run: the scale harnesses send the dict-row door
  (`broadcast_world_state_scoped`), not the tick's four-slot rows, so their
  byte figures do not move. Their rows are 73 B with small `v` payloads; the
  production row carries two hashes and a value blob.
- Chunk count follows payload size (`MAX_CHUNK_PAYLOAD`), so fewer bytes mean
  fewer packets, but that is a consequence, not a separate measurement.

## Gates

- `test_net_aoi_scope` (net set): the five new legs pass; fails-first proven.
- `--set net` and `--set smoke` on the branch.
