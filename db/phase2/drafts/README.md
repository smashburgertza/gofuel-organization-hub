# Phase 2 hardening — drafts, NOT applied

These two files are unfinished drafts written on 18 December 2026 for the seven findings of the independent Phase 2 review.
They have **not** been applied to the database, have not been run, and no test has been executed against them.
The live database is unchanged from commit d02de2a (122 functions, identical to the repository source).

- `07_hardening_access_evidence.sql` — findings 1 and 7 (granular authorization, record-specific evidence).
- `08_hardening_engine.sql` — findings 3, 4, 5 and 6 (tank supply snapshot, case lifecycle, day locking, accounting events).

Still to write: finding 2 (per-tank stock gap analysis and the dashboard), the backfill of the stale cash case,
the hardening test harness, the matching screen changes, concurrency tests, screenshots and the documents.
