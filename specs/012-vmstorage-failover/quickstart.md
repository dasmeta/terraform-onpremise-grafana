# Verification and adoption

Initialize the root with terraform init -backend=false, then terraform test -filter=tests/victoria-metrics-failover.tftest.hcl (Terraform>=1.7). The opt-in runtime test takes --bin-dir pointing to checksum-verified v1.132.0-cluster vmstorage-prod/vminsert-prod/vmselect-prod binaries for the current OS/architecture. Run python3 tests/victoria-metrics-failover.py --bin-dir /path/to/binaries. All processes bind loopback, own temporary data directories and are stopped in finally cleanup.

Test each node loss, survivor ingestion, zero healthy nodes, merged healthy history and incomplete-history negative case. Config-only tests do not prove runtime failover. Render pinned chart0.31.0 with the defaults and confirm PDB, preferred host separation and PVC identities.

Adopt the actual released module version in the downstream wrapper and consumer; remove conflicting explicit RF1/skip-slow overrides only after verifying historical copy assumptions. Preserve Error/NoData visibility. Production rollout/failure tests require separate approval; verify latency, write/query errors, incomplete-replication counter and correctness during restart/recovery. Observe 24h and seven days including representative Spot replacement. This PR cannot guarantee copy completeness after alternating outages with only two storage nodes.
