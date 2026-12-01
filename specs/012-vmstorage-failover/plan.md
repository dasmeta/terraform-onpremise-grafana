# Plan: Replicated storage query failover

Branch: `012-vmstorage-failover`; spec: [spec.md](spec.md); date: 2026-12-01.

## Summary and current state
The shared child module already writes/queries with RF2 but explicitly skips slow replicas. Change the default to query all available replicas, deny responses classified partial, enable a one-at-a-time storage PDB, and prefer distinct storage hosts. Keep replica counts, dedup interval, service/PVC contract and all caller overrides. No capacity-type selector or platform-specific toleration.

## Technical context
Terraform consumer floor remains ~>1.3; native mocked tests require >=1.7. Helm provider ~>2.17; pinned cluster chart0.31.0 / binaryv1.132.0-cluster. Native runtime test launches only loopback processes in a new temporary data directory using caller-provided checksum-verified binaries, never production resources. No Docker/cluster is needed.

## Constitution and module gates
Repo constitution is still a placeholder. Use existing DasMeta wrapper layout, standards and Spec Kit specify/plan/tasks/implement path. No new provider module or resource, no new interface, no provider-bound modern capability. Existing grouped variables are unchanged. Shared governance remains in the constitution repository; no duplication. The wrapper remains opinionated around the same official chart.

Files: child main.tf + README.md, root README.md, direct native test tests/victoria-metrics-failover.tftest.hcl, opt-in runtime script tests/victoria-metrics-failover.py, generic example under examples/victoria-metrics-failover/, and this package. No customer names, identifiers, ticket URLs or infrastructure addresses in the public branch.

Behavior tradeoffs: wait for every available healthy storage response instead of skipping the slowest; latency/load may increase. Use preferred anti-affinity, not hard affinity, to avoid making existing small clusters unschedulable. The PDB allows one eviction and is overrideable; it does not protect forced Spot loss or control StatefulSet rolling updates. No replica count/capacity class default change.

## Research and recovery boundary
Pinned-source independent research verifies RF2 tolerates one ordinary connection failure even with denyPartialResponse=true; zero storage errors. skipSlowReplicas=false collects all successful histories rather than accepting only the fastest. RF2 asserts copy completeness; it does not verify it. During a one-node outage there is only one copy of new data and no automatic missing-copy repair. Alternating outages can therefore expose missing history with an HTTP200 response. Test/document this negative case instead of presenting these flags as a complete repair solution.

## Validation
First add meaningful configuration assertions and capture the expected failure on old defaults. Add an opt-in runtime regression for replicated baseline, each survivor/new writes, both down, disjoint healthy histories and alternating-outage gaps. Run tests before source change and after source change. Render chart defaults and override examples and verify query args, PDB, preferred anti-affinity and PVC preservation. Existing test fixture remains unchanged unless needed; no unrelated refactor.

## Adoption and rollback
Explicit vmselect RF1 or skipSlowReplicas=true consumer overrides remain authoritative and must be removed after the released module is adopted. Existing historical-copy completeness must be assessed before declaring all historical queries safe. No future release tag is invented. Rollback restores previous chart defaults/override values via reviewed configuration; do not delete PVCs. No live apply, interruption or cleanup is authorized. Production recovery testing and 24h/seven-day observation remain outstanding.
