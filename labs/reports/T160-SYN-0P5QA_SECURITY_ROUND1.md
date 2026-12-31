# T160-SYN-0P5QA -- Security round 1: the money and identity triangle

Branch `security/T160-SYN-0P5QA-payment-identity` into `cairn`. Scope was the
owner's option D (money + identity); option C (anticheat / one ban source) and
the peer-to-account binding (C2) are the next rounds.

Every finding below was reproduced before it was fixed, and every fix carries a
test that fails on the bug. Two of them were also reverted to prove the test
catches the regression (fails-first receipts are named per finding).

## 1. The payment webhook refused a duplicate instead of confirming it

`game/core/economy/webhook_payment_provider.gd`

`handle_webhook` answered `refused: "That delivery names no open order on this
processor."` for ANY delivery whose order was no longer `pending`.

The transport's own once-law hid it: `webhook_transport.gd` keeps a per-process
ledger keyed by `delivery_id`, so a redelivery of the SAME delivery id was
re-acked from the ledger and never reached the door. A processor RETRY is not a
redelivery: it arrives with a NEW `delivery_id` and the same `purchase_id`. That
path hit the door, found an order already `complete`, and was refused -- so the
processor kept retrying a purchase it had already paid.

The door now answers the outcome an order already settled into:

- same `purchase_id`, same terminal result -> `complete` +
  `already_processed: true` (the honest answer to "did you get my money"),
- same `purchase_id`, DIFFERENT terminal event (a cancel arriving after a
  payment, or a completion after a cancel) -> still refused by name, because
  swallowing it would bury a real payment or refund decision.

Two smaller defects in the same file, fixed with it: the signature compare used
`if a[i] != b[i] or a[i] != c[i]`, which stops comparing at the first mismatch
(a timing oracle in the one place that must not have one), and it indexed with
`i % max(1, digest.size())`, which read past an empty digest instead of
refusing it.

Test: `game/tests/test_webhook_armor.gd` -- signature, freshness window,
idempotent repeat, conflicting-terminal refusal, and a compare that visits every
byte.

## 2. `invalidate_all_tokens()` invalidated one token

`game/core/services/login_service.gd`

The name was a lie. The body deleted only the token this process held, so a
second live session for the same account survived "every session is
invalidated" -- exactly the event that fires after a password restore. Measured
before the fix: two logins leave two rows; after invalidate-all the older row
was still present (`t1 alive=true`).

Two changes, and they are one law:

- **The epoch.** Every token row carries the epoch it was minted in
  (`_session_epoch_key`). `invalidate_all_tokens()` bumps the epoch, which
  retires every earlier token across every process sharing the cache. A
  per-account token index was the alternative and it is not enough: another
  shard's tokens are in its own cache entry, and the cache interface has no key
  scan to find them.
- **The door.** `validate_session(token)` answers which account a token belongs
  to, refusing unknown, empty, expired, logged-out and retired rows. Before this
  round NOTHING in the tree read `session:*`: the token was minted, stored, and
  never checked.

Test: `game/tests/test_login_session_tokens.gd` -- mint/store, resolve, logout,
invalidate-all (including that a login AFTER the bump still works), unknown and
empty tokens, and cache-TTL expiry. A retired row may linger until its TTL
because there is no key scan; what makes the invalidation real is that no door
will resolve it, and that is what the test asserts.

## 3. The session shared secret travelled in cleartext

`game/core/net/net_session.gd`

`MSG_HELLO` carried `"secret": _secret` over plain UDP. One sniffed handshake
held the key forever, and the key is the whole admission control.

Protocol 4 is a challenge-response:

- the host greets each peer the moment it connects with a fresh single-use
  nonce (`MSG_CHALLENGE`, `Crypto.generate_random_bytes(16)`),
- the guest answers in its hello with `HMAC-SHA256(secret, nonce)`,
- the host consumes the nonce and compares.

A hello carrying the plaintext secret is refused even when the secret is
CORRECT (it proved nothing, and accepting it would keep the cleartext path
alive), a hello with no challenge on record is refused by name, and a replayed
answer finds its nonce consumed.

