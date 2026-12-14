# 0015. Keep export and reader checks tied to one edition

Accepted 2026-12-12. See D139.

A release combines PostgreSQL records, approved text, exclusions, source alignments
and pinned regulator responses. A read-only transaction alone can see more than one
committed version during a build. A valid Python decimal can also exceed the reader's
precision.

Check both destinations against each other and protected inputs before allowing
cleanup. Refuse symbolic-link destinations. Read all database tables in one
read-only repeatable-read transaction. Keep correction metadata and SEC chain facts
across the entire history even when omitting event bodies outside the export window.
The transaction does not cover files. Use a frozen set of pins and approval files
and verify the resulting edition against those same inputs.

Keep the arbitrary-precision canonical formatter. At the bundle boundary, require
plain canonical text, at most 38 digits after leading zeroes, and a scale no larger
than 128. Reject values beyond the reader contract without rounding. Run the same
vectors on both platforms.

Keep parsed financial inputs local to one verifier. Use separate keys for annual
and accession-specific quarterly parses. Compare each expected figure independently.
Recheck the full contents of an incoming filing snapshot under the parent row lock
before skipping a child replacement. An unchanged row count alone proves nothing.

A deterministic template batch can be regenerated. Flush it before a model call
and at normal completion. Continue checkpointing each generated pair separately.
Evaluation diagnostics are advisory. Changing blocking verdicts requires a versioned
aligner, independent evaluation, and fresh verification of the affected edition.
