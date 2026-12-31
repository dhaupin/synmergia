# Receipts for the task store

`creadev-tasks check labs/tasks --strict` grades the keys a receipt cites: a
receipt naming a key no row lists is `unknown-report-key`, and `--strict` fails
on it. The default receipts directory is `reports/` beside the store, which is
this one.

`labs/reports/` holds the receipts written before the store existed (T001 to
T162) and is not graded: those keys are history, carried into
`labs/tasks/log/`, and the store's rows start after the adoption. A receipt for
a row in this store goes here, named `T<slot>-SYN-<nonce>_<SLUG>.md`.