The nonce source matters and is not `randi()`: a predictable nonce would let one
captured answer be replayed on a later connection handed the same value.

Test: `game/tests/test_net_handshake_secret.gd` (old form dead, secret absent
from every byte the guest sends, replay refused), beside the existing
`test_net_roster` / `test_net_two_clients`, which exercise the real handshake
both ways.

## 4. A documented admin guard that never ran

`game/core/admin/permission_manager.gd`, `game/core/schemas/character_data.gd`

`PermissionManager` granted ADMIN to a GM-class character and said the grant was
"guarded at login (`CharacterData.play_accepted`)". That law has **zero
callers**, and no independent "this account is an admin" source exists anywhere
in the tree -- `WardGateService` reads the GM role off the same class, so it is
the same fact. Holding a GM class IS the admin grant.

This round does NOT invent an admin identity source. It does two honest things:

- the comment now says the truth (a false security claim in source is its own
  hazard: the next reader assumes a gate),
- `play_accepted` gets the test it never had, both directions (a GM class is
  refused at a player level and accepted at an admin level; a normal class is
  open; an unknown class is refused at any level).

Test: `game/tests/test_admin_gm_gate.gd`.

**Decision needed from the owner:** where does admin status come from? An
allowlist in config, a signed admin credential, or an operator-held key are the
three shapes the repo could carry; none exists today, so wiring `play_accepted`
now would either brick GM classes or need a source invented for it.

## 5. The seed receipt was signed with a public key

`game/core/services/login_service.gd`, `game/core/autoload/network_manager.gd`

`Security.SERVER_HMAC_KEY` is empty by default, so `_get_server_hmac_key()` fell
back to `SHA256("synmergia_dev_hmac_key")` -- a constant that also shipped in
the client. `_get_client_server_key()` had the same fallback, so the client
verified receipts against the same public constant. Anyone could mint a receipt
for any four seeds and the client would accept it.

Now:

- **No derived fallback.** The key is the authored `Security.SERVER_HMAC_KEY`,
  else the `SYN_SERVER_HMAC_KEY` env secret (hex), else EMPTY. The env door is
  the same idiom `PAYMENT_WEBHOOK_SECRET` already uses, and it is the only one
  that is operable in a deployed build (the const is compile-time).
- **Fail closed, and first.** `build_seed_receipt` checks the key before any
  lookup and returns null with `seed_receipt_refusal = "the server signing key
  is not configured"`; `NetworkManager` sends that cause to the peer, so a
  missing key is a named refusal, not a crash and not a bare "failed".
- **The client does not invent a key either.** `_get_client_server_key` returns
  empty, and `_receive_seed_receipt` already refuses by name in that case.
- **Malformed hex is empty**, never a half-decoded key.

