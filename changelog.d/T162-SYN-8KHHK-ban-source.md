### Fixed

- **A ban is now one durable row keyed by the account, read at the door
  (T162-SYN-8KHHK).** Bans lived in two books (`AppFirewall`'s in-memory
  dictionaries and `AnticheatService._banned_players`) and neither survived a
  restart: both wrote through the unnamed `"default"` store, which is plain
  memory on the memory backend. `AppFirewall` is now the one store, riding the
  named `"bans"` store (`BackendFactory.DURABLE_STORES`), and `ban_key()`
  resolves a character to its account, so a sibling character cannot walk past
  a ban its sibling earned. `AnticheatService`'s book is deleted, not dormant:
  its `is_banned` / `ban_player` / `unban_player` delegate to the ledger.
- **A row that cannot be read refuses entry.** `_load_bans` skipped any row
  that was not a Dictionary, i.e. it read a damaged ledger as "no ban" and
  admitted the account it was meant to hold out. Such a row is recorded in
  `_unreadable_bans` and `is_banned` answers `true` for it, with
  `get_ban_info` naming the condition. Denying is recoverable; admitting a
  banned account is not.
- **The ban door is one function, asked twice.**
  `NetworkManager.ban_refusal_for(id)` answers `""` or the reason to refuse;
  `_handle_character_select` and `LoginService.on_character_selected` both ask
  it, so a caller that reaches the identity door directly cannot skip the
  ledger. A missing ledger REFUSES -- a server that cannot read its ban book
  cannot judge a ban.
- **A ban reaches live sessions.** `enforce_ban(id)` drops every session
  sharing the ban key (the whole account) and `ban_player` returns the count;
  `sweep_bans()` re-reads the ledger every 5 s for every connected session, so
  a ban issued on another shard lands here too without a broadcast channel.

### Added

- **`BanAuthority` -- a ban wears the layered admin gate**
  (`core/admin/ban_authority.gd`). Permanent ban needs an ADMIN rung, a temp
  ban a GM rung (a guide may only issue up to one hour), and every action also
  needs a GM-class character resolved from the account record, a caller who is
  not banned, and a target that is not the caller's own account. `/ban` and
  `/unban` refuse with the authority's reason and audit the refusal.
  `refusal_for(...)` is the pure law; `refusal(...)` resolves the four inputs.
- **`test_ban_source` (12 legs, filed in `[net]`)** walks the whole path:
  named store, restart read-back, account keying, both doors, the session
  drop, the cross-process sweep, the reconnect, the unban, the unreadable row,
  and the layered gate. `scripts/security/fails_first_ban.py` removes each of
  the nine guards in turn and requires the suite to go red on the named leg.
