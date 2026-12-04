# ADR 0012 · Preserve exact review provenance for event editions

The December 3 owner review approved a frozen bilingual study edition. The normal bundle
export and verifier can reuse 19 pairs from it with their original Codex input hashes and
approval records. The tracked receipt identifies the source review snapshot and the exact
hash approved for each filing and language.

The exporter recomputes each input hash from the current release source text using the
recorded edition prompt and the current neutrality lexicon. The standalone verifier checks
the receipt, the same exact-text approval hash and the lexicon version. The normal guard,
faithfulness and figure checks still apply. The December study's complete Walmart input
cannot be reproduced from the capped corpus field. Alphabet's prior lines need a new
source-aligned pair. Those two study pairs are outside the receipt used for carry-forward.

The receipt explicitly retains the two already-approved December unit-sales pairs for Kia
and Hyundai. For the categories eligible for DART templates, reviewed editions may carry
only the named exceptions. Generation, export and standalone verification apply that rule
using the filing regulator and category. Other table filings follow
[D78](../DECISIONS.md#d78--table-filings-get-their-figures-from-the-table-and-a-template-summary--2026-11-19-accepted).
Generation skips a reviewed pair when both receipts and current input keys match, keeping
repeat runs within the free-tier budget.
