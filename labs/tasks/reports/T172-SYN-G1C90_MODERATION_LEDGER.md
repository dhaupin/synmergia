# T172-SYN-G1C90 -- the moderation brain counts, alerts and keeps a row, even with the switch off

Task key: `T172-SYN-G1C90`. Lane: Experiences. Issue #482.

## The defect, measured on `cairn`

`GameConfig.AutoResponse.ENABLED` is `false`, and `_on_exploit_detected` returned
on its **first line**:

```gdscript
func _on_exploit_detected(player_id, exploit_type, details) -> void:
    if not _enabled:
        return
```

So a confirmed speed hack, teleport hack, item duplication or spam burst with the
shipped configuration:

- incremented **no** counter,
- wrote **no** ledger row,
- alerted **no** moderator,
- logged **nothing** a person would read.

Detection with no trace is worse than no detection: it reads as "nothing
happened", and an operator reviewing an incident has nothing to review.

Two more defects sat behind the same switch:

1. **`_persist_exploit_counts` had ZERO callers** (`git show origin/cairn:game/core/services/auto_response_service.gd`
   names it once, at its own definition). Even with enforcement switched on, a
   count never reached storage.
2. **It rode the UNNAMED `"default"` store** (`DictStore.new()`), which is plain
   memory on a memory backend -- so a restart forgave every suspicion score. The
   manifest already declared `"auto_responses": "AutoResponseService"`, and the
   name was in neither `DURABLE_STORES` nor a named consumer: a declaration with
   nothing behind it.

## The law this round installs

**Observation and enforcement are two decisions, and only one of them is a
switch.**

- **Observation is unconditional**: every detection increments the pair's count,
  writes the ledger row (`auto_responses`, one row per player) and alerts a
  moderator. A burst inside a 5 s window collapses to ONE alert with the running
  count in the message (the frame's `ADMIN_ALERT` kind has a zero dedupe window on
  purpose, so the collapse lives in the service and never drops the first). The
  moment a detection reaches its authored confirmation threshold (speed hack 3,
  teleport 2, duplication 2, spam 2) an **unthrottled** escalation says
  "confirmed ... Manual review needed".
- **Enforcement stays opt-in** (`_enabled`, documented as the ENFORCEMENT switch):
  mute, kick, ban. Auto-banning on a heuristic by default would ban real players
  on a false positive, which is why the destructive half keeps its switch. A
  **warning is information, not a restriction**, so the first spam offense still
  tells the player even with enforcement off.
- **One owner for "confirmed"**: the escalation moved out of
  `_handle_speed_hack` / `_handle_teleport_hack` / `_handle_item_duplication`
  (which had their own `if not auto_ban:` alert) into `_observe`, so the alert and
  the action can never disagree about when a detection is real, and the alert no
  longer depends on which switch is on.

## The store is a named authority row, with its receipt

`test_durable_stores` pinned `auto_response_service.gd` in `AUTHORITY_UNNAMED`
with the reason "exploit counters that TRIGGER moderation ... Needs a
server-side backend". That reason is right, and the answer is to **name** the
store so a server backend can hold it -- not to leave it in a store that dies
with the process. The pin is deleted, `"auto_responses"` joins
`BackendFactory.DURABLE_STORES` and the test's `NAMED_SERVICES` / `STORE_PREFIX`
maps, and the receipt the gate asks for lives in that file's header:

- **WHAT**: one row per player, `{exploit_type: count}`. A count only RAISES a
  response; no row grants a privilege and no row is read to admit anyone.
- **WHO**: the service on the authoritative server, from
  `SecurityService.exploit_detected`. The client carries the same autoload, so a
  rewritten client copy can only suppress its OWN auto-response -- it cannot ban,
  mute or admit anybody.
- **WHY**: a count that dies with the process is a suspicion score a restart
  forgives.

## Receipts

`game/tests/test_auto_response_observes.gd`, filed in `[net]`, **11 legs green**:

| leg | rule |
|---|---|
| 1 | the enforcement switch is OFF (the shipped default) and observation must still run |
| 2 | a detection with enforcement off is **counted** |
| 3 | ... and **alerts a moderator**, naming the exploit |
| 4 | ... and the row lands in the **named** store, and NOT in the unnamed one (negative control) |
| 5 | enforcement off: five detections, **zero** mute/kick/ban, zero bans |
| 6 | the confirmation threshold escalates **once**, with enforcement off |
| 7 | a five-event burst collapses to ONE alert **and** is counted five times |
| 8 | a first spam offense still **warns the player** with enforcement off |
| 9 | enforcement ON still **mutes** on the second spam offense (no regression) |
| 10 | `auto_responses` is declared durable in `BackendFactory` |
| 11 | the autoloads the legs need are present |

**Fails-first, measured**: with the old service restored
(`git stash push game/core/services/auto_response_service.gd`), the same suite is
`5 passed, 5 failed` -- counted, alert, ledger, confirmation and warn all red, and
the file restored byte-identical afterwards.

## Gates run here

- `scripts/godot_test_runner.sh test_auto_response_observes test_auto_response_signals test_durable_stores`
  -- the new gate, the pre-existing signal suite (unchanged, green) and the store
  gate (which caught the pin on the first run, as designed).
- `scripts/godot_test_runner.sh --set smoke --set net` (JOBS=2).
- `scripts/godot_test_runner.sh --lint-sets` -- 879 names, every runnable test
  filed.
- `scripts/tasks_gate.sh`.

## What a code-reading attacker can do

Nothing new. The ledger is written by the service from a server-side signal, and
every action it feeds (mute, kick, ban) runs on the server that reads its own
row. A client-side copy of the autoload can suppress its own responses and
nothing else -- and with enforcement off by default it has no response to
suppress anyway.
