# Research

Decision: retain RF2 and query every available replica; enable denyPartialResponse. Independent source inspection verifies that one ordinary failed storage connection is tolerated by RF2, while zero storage fails. Remote query/configuration errors are not all masked. skipSlowReplicas=false avoids choosing a fastest replica with incomplete healthy history.

Use preferred hostname anti-affinity and an overrideable storage PDB. No hard node placement or On-Demand requirement. Hard anti-affinity is not selected because it can block existing small-cluster scheduling.

Two-node limitation: vminsert accepts an incompletely replicated batch after one successful copy and records vm_rpc_rows_incompletely_replicated_total. It does not keep that batch for later missing-copy repair. A returns after downtime, B fails: data written only to B can be absent from successful A queries. Three nodes are needed to maintain two new copies during a single-node outage; two nodes are retained per requirement, with that limit explicit.

Pinned sources:
- https://github.com/VictoriaMetrics/VictoriaMetrics/blob/v1.132.0-cluster/app/vmselect/netstorage/netstorage.go
- https://github.com/VictoriaMetrics/VictoriaMetrics/blob/v1.132.0-cluster/app/vminsert/netstorage/netstorage.go
- https://github.com/VictoriaMetrics/VictoriaMetrics/blob/v1.132.0/docs/victoriametrics/Cluster-VictoriaMetrics.md#replication-and-data-safety
- https://github.com/VictoriaMetrics/helm-charts/blob/victoria-metrics-cluster-0.31.0/charts/victoria-metrics-cluster/templates/vmstorage-server.yaml

Sources and actual native v1.132.0 runtime tests, not current healthy production, substantiate the PR. No customer details belong in this public package.
