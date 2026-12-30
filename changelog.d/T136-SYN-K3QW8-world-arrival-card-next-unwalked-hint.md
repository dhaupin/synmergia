### Added

- **Arrival readout speaks the next unwalked place (T136).**
  `SplashBanner.next_unwalked_hint_line()` reads
  `DataService.next_unwalked_hint()` over the local player's
  `ZoneManager.visited_place_ids()` ledger, and a new `NextUnwalkedHint` label
  under the first-sight line shows `Next unwalked: <title>` or
  `Every place here is walked.` on zone and band cards. Same helper, ledger
  and wording as the Chronicle and Codex; no new panel, data field or art.
- **Focused receipt `game/tests/test_world_next_place_hint.gd` (6 checks).**
  Proves the card hint matches the shared helper for an empty ledger, a real
  zone arrival, a second zone arrival, a band arrival, an all-main-zones ledger
  naming the first moon band, and an all-walked ledger. Pinned in
  `scripts/testsets.conf` under `[world]` and `[ui]`.

### Changed

- **`game/ui/components/splash_banner.gd`** adds the hidden-by-default muted
  `NextUnwalkedHint` label, sets it in `_play()` for zone/band cards (boss cards
  leave it hidden), keeps it in the card layout and includes it in the
  accessibility description when present.
