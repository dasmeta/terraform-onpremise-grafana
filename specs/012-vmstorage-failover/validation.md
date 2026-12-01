# Validation evidence

Date: 2026-12-01. No production resources changed.

## Configuration and chart
- Initial focused native tests failed on the old skip-slow/default-budget values, while the caller override test passed.
- Final tests using the CI-pinned Terraform1.9.8: four passed, zero failed. Cases cover two-node defaults, caller minAvailable, custom release/storage labels and strict overrides.
- Pinned Helm chart0.31.0 rendered all four planned-value cases. Affinity selectors match real pod labels; default PDB permits one eviction; caller minAvailable renders without conflicting maxUnavailable; explicit disable/null overrides survive. No capacity selector/toleration is added.
- Terraform1.9.8 validate and targeted fmt/diff checks pass.

## Actual runtime
Used the official checksum-verified native v1.132.0-cluster binaries on local loopback, temporary directories only. Six checks passed:
1. Healthy replicated samples deduplicate.
2. Node1 alone serves instant/range history and new writes.
3. Node0 alone serves instant/range history and new writes.
4. Alternating-outage missing-history limit is explicitly exposed, despite HTTP200.
5. Both healthy histories merge consistently across repeated queries without duplicate counting.
6. Zero healthy storage returns HTTP503.

Repeating with the old skipSlowReplicas=true setting fails the repeated healthy-history merge assertion. This substantiates the correctness reason for querying all available histories.

A test-fixture range initially queried freshly seeded points inside the server's documented default30s latency offset and got HTTP200 with an empty result. Corrected the fixture to seed older baseline points and query outside that offset; production latency defaults remain unchanged.

Pinned chart rendering also caught that its affinity map is not templated. The final defaults derive concrete chart release/storage labels in Terraform and verify actual rendered labels, including custom names.

## CI and limits
New focused native and actual-binary runtime steps are blocking in the existing test workflow. The pre-existing optional legacy suite remains optional. Hosted CI results are recorded on the PR separately; no green CI is assumed from workflow text. Only the targeted local suite was run, not every unrelated provider/infrastructure fixture.

This is single-node query availability, not missing-copy repair. Existing explicit consumer RF1 overrides stay authoritative. Production adoption requires a published module version, downstream version adoption, qualified historical copies and removal of conflicting overrides. No release, apply, live failover exercise or 24h/seven-day observation was performed.

## Publication
Draft module PR: https://github.com/dasmeta/terraform-onpremise-grafana/pull/116. No customer/incident identifiers are included in this public branch. Repository hooks passed before commit. The installed documentation formatter also produced unrelated pre-existing table formatting changes; these were inspected and excluded from the isolated branch. Hosted CI is checked separately; no release or deployment is claimed.
