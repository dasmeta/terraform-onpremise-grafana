# Feature Specification: Replicated storage query failover

**Branch**: `012-vmstorage-failover`
**Created**: 2026-12-01
**Status**: Ready for planning
**Input**: Improve shared monitoring defaults so two storage nodes may stay on reclaimable capacity and queries continue when either node is healthy.

## User Scenarios & Testing

### User Story 1 — Continue monitoring through one storage loss (P1)
An operator running two replicated storage nodes needs reads and writes to continue while either one is unavailable, without changing capacity class.

**Independent test**: Seed fully replicated data, stop each storage process in turn, and verify expected query values and new-write visibility through the survivor. When both are unavailable, return an error.

### User Story 2 — Merge available replica histories (P1)
When healthy replicas contain different historical samples, an operator needs available histories to be combined rather than dropping the slower replica for speed.

**Independent test**: Seed disjoint replica history, query with both available, and verify the union and deduplication. Demonstrate the known missing-history limitation when the sole holder is unavailable.

### User Story 3 — Preserve independent placement and controls (P2)
Operators need storage replicas on different hosts with controlled voluntary eviction, while caller scheduling and correctness overrides remain supported.

**Independent test**: Validate generated defaults and explicit overrides using plan-time tests and a pinned chart render; introduce no capacity-type selector or taint.

### Edge cases
- Both nodes unavailable: fail visibly.
- Historical samples lack a second copy: surviving-node query availability does not prove completeness.
- Writes during a one-node outage cannot have two distinct copies; recovery does not automatically repair copies.
- A caller explicitly requires all storage responses: honor that override and explain it disables single-node failover.
- Long release names and caller affinity: derive selector labels exactly as the chart does; preserve explicit overrides.

## Requirements
- **FR-001**: Keep write and query replication defaults at two; support a two-storage-node installation without requiring On-Demand placement.
- **FR-002**: Query all available replicas before merging instead of intentionally skipping the slowest healthy history.
- **FR-003**: Deny responses classified as partial while allowing the configured replica-loss tolerance; zero storage availability must error.
- **FR-004**: Prefer distinct storage hosts and one permitted voluntary disruption while preserving caller overrides.
- **FR-005**: Verify actual pinned-version runtime behavior locally in addition to configuration assertions.
- **FR-006**: Document incomplete replication, recovery limitations, existing-data qualification and removal of explicit strict overrides needed for adoption.
- **FR-007**: Preserve storage replica count defaults, PVC identity/size/class, retention, deduplication interval, service identity and platform neutrality.

## Success criteria
- **SC-001**: Queries return expected replicated values with either node unavailable and reject zero healthy nodes.
- **SC-002**: New writes remain queryable from the surviving node during a single outage.
- **SC-003**: Both healthy histories contribute; overlapping samples are not double-counted.
- **SC-004**: Pinned rendering prefers different hosts without adding capacity-class constraints.
- **SC-005**: Automated negative tests explicitly expose missing-copy history after alternating failures rather than falsely passing it as complete.

## Assumptions and scope
This is a shared default availability improvement, not automatic historical repair. Exactly two nodes cannot maintain two copies while one is down. Existing full-history failover guarantees require verified copy completeness or a tested repair/replicated-ingestion design. Deployment, production failure tests and changing existing consumer overrides are not authorized by this module PR.