Test: `game/tests/test_seed_receipt_key.gd` -- five legs. Fails-first proven on
BOTH halves: restoring the server fallback fails leg 1 ("invented a signing key
... 32 bytes"), restoring the client fallback fails leg 3.

Documented for operators: `DEPLOY.md` section 6 and `.env.example` now carry
`SYN_SERVER_HMAC_KEY` and say that unset means no receipts.

## Two regressions CI caught that my local sets could not

Both are recorded because the miss is the interesting part, not the fix.

**`test_net_lobby` -- an open session refused every guest.** The
challenge-response demanded `HMAC(secret, nonce)`, and `HMACContext.start`
REFUSES an empty key (`ERR_INVALID_PARAMETER`, digest length 0). A lobby with
no password -- `host(port)` with the default secret, which is what the lobby
panel does -- therefore sent an empty answer and the host refused it as
"wrong secret": the seat leg went red, three assertions, guest never appears.
An open session has no secret, so it has nothing to prove; the host now skips
the answer check when `_secret` is empty (the challenge still costs the round
trip and the nonce is still consumed) and `_hmac_hex` answers empty instead of
asking the engine for a digest it will not produce. `test_net_handshake_secret`
gained leg 6 for exactly this (open session admits; the same empty answer is
still "wrong secret" when a secret IS set) and the fails-first proof is the
guard removed: leg 6 AND `test_net_lobby` both go red.

Why the local run missed it: `test_net_lobby` is filed in `[ui]` (line 790),
not `[net]`, so `--set smoke net economy` never ran it -- and my handshake
change is `game/core/net/**`, which `test_select.sh` maps to `net`. The PR's
plan job selected `all` here because the diff also touches `scripts/testsets.conf`
(an unclassified path selects `all` on purpose, and that is the only reason CI
saw it). It is now ALSO filed in `[net]`: it drives the real handshake over a
socket, so a handshake change must select it.

**`test_black_market_gamble` -- a test that pinned the OLD duplicate law.** Its
leg 5 asserted a duplicate delivery is `refused`; that is precisely the law this
round changed. It lived ONLY in `[data]`, so a payment change did not select it
and only CI's `all` saw it. The leg now asserts the new law in both directions
(a repeat of the settled outcome is `complete` + `already_processed`, a
CONFLICTING terminal event is still `refused`), leg 8 (the reboot book) the
same, and the test is now ALSO filed in `[economy]` -- it is a payment surface,
and a payment change must select it.

## Issues

**#404 (bind account and session to the multiplayer peer) -- partially
advanced, still OPEN.**

| #404 item | This round |
|---|---|
| 1. server-side login/session handshake binding peer to account | **open** -- C2, next round. `validate_session` is now the door it can use. |
| 2. character-select ownership check | **open** -- C2. `_handle_character_select` still accepts any `character_id`. |
| 3. call `play_accepted` in the live path / gate GM permissions | **open, and now needs a decision**: the law is correct and tested, but nothing can feed it an admin level. |
| 4. replace the shared HMAC with a private/public key, or stop treating the receipt as a trust token | **advanced, not closed.** The PUBLIC fallback is gone and an unconfigured server signs nothing. The trust model is still symmetric: the verifying client holds the signing key, so a modified client can still forge a receipt for itself. Only asymmetric signing closes that. |

**#403 (adopt `@creadev.org` packages) -- untouched, still OPEN.** Nothing in
this PR adopts a package, and #403 puts GDScript game logic out of scope while
this round is entirely engine GDScript. It is adjacent in subject -- the webhook
idempotence and compare work here is the in-engine half of what
`@creadev.org/lock` and `@creadev.org/payments` would offer a Node/Workers
bridge -- but the issue stays exactly as it was.

## Gates

- `godot --headless --import`: clean.
- Full `smoke`, `net`, `economy` sets (not only the touched tests).
- The four new suites by name, plus `test_seed_receipt`, `test_net_roster`,
  `test_net_two_clients`, `test_net_handshake_claims`, `test_front_door`,
  `test_e2e_flow`.
- `--lint-sets` (every new test filed in a set, so CI can see it).
- `docs-ci` relative-link check, `task_ids check`.
- Graph checks: not applicable -- no `.tres` relations changed.

## Held after checking (no change needed)

Every dangerous chat command (`/spawn`, `/boss`, `/horde`, `/weather-event`,
`/shardparam`, `/contentpack`, `/mesh`, `/chunk`, `/war`, `/tp`) routes through
`ChatService._require_admin` -> `PermissionManager.is_admin`, and the level is
derived server-side (`PlayerManager._permission_level_for`), never read from the
packet. `AppFirewall` bans are KV-persisted and consulted at character select.
The redis-bridge cache honours TTL on every backend.

## Next round

1. **C2 -- peer-to-account binding.** The login handshake on the wire, then a
   character-select ownership check against `AccountService`. This is #404 items
   1 and 2, and it is the one that makes the session token mean something.
2. **C3 -- one ban source.** `AntiCheatService` bans are a second store no join
   door consults (#405); `AppFirewall` is the one enforced.
3. **Asymmetric receipts** (#404 item 4): a server private key and a client
   public key, or drop the receipt as a trust token.
4. `bun audit`: one high (`source-map-js < 1.2.2`, GHSA-68fv-2mgg-jv7q via
   `@tailwindcss/vite` and `vite > postcss`) -- build-time only, bump pending.
5. `gitleaks`: 166 findings, all the `Task key:` convention; an allowlist entry
   is warranted so a real secret is visible in the noise.
