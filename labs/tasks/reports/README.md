# Receipts for the task store

`creadev-tasks check labs/tasks --strict` grades the keys a receipt cites: a
receipt naming a key no row lists is `unknown-report-key`, and `--strict` fails
on it. The default receipts directory is `reports/` beside the store, which is
this one.

`labs/reports/` holds the receipts written before the store existed (T001 to
T162) and is not graded: those keys are history, carried into
`labs/tasks/log/`, and the store's rows start after the adoption. A receipt for
a row in this store goes here, named `T<slot>-SYN-<nonce>_<SLUG>.md`.

## The split is temporary

Two receipts homes exist because the tool cannot yet declare "these receipts
are history" (appstruct#134). When that marker lands, the split collapses back
to ONE home -- `labs/reports/`, graded with the boundary declared -- and the
collapse is recorded on the adoption row T0G06V-SYN-26635. Until then this
directory stays the graded half and the archive stays ungraded.
