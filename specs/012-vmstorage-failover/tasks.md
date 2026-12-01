# Tasks: Shared storage query failover

## Setup
- [x] T001 Isolate refreshed origin/main and verify pinned sources/binary checksums.
- [x] T002 Resolve two-node availability/completeness tradeoffs in research.md and plan.md.

## User story 1 — single-node availability
- [x] T003 [US1] Add native mocked configuration tests in tests/victoria-metrics-failover.tftest.hcl and capture baseline failures.
- [x] T004 [US1] Add opt-in actual-binary runtime tests in tests/victoria-metrics-failover.py for each survivor, writes and zero storage.
- [x] T005 [US1] Update shared child defaults in modules/victoria-metrics/main.tf.

## User story 2 — correctness boundaries
- [x] T006 [US2] Verify disjoint/duplicate healthy history and explicitly demonstrate missing-copy limits after alternating outages in the runtime test.
- [x] T007 [US2] Document safe adoption and limits in child/root README.md and examples/victoria-metrics-failover/.

## User story 3 — placement and overrides
- [x] T008 [US3] Verify PDB/preferred affinity, release-derived labels, caller overrides, pinned render and unchanged PVC/count defaults.

## Delivery
- [x] T009 Run focused verification, review diff/metadata and record results in validation.md.
- [ ] T010 Publish module PR, link private tracking privately and leave deployment/release/adoption gates explicit.

Dependencies: T001 -> T002 -> T003/T004 -> T005 -> T006 -> T007 -> T008 -> T009 -> T010. Tests and research may be independent; implementation is sequential. Deployment and release are not part of these tasks.
