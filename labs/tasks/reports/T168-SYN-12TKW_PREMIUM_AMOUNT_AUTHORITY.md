# T168-SYN-12TKW -- the processor owns the premium amount

Follow-up to `T167-SYN-12TKW` (#524). One line was left open there: the
premium grant credits the figure the ORDER ROW carries, so the row was the
authority for what a `"complete"` pays out. This round moves that authority to
the processor and pins it.

## The contract

`game/core/economy/payment_provider.gd` (the contract file) now states it:

> `"complete"` carries `sigils`: the AMOUNT the processor authorises for this
> order. The processor is the AUTHORITY for the amount, not the client: the
> shop credits the order's quoted figure only when the two agree, and a
> `"complete"` with no figure (or a different one) is refused with the order
> left open, so a corrected report can settle it. A provider that cannot state
> an amount cannot pay out.

`AGENTS.md` carries the same law beside the durable-store law from #524.

## The behaviour

`PremiumShopService.poll_purchase`, on `"complete"`:

| processor reports | before | now |
|---|---|---|
| the quoted figure | pays | pays (once, then closes) |
| MORE than the quote | pays the quote | **refused**, order open, `status: "mismatch"` |
| LESS than the quote | pays the quote (**mints the difference**) | **refused**, order open |
| no figure at all | pays the quote | **refused**, order open |

The under-stated row is the one that matters: the processor collected for a
smaller pack while the row still paid the bigger figure, so the shop invented
sigils no one bought. A mismatch is logged (`GameLog.warn`) with both figures,
returns `{status, message, quoted, authorised}`, and does NOT emit
`purchase_completed` or `purchase_failed` -- the order is neither paid nor
closed.

Both shipped providers state their figure on every complete leg:

- `manual_payment_provider.gd` -- `_sigils_of(pid)` from the row it priced at
  open (poll + operator fulfil).
- `webhook_payment_provider.gd` -- `order.sigils` on all four complete answers
  (poll, the idempotent replay, the `checkout.completed` event, the fulfil).

## Gate

`game/tests/test_premium_amount_authority.gd` (new, registered in `[economy]`):

- A. over-stated -> `mismatch`, purse untouched, order still open, no signal
- B. under-stated -> `mismatch`, purse untouched
- C. figureless -> `mismatch`, purse untouched
- D. agreeing figure -> pays exactly once, order closes (positive control)
- E. the manual and webhook providers both answer `complete` carrying their
  SKU's sigils

Fails-first: with `if quoted_sigils <= 0 or authorised_sigils != quoted_sigils:`
replaced by `if false:`, leg A reds
(`an over-stated amount was not refused: { "status": "complete", "sigils": 5 }`).

Receipts:

```
test_premium_amount_authority  PASS
test_premium_shop_loop         PASS
test_webhook_armor             PASS
test_webhook_transport         PASS
test_black_market_gamble       PASS
test_premium_lock              PASS
test_payment_skus              PASS
=> 7 passed, 0 failed
```

## What is still waiting

Nothing about the amount: it is now a processor-contract question, and the
contract is enforced. The ten authority rows from #524 still need
`STORAGE_BACKEND=postgres` to be enforced at all -- that is a deployment, not a
code change.

## Filed elsewhere

`dhaupin/appstruct#139` -- `task_ids.py next` allocates below the live maximum
and repeats the same number (the collision the gate caught last round). Not
patched here: the fix belongs in the allocator.
