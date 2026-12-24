# terraform-onpremise-grafana
https://registry.terraform.io/modules/dasmeta/grafana/onpremise/latest

This module is created to manage any cloud and OnPremise Grafana stack with Terraform.
At this moment we support managing
- Grafana stack
  - grafana
  - prometheus
  - VictoriaMetrics cluster and selectable Operator-managed VMAgent collector
  - loki(with promtail collector)
  - tempo
- Grafana Dashboard with `dashboard` submodule
- Grafana Alerts with `alerts` submodule
- Grafana Contact Points with `contact-points` submodule
- Grafana Notification Policies with `notifications` submodule

More parts are coming soon.

Starting from version v1.24 All AWS related configuration was removed, making the stack independent from AWS(or any cloud provider). An AWS compatible version will be deployed in a new repository.

## Known issues
Grafana provider sometimes has issues with endpoints behind WAFs: https://github.com/grafana/terraform-provider-grafana/issues/1851

## Grafana 13 default chart

The default chart is Grafana community Helm chart `15.5.3`, which deploys
Grafana `13.4.1` and fixes
[CVE-2026-142621](https://grafana.com/security/security-advisories/cve-2026-142621/).
The module uses the chart's image default without injecting an image override.
Adopting this module version upgrades Grafana for consumers
that do not set `grafana.chart_repository` and `grafana.chart_version`.
To keep the previous chart during a staged migration, set both values:

```hcl
grafana = {
  chart_repository = "https://grafana.github.io/helm-charts"
  chart_version    = "9.2.9"
}
```

The module also sets `grafana.ini` → `[auth.anonymous] hide_version = true` by
default. This hides Grafana's displayed version text in the footer and Help
tooltip for unauthenticated users. It does not guarantee that the running
version is absent from public login-page content or bundled assets. Set
`grafana.extra_configs["grafana.ini"]["auth.anonymous"].hide_version` to
`false` only when that UI version display is needed.

Back up the Grafana database before a major-version upgrade and verify the
rendered chart, sign-in, data sources, dashboards, and alerting in a test
environment before applying it to production.

Explicit `grafana.extra_configs.image` values retain their Helm override
precedence. Review any custom tag or digest separately: an override can still
select an affected image. Direct consumers of `modules/grafana` also default
to chart `15.5.3`; their explicit `extra_configs` values remain supported.

Chart 15 changes how sidecars reload Grafana: custom integrations must use
`GRAFANA_API_USERNAME`/`GRAFANA_API_PASSWORD` through the reload script instead
of relying on `REQ_USERNAME`/`REQ_PASSWORD` or `REQ_URL`. It also removes the
`helm.sh/chart` label from Pod templates. Review custom sidecar settings and
monitoring queries that depend on that Pod label before rollout. See the
[chart upgrade notes](https://github.com/grafana-community/helm-charts/blob/grafana-15.5.3/charts/grafana/README.md#to-1500).

After the patched module is released, consumers must update their module pin
and apply a reviewed plan. AWS wrapper consumers also need a wrapper release
that references the patched on-premise module and updates its own chart default
to `15.5.3`; an older wrapper default overrides this module's default. Verify
the running image digest on every replica, sign-in, data source queries,
dashboards and alert evaluation.
Keep the previous release values and a database recovery point; rolling back to
an affected image requires SQL Expressions to remain disabled.

Local verification uses Terraform 1.7+ for mocked plan-only tests:

```sh
terraform init -backend=false
terraform validate
terraform test -filter=tests/grafana-security-image.tftest.hcl
```

## Tempo service maps with VictoriaMetrics

When both Tempo and VictoriaMetrics are enabled, the module updates the single
built-in Tempo datasource in place. Grafana uses the datasource selected by
`metrics_collector` for traces-to-metrics and service-map queries, enables the
Tempo node graph, and enables Tempo's `service-graphs` and `span-metrics`
metrics-generator processors. It does not create a second Tempo datasource.

During a Prometheus-to-VictoriaMetrics migration, both backends can be deployed
while `metrics_collector = "prometheus"`; in that state Tempo continues to
write to and query Prometheus. After selecting `victoria_metrics`, Tempo uses
the stable `victoriametrics` datasource UID.

To distinguish same-named services from multiple environments, opt in to a
bounded list of trace-attribute labels:

```hcl
tempo = {
  enabled                  = true
  service_graph_dimensions = ["deployment.environment.name"]
}

victoria_metrics = {
  enabled = true
}
```

Leave `service_graph_dimensions` empty unless the distinction is needed. Each
additional dimension creates more metric series and remote-write traffic.

## Preserve an existing application-dashboard query contract

New dashboards use the current working-set-memory metrics, which are the relevant signal for OOM risk, and rollout-aware pod selectors. To preserve the v1.28.2 query expressions of an existing dashboard during an upgrade, opt in per dashboard:

```yaml
application_dashboard:
  - name: Main Dashboard
    defaults:
      query_compatibility:
        legacy_dashboard_queries: true
```

The setting defaults to `false`. It is an upgrade-only compatibility measure; do not enable it for new dashboards. It affects only the dashboard query targets for container memory, ingress memory, pod memory, container network, network traffic, network errors, replicas, pod CPU, and pod restarts. It does not change Grafana alert rules or other dashboard widgets. This compatibility mode will be removed in a future major release after consumers have migrated to the modern query contract.


## example for dashboard
```hcl
module "grafana_monitoring" {
  source  = "dasmeta/grafana/onpremise"
  version = "1.27.0"

  name = "Test-dashboard"

  application_dashboard = {
    rows : [
      { type : "block/sla" },
      { type : "block/ingress" },
      { type : "block/service", name : "service-name-1", host : "example.com" },
      { type : "block/service", name : "service-name-2" },
      { type : "block/service", name : "service-name-3" }
    ]
    data_source = {
      uid : "00000"
    }
    variables = [
      {
        "name" : "namespace",
        "options" : [
          {
            "selected" : true,
            "value" : "prod"
          },
          {
            "value" : "stage"
          },
          {
            "value" : "dev"
          }
        ],
      }
    ]
  }
}
```

## Example for optional Kafka monitoring

Disabled until the rows are added. Use CloudWatch for MSK brokers/lag and VictoriaMetrics for `kafka-connect-status-exporter`.

```hcl
application_dashboard = [{
  name = "Platform Overview"
  rows = [
    {
      type            = "block/msk"
      block_name      = "MSK brokers"
      cluster_names   = ["example-msk-cluster"]
      broker_ids      = ["1", "2", "3"]
      consumer_groups = ["example-payments"]
      topics          = ["example-events"]
      lag_threshold   = 10000
      region          = "eu-central-1"
      datasource_uid  = "cloudwatch"
      alerts = {
        enabled = true
        offline_partitions = {
          threshold      = 0
          pending_period = "5m"
        }
        consumer_lag = {
          threshold      = 10000
          pending_period = "15m"
        }
      }
    },
    {
      type               = "block/kafka_observability"
      namespace          = "example"
      datasource_uid     = "victoriametrics"
      extra_filters      = "job=~\"example-connect-status-exporter\""
      stopped_connectors = ["example-stopped-sink"]
      pending_period     = "5m"
      alerts = {
        enabled = true
      }
    }
  ]
}]
```

See `modules/dashboard/tests/kafka-observability/` and `docs/DMVP-10603-kafka-observability.md`.

## Example for Alerts
```terraform
module "grafana_alerts" {
  source  = "dasmeta/grafana/onpremise//modules/alerts"
  version = "1.27.0"

  alerts = {
    rules = [
      {
        name        = "App_1 has 0 available replicas"
        folder_name = "Replica Count"
        datasource  = "prometheus"
        metric_name = "kube_deployment_status_replicas_available"
        filters = {
          deployment = "app-1-microservice"
        }
        function  = "last"
        equation = "lt"
        threshold = 1
      },
      {
        name        = "Nginx Expressions"
        folder_name = "Nginx Expressions Group"
        datasource  = "prometheus"
        expr        = "sum(rate(nginx_ingress_controller_requests{status=~'5..'}[1m])) by (ingress,cluster) / sum(rate(nginx_ingress_controller_requests[1m]))by (ingress) * 100 > 5"
        function    = "mean"
        equation    = "gt"
        threshold   = 2
      },
    ]
    contact_points = {
      opsgenie = [
        {
          name       = "opsgenie"
          api_key    = "xxxxxxxxxxxxxxxx"
          auto_close = true
        }
      ]
      slack = [
        {
          name        = "slack"
          webhook_url = "https://hooks.slack.com/services/xxxxxxxxxxxxxxxx"
        }
      ]
    }
    notifications = {
      contact_point : "slack"
      "policies" : [
        {
          contact_point : "opsgenie"
          matchers : [{ label : "priority", match : "=", value : "P1" }]
        },
        {
          "contact_point" : "slack"
        }
      ]
    }
  }
}
```

## Usage
Check `./tests`, `modules/alert-rules/tests`, `modules/alert-contact-points/tests` and `modules/alert-notifications/tests` folders to see more examples.

### Application dashboard row shapes

`application_dashboard` accepts dashboards and rows with block-specific, heterogeneous shapes. For example, a service row, an SLA row, and an AWS SES row can coexist without adding unused placeholder attributes. Each row must still use the attributes required by its selected block type.

## Selectable metrics collectors

Prometheus and VictoriaMetrics are installed independently from the active
scraper:

- `prometheus.enabled` installs kube-prometheus-stack and keeps ownership of
  the Prometheus backend when it is needed.
- `victoria_metrics.enabled` installs the VictoriaMetrics storage/query
  cluster. It does not install cluster-wide controllers by itself.
- `victoria_metrics.operator.enabled` installs the VictoriaMetrics Operator
  chart `0.67.2`, its official CRDs/RBAC, and the dependent release that owns
  VMAgent and native scrape resources. It defaults to `false`.
- `kube_state_metrics.enabled` installs the independent kube-state-metrics
  release and defaults to `true`.
- `node_exporter.enabled` installs the independent node-exporter release and
  defaults to `true`. Neither exporter is owned by kube-prometheus-stack.
- `metrics_collector` selects exactly one active scraper: `prometheus` (the
  default) or `victoria_metrics`.

Except for the dashboard-only case below, the selected backend must be enabled;
the other backend is optional:

| `metrics_collector` | Prometheus | VictoriaMetrics | VM Operator | Result |
|---|---:|---:|---:|---|
| `prometheus` | enabled | optional | optional | Prometheus is the only scraper |
| `victoria_metrics` | optional | enabled | managed or existing | VMAgent is the only scraper |

For a dashboard-only deployment that uses an existing external Grafana and
metrics datasource, no local collector is required when `grafana.enabled`,
`prometheus.enabled`, `victoria_metrics.enabled`, `tempo.enabled`, and
`loki_stack.enabled` are all `false`. The exporters still default to enabled;
set `kube_state_metrics.enabled = false` and `node_exporter.enabled = false`
to avoid installing them in the dashboard-only workspace. Set the dashboard's
`data_source.uid` to the existing Grafana datasource UID.

Both backends can remain installed during migration. The Prometheus converter
is enabled only while Prometheus, VictoriaMetrics, and the VM Operator are all
enabled. With `victoria_metrics.enabled = true` and
`victoria_metrics.operator.enabled = false`, VictoriaMetrics remains available
only as a remote-write/query backend and no VM Operator CRDs or cluster-wide
RBAC are installed unless configured separately. Selecting
`metrics_collector = "victoria_metrics"` requires either the managed Operator
or a compatible existing Operator and its CRDs. In a clean VictoriaMetrics-only
installation the converter is disabled, and no module-owned object uses the
`monitoring.coreos.com` API group.

### Historical Prometheus with an existing VictoriaMetrics Operator

```hcl
metrics_collector = "victoria_metrics"

prometheus = {
  retain_server = true
}

victoria_metrics = {
  enabled = true
  operator = {
    use_existing = true
  }
  agent = {
    kube_state_metrics_max_scrape_size = "80MiB"
  }
}
```

`prometheus.retain_server` keeps historical queries available on the existing
Prometheus server. The server selects zero scrape and rule objects, has zero
remote-write destinations, and drops outgoing alerts. The chart can still
discover the existing Alertmanager, which can receive alerts from VMAlert.

`operator.use_existing` keeps the Operator Helm release and converter settings
under their existing owner. The minimum supported baseline is VictoriaMetrics
Operator v0.74.0 with its matching `operator.victoriametrics.com/v1beta1` CRDs,
as shipped by the pinned Operator chart 0.67.2. The API group and version can
stay the same across different CRD schemas. Before cutover, verify the installed
schema accepts the generated VMAgent and VMServiceScrape fields, including
`max_scrape_size`:

```sh
kubectl explain vmservicescrape.spec.endpoints.max_scrape_size --api-version=operator.victoriametrics.com/v1beta1
kubectl apply --dry-run=server --validate=strict -f rendered-vm-resources.yaml
```

Use the rendered VMAgent and scrape manifests for the dry run. Import or
reconcile the VMAgent resources release before applying if it already exists.
Helm ownership for the individual resources must agree with that release.
Switching from a module-managed Operator to an external one requires a
separate ownership review and state move.

The kube-state-metrics size limit applies to the generated native scrape.
If an existing scrape already has an owner, set
`victoria_metrics.agent.managed_service_scrapes.kube_state_metrics = false`
and configure the limit in the owning release. Verify a single active scrape
for each intended endpoint.

### In-place upgrade warning

> [!WARNING]
> Upgrading an existing kube-prometheus-stack installation changes live Helm
> ownership and Kubernetes object identities. A Terraform plan normally shows
> only the parent `helm_release` updates, not every object Helm will delete or
> recreate. Perform the first migration as one complete root-module plan and
> apply. Targeted (`-target`), split, or otherwise partial applies are not a
> supported migration path.

The migration has three externally visible effects:

- the new `victoria_metrics.operator.enabled` gate defaults to `false`. If an
  earlier configuration already installed the VM Operator, set it explicitly
  to `true` before upgrading to preserve the Operator, its CRDs/RBAC, and the
  dependent custom-resource release. Setting it to `false` removes both Helm
  releases but leaves the VictoriaMetrics cluster and vmstorage PVCs managed by
  `victoria_metrics.enabled`. The module rejects disabling it while
  `metrics_collector = "victoria_metrics"`;
- kube-state-metrics moves from the `prometheus` Helm release to the standalone
  `kube-state-metrics` release. Its default resource fullname stays
  `prometheus-kube-state-metrics`, but its
  `meta.helm.sh/release-name` ownership changes. The root dependency orders the
  Prometheus chart update before the standalone install so the old subchart
  objects are removed first. An interrupted or partial apply can leave a
  same-name object with stale ownership and make Helm report
  `invalid ownership metadata`.
- node-exporter moves from the kube-prometheus-stack resource fullname
  `prometheus-prometheus-node-exporter` to the standalone fullname
  `prometheus-node-exporter`. Expect the old DaemonSet/Service identity to be
  replaced and allow for a short node-metric scrape gap during convergence.
- later changing `metrics_collector` to `victoria_metrics` while keeping
  `prometheus.enabled = true` retains the kube-prometheus-stack Helm release,
  Operator, and configured Alertmanager. With the default
  `prometheus.retain_server = false`, Helm removes the `Prometheus` custom resource,
  and the Operator removes its generated StatefulSet. With the current storage
  contract, existing Prometheus PVCs are expected to remain, but the Prometheus
  query endpoint and its history are unavailable until the server is enabled
  again. Never infer PVC preservation only from the Terraform Helm diff.

Before the first migration apply, record the current objects and exact PVC
names (replace `monitoring` if a custom namespace is used):

```sh
helm list -n monitoring
kubectl get deployment,daemonset,service,servicemonitor -n monitoring
kubectl get prometheus.monitoring.coreos.com,statefulset,persistentvolumeclaim -n monitoring
```

After each apply, repeat those commands and confirm that expected Prometheus
PVC names still exist. Do not delete Prometheus or VictoriaMetrics PVCs during
the migration or its rollback.

If the standalone kube-state-metrics install fails with an ownership error,
stop targeted retries and first finish or rerun the complete root-module apply
so the `prometheus` release can remove its bundled subchart. If the full apply
still fails, inspect the exact colliding object's
`meta.helm.sh/release-name` and `meta.helm.sh/release-namespace` annotations.
Only after confirming that the object is stale, still owned by the old release,
and no longer rendered by that release should an operator delete that exact
object and rerun the full apply. Do not bulk-delete kube-state-metrics objects,
PVCs, or CRDs as recovery.

For a standalone VictoriaMetrics stack:

```hcl
metrics_collector = "victoria_metrics"

prometheus = {
  enabled = false
}

victoria_metrics = {
  enabled = true
  operator = {
    enabled = true
  }
  agent = {
    kubelet_scrape_enabled  = true
    cadvisor_scrape_enabled = true
    resource_scrape_enabled = false
  }
}
```

This keeps the independent kube-state-metrics and node-exporter releases,
creates native `VMServiceScrape` resources for them, and creates authenticated
`VMNodeScrape` resources for kubelet and cAdvisor. The optional
`/metrics/resource` endpoint is disabled by default. Known node metric patterns
are filtered per endpoint; custom caller patterns remain enabled on every
selected node endpoint, while KSM/scheduler metrics stay on their separate
collection paths. It also replaces the component discovery previously owned
by kube-prometheus-stack. CoreDNS,
kube-proxy, and etcd are enabled safe defaults; controller-manager and
scheduler are supported after their TLS settings are supplied. API-server
scraping is opt-in because this module's Prometheus configuration disables it
by default.
Service-account credentials are sent only to authenticated HTTPS endpoints;
plain HTTP component targets receive no Authorization token.
For self-managed control planes whose serving certificates use a different CA
or SAN, set `controller_manager_tls` / `scheduler_tls` under
`kubernetes_component_scrapes` and mount that CA into VMAgent through
`agent.extra_configs`. `insecure_skip_verify = true` is available only as an
explicit compatibility opt-in. A rendered scrape is not proof that the target
certificate matches these defaults; confirm target health after apply.

To install both backends while Prometheus remains active and VictoriaMetrics
receives a validation copy:

```hcl
prometheus = {
  enabled = true
}

victoria_metrics = {
  enabled = true
  operator = {
    enabled       = true
    chart_version = "0.67.2"
  }
  agent = {
    name          = "victoria-metrics-agent"
    replica_count = 1
  }
}

metrics_collector = "prometheus"
```

In this Prometheus-first state, Prometheus is the one active scraper and
remote-writes a validation copy to VictoriaMetrics. The independent
kube-state-metrics release creates its Prometheus `ServiceMonitor`. The
Operator is installed, but no `VMAgent` object is created yet, so targets are
not scraped twice. The monitor drops kube-state-metrics Go runtime metrics
matching `^go_.*`. Grafana provisions both datasources and defaults to
Prometheus; select VictoriaMetrics to verify the copied data.

After validation, switch the active scraper with:

```hcl
metrics_collector = "victoria_metrics"
```

Terraform disables the Prometheus server if that release remains installed:
the `Prometheus` custom resource and its Operator-generated StatefulSet are
removed while retained PVCs must be verified as described above. Terraform also
creates exactly one Operator-managed `VMAgent` object. Its name
and replicas come from `victoria_metrics.agent.name` and
`victoria_metrics.agent.replica_count`; it writes to the existing vminsert
service. The kube-state-metrics Prometheus `ServiceMonitor` is disabled and
the module creates exactly one native `VMServiceScrape` with port `http`,
`honorLabels: true`, a scoped `max_scrape_size: 32MiB` endpoint limit, and the
equivalent `^go_.*` metric drop. Its name is
`<kube-state-metrics Service fullname>-victoria-metrics`, avoiding a Helm
ownership collision with the same-name object converted from the old
`ServiceMonitor` during handoff.

If `victoria_metrics.agent.extra_scrape_configs` contains a job named exactly
`kube-state-metrics`, that caller job is preserved and suppresses the native
object. The caller then owns its scrape-size limit. Other inline jobs are
preserved unchanged.

When an inline job replaces any module-owned kube-state-metrics,
node-exporter, Tempo, or Loki target, set its matching
`victoria_metrics.agent.managed_service_scrapes` field to `false`. This
suppresses only the generated VictoriaMetrics `VMServiceScrape`; it does not
uninstall the workload, change Prometheus-mode discovery, or remove the caller
job. All four fields default to `true`. The exact `kube-state-metrics` job-name
behavior above remains supported for existing migration configurations.

During dual-backend migration, the application may temporarily retain
`PodMonitor`/`ServiceMonitor` resources and their Secret selectors; the
Operator converter reads them at runtime. Before setting
`prometheus.enabled = false`, every application-owned `PodMonitor`,
`ServiceMonitor`, `PrometheusRule`, authenticated endpoint, and additional
scrape job must have a validated native VictoriaMetrics equivalent. Terraform
does not translate application monitors or copy Secret values. Inline jobs
must not contain tokens, passwords, or other credentials.

The native Kubernetes component pairs are rendered only when VictoriaMetrics
is standalone (`prometheus.enabled = false`). If both backends are installed,
the module renders no native component pair and the VictoriaMetrics Operator
converter consumes kube-prometheus-stack's component `ServiceMonitor`
resources instead. This avoids scraping the same endpoint twice.

On managed EKS, CoreDNS and kube-proxy normally have discoverable targets.
Controller-manager, scheduler, and etcd run in the AWS-managed control plane,
so their generated Services can legitimately have no endpoints. On a
self-managed control plane, matching pods in the configured component
namespace are discovered automatically. The status output reports which
objects Terraform renders; it is not a VMAgent target-health signal.

The Operator chart's pinned `0.67.2` chart-owned ClusterRole grants
cluster-wide wildcard verbs on `secrets` and `secrets/finalizers`, because
runtime conversion needs Secret reads. Restrict and audit the Operator service
account and access to both source and generated configuration Secrets. A
narrower custom RBAC design is a separate hardening change.

Selector-owned Operator/VMAgent fields are applied after caller values. The
module protects the conversion ownership flags, empty `watchNamespaces`,
empty `controller.disableReconcileFor`, VMAgent identity/activation,
`selectAllByDefault`, remote-write destination, inline scrape config, and
monitor selector fields. It filters `WATCH_NAMESPACE` and
`VM_ENABLEDPROMETHEUSCONVERTER*` env entries, forces `envFrom = []`, and does
not accept raw Pod/Service scrape-selector overrides. Partial resources and
`extraArgs` overrides retain unspecified defaults.

The Operator chart uses protected `crds.enabled = true` and
`crds.plain = true`. It installs and upgrades official CRDs with cleanup
disabled. A separate module-local resources release depends on the Operator
release and creates `VMAgent`, `VMServiceScrape`, and `VMNodeScrape` instances;
this ordering avoids clean-cluster REST-mapping failures.

The VictoriaMetrics cluster release, vmstorage PVC identities, retention, and
historical data are left unchanged. Helm releases converge non-atomically, so
a bounded overlap or collection gap is possible; the switch does not backfill
samples.

Use the following three-apply rollout. Each step is a complete, non-targeted
root-module apply:

1. Apply with both backends enabled and `metrics_collector = "prometheus"`.
   This performs the exporter ownership/identity migration. Verify the
   standalone exporters, recorded PVCs, Prometheus remote-write queue health,
   and converted authenticated targets before switching.
2. Set `metrics_collector = "victoria_metrics"` and opt into
   `prometheus.retain_server` if historical queries must remain online. Apply
   during the agreed handoff window and verify the Prometheus PVC names,
   VMAgent targets, and application metrics.
3. After every application-owned monitor/rule/authenticated scrape has a
   verified native replacement, set `prometheus.enabled = false` and apply.

The Prometheus gate is:

```promql
max(prometheus_remote_storage_samples_pending) == 0
```

During the observation window, failed and retried remote-write counters must
be non-increasing (for example,
`increase(prometheus_remote_storage_samples_failed_total[5m]) == 0` and
`increase(prometheus_remote_storage_samples_retried_total[5m]) == 0`).

Before rollback, require:

```promql
max(vmagent_remotewrite_pending_data_bytes) == 0
```

The VMAgent remote-write connection-read, connection-write, dial, retry, and
dropped-packet counters must be non-increasing during the observation window:
`vmagent_remotewrite_conn_read_errors_total`,
`vmagent_remotewrite_conn_write_errors_total`,
`vmagent_remotewrite_dial_errors_total`,
`vmagent_remotewrite_retries_total`, and
`vmagent_remotewrite_packets_dropped_total`. The default VMAgent queue is
ephemeral, so deleting an agent with pending data can lose those queued
samples.

During step 2, while `prometheus.enabled = true`, rollback is a selector-only
change back to `metrics_collector = "prometheus"`. This recreates the
`Prometheus` custom resource and StatefulSet; verify that the recorded PVCs are
reattached before relying on old Prometheus history. After step 3 has removed
the Prometheus Helm release, rollback must set both
`prometheus.enabled = true` and `metrics_collector = "prometheus"` in the same
full apply.

See `tests/metrics-collector-selection/` and the
[VictoriaMetrics migration guide](docs/victoria-metrics-migration.md).

The independent kube-state-metrics and node-exporter releases remain installed
while their respective `enabled` flags are true. Their lifecycles are separate
from both backends. Prometheus mode creates one `ServiceMonitor` per exporter;
VictoriaMetrics mode creates one native `VMServiceScrape` per exporter.

For agent-specific settings, use `victoria_metrics.agent`:

```hcl
victoria_metrics = {
  enabled = true
  operator = {
    enabled = true
  }
  agent = {
    name                    = "victoria-metrics-agent"
    replica_count           = 1
    kubelet_scrape_enabled  = true
    cadvisor_scrape_enabled = true
    resource_scrape_enabled = false
    kubernetes_component_scrapes = {
      namespace            = "kube-system"
      api_server_namespace = "default"
      api_server            = false
      core_dns              = true
      kube_proxy            = true
      controller_manager    = true
      scheduler             = true
      etcd                  = true
    }
    managed_service_scrapes = {
      # This target is collected by the custom inline job below.
      node_exporter = false
    }
    extra_scrape_configs = [
      {
        job_name       = "custom-node-exporter"
        static_configs = [{ targets = ["prometheus-node-exporter.monitoring.svc.cluster.local:9100"] }]
      }
    ]
  }
}
```

`agent.extra_scrape_configs` is for exceptional targets without a monitor CR.
The generated VMAgent uses `selectAllByDefault = true`. In dual mode, source
Prometheus monitors are converted by the Operator; in standalone mode, native
VictoriaMetrics monitor resources are selected directly. Do not put
credentials in inline configuration. If an inline job replaces a module-owned
service target, disable the matching generated scrape under
`agent.managed_service_scrapes` to prevent duplicate collection.

The generated VictoriaMetrics defaults are `500m` CPU/`512Mi` memory requests and `2` CPU/`1Gi` limits for vminsert; `500m` CPU/`1Gi` memory requests and `1` CPU/`2Gi` limits for vmstorage; plus `1` CPU/`512Mi` requests, `2` CPU/`1Gi` limits, and 16 remote-write queues for VMAgent. `victoria_metrics.extra_configs` can override non-endpoint cluster values. A final protected layer keeps the derived vminsert/vmselect service names, enablement, ports, target ports, and HTTP listen addresses consistent with the generated VMAgent and Grafana URLs. Partial `victoria_metrics.agent.extra_configs.resources` and `.extraArgs` maps can override VMAgent defaults. The module does not enable VMAgent persistent storage; if `/tmpData` is an `emptyDir`, applying a rollout discards any pending remote-write backlog.

## Multi-environment routing examples (matcher-only)

### Same cluster, multiple namespaces

Use namespace variables for consolidated dashboards, then route alerts by `env` labels via existing notification policy matchers:

```hcl
alerts = {
  notifications = {
    contact_point = "ops-fallback"
    policies = [
      { contact_point = "slack-dev", matchers = [{ label = "env", match = "=", value = "dev" }] },
      { contact_point = "slack-stage", matchers = [{ label = "env", match = "=", value = "stage" }] },
      { contact_point = "slack-prod", matchers = [{ label = "env", match = "=", value = "prod" }] }
    ]
  }
}
```

#### Namespace-to-env mapping for dashboard-generated service alerts

Dashboard `block/service` alerts support `map_namespace_to_env_label` and it is enabled by default.

- `map_namespace_to_env_label = true` (default): generated labels include `env = <namespace>`
- `map_namespace_to_env_label = false`: generated labels include `namespace = <namespace>` instead

This is useful when notification policies match on `env` and you want namespace-specific dashboard alerts to route to the correct environment channel without duplicating labels manually.

```hcl
application_dashboard = [{
  name = "app"
  rows = [
    {
      type      = "block/service"
      name      = "api"
      namespace = "dev"
      alerts = {
        # default behavior; can be omitted
        map_namespace_to_env_label = true # when true the service alerts get env=<namespace-name> label, when we set false the labels will be namespace=<namespace-name>
      }
    }
  ]
}]
```

## Loki deployment modes

Loki supports three Helm chart deployment modes via `loki_stack.loki.deploymentMode`:

| Mode | Grafana datasource (query) | Promtail push URL | Storage requirement |
|------|---------------------------|-------------------|---------------------|
| `SingleBinary` (default) | `http://{release}.{namespace}.svc.cluster.local:3100` | same host + `/loki/api/v1/push` | filesystem or object storage |
| `SimpleScalable` | `http://{release}-read.{namespace}.svc.cluster.local:3100` | `http://{release}-write.{namespace}.svc.cluster.local:3100/loki/api/v1/push` | object storage required (s3, azure, gcs, …) |
| `Distributed` | `http://{release}-gateway.{namespace}.svc.cluster.local:80` | gateway + `/loki/api/v1/push` | object storage recommended |

The module sets Grafana datasource and Promtail client URLs automatically from `modules/loki-stack` outputs (`query_url`, `push_url`). Override Promtail destinations with `loki_stack.promtail.clients`.

### SimpleScalable defaults

When `deploymentMode = "SimpleScalable"` and component replica counts are not set:

- `read.replicas` = 2
- `write.replicas` = 2
- `backend.replicas` = 1

User-provided `read`, `write`, or `backend` values override these defaults.

For S3 (or other object) storage in SimpleScalable mode, `schemaConfig.object_store` and `compactor_options.delete_request_store` are aligned to the configured storage type automatically.

### SingleBinary → SimpleScalable migration

1. Configure object storage in `loki_stack.loki.storage` (filesystem-only storage is rejected for SimpleScalable).
2. Set `loki_stack.loki.deploymentMode = "SimpleScalable"`.
3. Optionally tune `read`, `write`, and `backend` replica counts.
4. Apply — Grafana datasource and Promtail URLs update automatically; no manual datasource URL edits needed.
5. See `tests/loki-simple-scalable/` for a working example.

### Local testing on EKS (AWS wrapper)

When consuming this module through `dasmeta/grafanav12/aws` (for example a downstream setup's `grafana.yaml`), test unpublished changes on a dev cluster with two temporary local `source` overrides:

1. In `terraform-aws-grafanav12/main.tf`, point the inner module to this repo and **remove or comment `version`**:

   ```hcl
   module "this" {
     source = "/absolute/path/to/terraform-onpremise-grafana"
     # version = "1.27.x"
   }
   ```

2. In the generated consumer `main.tf` (for example `_terraform/1-environments/dev/grafana/main.tf`), point to the local AWS wrapper and **remove or comment `version`**:

   ```hcl
   module "this" {
     source = "/absolute/path/to/terraform-aws-grafanav12"
     # version = "1.1.x"
   }
   ```

3. Re-init and plan against the existing Terraform Cloud workspace state:

   ```sh
   rm -rf .terraform/modules
   terraform init -upgrade
   terraform plan
   ```

`read`, `write`, and `backend` values from consumer YAML pass through the AWS wrapper into `modules/loki-stack`. The module applies SimpleScalable URL fixes (`loki-read` / `loki-write`) and replica defaults; explicit replica counts in YAML override defaults.

## release important notes and upgrade guides
- <1.26.2 to >=1.26.2
  - tempo port changed from 3100 to 3200 following changes on the source module: https://github.com/grafana/helm-charts/commit/f2f79b529a53bc8091aff22b8333d7440216730d
- <1.22.0 to >=1.22.0
  - we have sla(nginx)/ingress(nginx)/service block alerts integration so that alerts for this dashboard blocks will be created(the service block need to have namespace set), please check `/tests/dashboard-widget-alerts-enabled` example for full complete possible options
  - all underlying components got upgraded and some have incompatible changes
  - loki-stack have been removed and replaced with separate loki and promtail helm charts, to not have issue before applying the new version remove "loki-stack" chart via command:
  ```terraform
  helm uninstall loki-stack
  ```
  - there is an issue related to dependencies, when we have alerts created and we change grafana/prometheus some params we get `'The "count" value depends on resource attributes that cannot be determined until apply'` error. As workaround just disable alerts and apply things and then red-enable apply again
- <1.27.0 to >=1.27.0
  In this release several changes arrived mostly related to loki, make sure you check the loki configs before upgrade
  - BREAKING: loki config have renamed to loki_stack and several underlying sub-configs in new renamed var.loki_stack got renamed/moved, here is short list of such configs:
    - issues related not getting impact on loki parameters changes have been fixed
    - old  loki.chart_version and loki.release_name config items moved into loki_stack.loki.chart_version and loki_stack.loki.release_name
    - old loki.loki.url, loki.loki.volume_enabled, loki.loki.enable_service_monitor, loki.loki.service_account, loki.loki.retention_period, loki.loki.storage, loki.loki.persistence, and several other loki.loki.* configs have been removed (the options which not been used) or rename/moved into another config item which you can find in new loki_stack.loki.* configs options list, carefully check your old using configs and options/sub-options naming to map to right ones when using module new version
    - old loki.loki.limits_config type got changed from any to exact options list with their defaults(fields are max_query_length, volume_enabled, allow_structured_metadata, discover_log_levels, deletion_mode, retention_period), if additional config needed it can be added into list via code change/PR or by just passing by using extra_configs options
  - loki helm chart version upgraded from 6.30.1 to 6.34.0, newer >6.34.0 versions do not work ok with current default configs  - new fields have been added like deploymentMode with default "SingleBinary" to manage the loki mode and fields for managing loki stack component like chunksCache/resultsCache/test/lokiCanary/ruler/compactor/read/write/backend/ingester/querier/queryFrontend/queryScheduler/distributor/indexGateway/bloomBuilder/bloomPlanner/bloomGateway
  - resources config item in all grafana/prometheus/loki-stack/tempo components got changed to have standard requests/limits fields and cpu/memory sub-fields instead old request/limit fields and cpu/mem sub-fields
  - BREAKING: loki resources requests/limits cpu/memory defaults got increased request=1000m/1000Mi, limit=1500m/2500Mi
  - extra_configs option have been added into all grafana/prometheus/loki-stack/tempo components which allows to pass this components helm charts any option
  - Prometheus/Alertmanager, VictoriaMetrics, Tempo, and Loki callers can place `nodeSelector` and `tolerations` in their established component `extra_configs` paths. These scheduling fields are retained in the final Helm values; module-owned collector activation, endpoint, remote-write, and monitoring fields remain authoritative.
  - namespace/create_namespace options have been added  into all grafana/prometheus/loki-stack/tempo components, allowing to have way to manage/customize each helm release placement
  - BREAKING: changes in dashboard widget/blocks(make sure to check if dashboard created via code are working ok):
    - some of them got colocated like replicas count per pod status and restarts count
    - some of them got replaced with more relevant ones like loki datasource error/waring logs showing ones now disable by default and there is replacement total/error/warning logs count widgets, `log_widgets` object filed options can be used to manage log related widgets, check submodule for available options
    - disk widgets can be controlled via `disk_widgets` object filed options, check submodule for available options
    - several widgets like cpu/memory/network/disk beside total/min/max time-series charts got also per-pod chart lines in view
    - `block/sla` widgets got updated, Availability and fast(latency<2.5 seconds) request percent gauge available with colored pattern, old histogram long chart has been replaced with http status codes and latency distribution within 1 day bar gauges
    - BREAKING: the period value default has been changed $__rate_interval, so that the aggregation periods for values now based on selected time interval. But some of charts still have 1, 3, 5 minutes or 1 day aggregation intervals
    - dashboard decimals now shown in charts by default, so instead for example rounded 99% availability we can see 99.9% in SLA
    - better way to calculate dashboard widget placement coordinates, to not have broken dashboards
    - units have been enabled on several widgets like cpu/memory/network
    - issue of correctly handling in UI the passed variables to dashboards, like usual `namespaces` list one got fixed
  - issue of alert creation has been fixed so no need to disable dashboards an re-enable if grafana changes needed
  - required provider version constraints got changed from ">=", ">", "=" to "~>" condition ones

<!-- BEGINNING OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | ~> 1.3 |
| <a name="requirement_grafana"></a> [grafana](#requirement\_grafana) | ~> 4.0 |
| <a name="requirement_helm"></a> [helm](#requirement\_helm) | ~> 2.17 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_grafana"></a> [grafana](#provider\_grafana) | ~> 4.0 |

## Modules

| Name | Source | Version |
|------|--------|---------|
| <a name="module_alerts"></a> [alerts](#module\_alerts) | ./modules/alerts | n/a |
| <a name="module_application_dashboard"></a> [application\_dashboard](#module\_application\_dashboard) | ./modules/dashboard/ | n/a |
| <a name="module_application_dashboard_json"></a> [application\_dashboard\_json](#module\_application\_dashboard\_json) | ./modules/dashboard-json | n/a |
| <a name="module_grafana"></a> [grafana](#module\_grafana) | ./modules/grafana | n/a |
| <a name="module_kube_state_metrics"></a> [kube\_state\_metrics](#module\_kube\_state\_metrics) | ./modules/kube-state-metrics | n/a |
| <a name="module_loki"></a> [loki](#module\_loki) | ./modules/loki-stack | n/a |
| <a name="module_node_exporter"></a> [node\_exporter](#module\_node\_exporter) | ./modules/node-exporter | n/a |
| <a name="module_prometheus"></a> [prometheus](#module\_prometheus) | ./modules/prometheus | n/a |
| <a name="module_tempo"></a> [tempo](#module\_tempo) | ./modules/tempo | n/a |
| <a name="module_victoria_metrics"></a> [victoria\_metrics](#module\_victoria\_metrics) | ./modules/victoria-metrics | n/a |

## Resources

| Name | Type |
|------|------|
| [grafana_folder.shared_folders](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/folder) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_alerts"></a> [alerts](#input\_alerts) | Alerting configurations, NOTE: we have also option to create alert rules attached to dashboard widget blocks | <pre>object({<br/>    alert_interval_seconds  = optional(number, 10)       # The interval, in seconds, at which all rules in the group are evaluated. If a group contains many rules, the rules are evaluated sequentially<br/>    disable_provenance      = optional(bool, true)       # Allow modifying resources from other sources than Terraform or the Grafana API<br/>    create_folder           = optional(bool, false)      # whether to create folder to place app dashboard and alerts there, if folder with provided name exist already no need to create it again<br/>    folder_name             = optional(string, null)     # The folder name for dashboard, if not set it defaults to var.application_dashboard.folder_name<br/>    group                   = optional(string, "custom") # The alerts general group name<br/>    enable_message_template = optional(bool, true)       # Whether to enable the message template for the alerts<br/>    # Predefined annotations structure for all alerts<br/>    # These annotations will be applied to all alerts and can be overridden by rule-specific annotations<br/>    # Values provided here will also be available in notification templates<br/>    annotations = optional(object({<br/>      component    = optional(string, "") # Component or service name (e.g., "kubernetes", "database", "api")<br/>      owner        = optional(string, "") # Team or person responsible for the alert (e.g., "Platform Team", "DevOps")<br/>      issue_phrase = optional(string, "") # Brief description of the issue type (e.g., "Service Issue", "Infrastructure Alert")<br/>      impact       = optional(string, "") # Description of the impact (e.g., "Service degradation", "Complete outage")<br/>      runbook      = optional(string, "") # URL to runbook or documentation for resolving the issue<br/>      provider     = optional(string, "") # Cloud provider or platform (e.g., "AWS EKS", "GCP", "Azure")<br/>      account      = optional(string, "") # Account or environment identifier (e.g., "production", "staging")<br/>      threshold    = optional(string, "") # Threshold value that triggered the alert (e.g., "80%", "100ms")<br/>      metric       = optional(string, "") # Metric name or type being monitored (e.g., "cpu-usage", "response-time")<br/>    }), {})<br/><br/>    # Predefined labels structure for all alerts<br/>    labels = optional(object({<br/>      priority = optional(string, "P2")<br/>      severity = optional(string, "warning")<br/>      env      = optional(string, "")<br/>    }), {})<br/>    disk_capacity = optional(object({<br/>      enabled              = optional(bool, true)        # Whether to create the global PVC disk-capacity alert<br/>      folder_name          = optional(string, null)      # The folder name for this alert, if not set it defaults to var.alerts.folder_name<br/>      group                = optional(string, "storage") # Grafana alert group name for the disk-capacity rule<br/>      datasource           = optional(string, null)      # Datasource UID for the alert; defaults to VictoriaMetrics when enabled, otherwise Prometheus<br/>      datasource_type      = optional(string, "prometheus")<br/>      namespace            = optional(string, ".*") # Namespace regex for matching PVC metrics<br/>      pvc                  = optional(string, ".*") # PersistentVolumeClaim regex<br/>      threshold            = optional(number, 90)   # Disk usage percent threshold<br/>      pending_period       = optional(string, "5m") # How long the threshold must be exceeded before firing<br/>      no_data_state        = optional(string, "NoData")<br/>      exec_err_state       = optional(string, "Error")<br/>      interval_ms          = optional(number, 1000)<br/>      function             = optional(string, "last")<br/>      settings_mode        = optional(string, "replaceNN")<br/>      settings_replaceWith = optional(number, 0)<br/>      labels               = optional(map(any), {})<br/>      annotations          = optional(map(string), {})<br/>    }), {})<br/>    rules = optional(<br/>      list(object({                                 # Describes custom alert rules<br/>        name           = string                     # The name of the alert rule<br/>        folder_name    = optional(string, null)     # The folder name for the alert rule, if not set it defaults to var.alerts.folder_name<br/>        no_data_state  = optional(string, "NoData") # Describes what state to enter when the rule's query returns No Data<br/>        exec_err_state = optional(string, "Error")  # Describes what state to enter when the rule's query is invalid and the rule cannot be executed<br/><br/>        labels               = optional(map(any), {})         # Labels help to define matchers in notification policy to control where to send each alert. Can be any key-value pairs<br/>        annotations          = optional(map(string), {})      # Annotations to set to the alert rule. Annotations will be used to customize the alert message in notifications template. Can be any key-value pairs<br/>        group                = optional(string, "custom")     # Grafana alert group name in which the rule will be created/grouped<br/>        datasource           = string                         # Name of the datasource used for the alert<br/>        datasource_type      = optional(string, "prometheus") # The type of the datasource, possible values are prometheus or loki<br/>        interval_ms          = optional(number, 1000)         # The interval in milliseconds for the alert rule<br/>        expr                 = optional(string, null)         # Full expression for the alert<br/>        metric_name          = optional(string, "")           # Prometheus metric name which queries the data for the alert<br/>        metric_function      = optional(string, "")           # Prometheus function used with metric for queries, like rate, sum etc.<br/>        metric_interval      = optional(string, "")           # The time interval with using functions like rate<br/>        settings_mode        = optional(string, "replaceNN")  # The mode used in B block, possible values are Strict, replaceNN, dropNN<br/>        settings_replaceWith = optional(number, 0)            # The value by which NaN results of the query will be replaced<br/>        filters              = optional(any, {})              # Filters object to identify each service for alerting<br/>        function             = optional(string, "mean")       # One of Reduce functions which will be used in B block for alerting<br/>        equation             = string                         # The equation in the math expression which compares B blocks value with a number and generates an alert if needed. Possible values: gt, lt, gte, lte, e<br/>        threshold            = number                         # The value against which B blocks are compared in the math expression<br/>        pending_period       = optional(string, "0")          # Define for how long to wait to trigger alert if condition satisfies<br/>        condition            = optional(string, null)         # Full custom compare condition on evaluated value $B<br/>    })), [])<br/>    contact_points = optional(object({<br/>      slack = optional(list(object({                                                         # Slack contact points list<br/>        name                    = string                                                     # The name of the contact point<br/>        endpoint_url            = optional(string, "https://slack.com/api/chat.postMessage") # Use this to override the Slack API endpoint URL to send requests to<br/>        icon_emoji              = optional(string, "")                                       # The name of a Slack workspace emoji to use as the bot icon<br/>        icon_url                = optional(string, "")                                       # A URL of an image to use as the bot icon<br/>        recipient               = optional(string, null)                                     # Channel, private group, or IM channel (can be an encoded ID or a name) to send messages to<br/>        text                    = optional(string, "")                                       # Templated content of the message<br/>        title                   = optional(string, "")                                       # Templated title of the message<br/>        token                   = optional(string, "")                                       # A Slack API token,for sending messages directly without the webhook method<br/>        webhook_url             = optional(string, "")                                       # A Slack webhook URL,for sending messages via the webhook method<br/>        username                = optional(string, "")                                       # Username for the bot to use<br/>        disable_resolve_message = optional(bool, false)                                      # Whether to disable sending resolve messages<br/>      })), [])<br/>      opsgenie = optional(list(object({                                                  # OpsGenie contact points list<br/>        name                    = string                                                 # The name of the contact point<br/>        api_key                 = string                                                 # The OpsGenie API key to use<br/>        auto_close              = optional(bool, false)                                  # Whether to auto-close alerts in OpsGenie when they resolve in the Alert manager<br/>        message                 = optional(string, "")                                   # The templated content of the message<br/>        api_url                 = optional(string, "https://api.opsgenie.com/v2/alerts") # Allows customization of the OpsGenie API URL<br/>        disable_resolve_message = optional(bool, false)                                  # Whether to disable sending resolve messages<br/>      })), [])<br/>      teams = optional(list(object({                    # Teams contact points list<br/>        name                    = string                # The name of the contact point<br/>        url                     = string                # The MS Teams Webhook URL to use<br/>        message                 = optional(string, "")  # The templated content of the message<br/>        disable_resolve_message = optional(bool, false) # Whether to disable sending resolve messages<br/>        section_title           = optional(string, "")  # The templated subtitle for each message section.<br/>        title                   = optional(string, "")  # The templated title of the message<br/>      })), [])<br/>      webhook = optional(list(object({                     # Contact points that send notifications to an arbitrary webhook, using the Prometheus webhook format<br/>        name                      = string                 # The name of the contact point<br/>        url                       = string                 # The URL to send webhook requests to<br/>        authorization_credentials = optional(string, null) # Allows a custom authorization scheme - attaches an auth header with this value. Do not use in conjunction with basic auth parameters<br/>        authorization_scheme      = optional(string, null) # Allows a custom authorization scheme - attaches an auth header with this name. Do not use in conjunction with basic auth parameters<br/>        basic_auth_password       = optional(string, null) # The password component of the basic auth credentials to use<br/>        basic_auth_user           = optional(string, null) # The username component of the basic auth credentials to use<br/>        disable_resolve_message   = optional(bool, false)  # Whether to disable sending resolve messages. Defaults to<br/>        settings                  = optional(any, null)    # Additional custom properties to attach to the notifier<br/>      })), [])<br/>    }), null)<br/>    notifications = optional(object({<br/>      contact_point   = optional(string, "Slack")       # The default contact point to route all unmatched notifications to<br/>      group_by        = optional(list(string), ["..."]) # A list of alert labels to group alerts into notifications by<br/>      group_interval  = optional(string, "5m")          # Minimum time interval between two notifications for the same group<br/>      repeat_interval = optional(string, "4h")          # Minimum time interval for re-sending a notification if an alert is still firing<br/><br/>      mute_timing = optional(object({                  # Mute timing config, which will be applied on all policies<br/>        name = optional(string, "Default mute timing") # the name of mute timing<br/>        intervals = optional(list(object({             # the mute timing interval configs<br/>          weekdays      = optional(string, null)<br/>          days_of_month = optional(string, null)<br/>          months        = optional(string, null)<br/>          years         = optional(string, null)<br/>          location      = optional(string, null)<br/>          times = optional(object({<br/>            start = optional(string, "00:00")<br/>            end   = optional(string, "24:59")<br/>          }), null)<br/>        })), [])<br/>      }), null)<br/><br/>      policies = optional(list(object({<br/>        contact_point = optional(string, null) # The contact point to route notifications that match this rule to<br/>        continue      = optional(bool, true)   # Whether to continue matching subsequent rules if an alert matches the current rule. Otherwise, the rule will be 'consumed' by the first policy to match it<br/>        group_by      = optional(list(string), ["..."])<br/><br/>        matchers = optional(list(object({<br/>          label = optional(string, "priority") # The name of the label to match against<br/>          match = optional(string, "=")        # The operator to apply when matching values of the given label. Allowed operators are = for equality, != for negated equality, =~ for regex equality, and !~ for negated regex equality<br/>          value = optional(string, "P1")       # The label value to match against<br/>        })), [])<br/>        policies = optional(list(object({ # sub-policies(there is also possibility to implement also ability for sub.sub.sub-policies, but for not seems existing configs are enough)<br/>          contact_point = optional(string, null)<br/>          continue      = optional(bool, true)<br/>          group_by      = optional(list(string), ["..."])<br/>          mute_timings  = optional(list(string), [])<br/><br/>          matchers = optional(list(object({<br/>            label = optional(string, "priority")<br/>            match = optional(string, "=")<br/>            value = optional(string, "P1")<br/>          })), [])<br/>        })), [])<br/>      })), [])<br/>    }), null)<br/>  })</pre> | `{}` | no |
| <a name="input_application_dashboard"></a> [application\_dashboard](#input\_application\_dashboard) | Dashboard configuration for monitoring applications. `type = any` is deliberate: dashboards and their rows can have block-specific, heterogeneous shapes that Terraform cannot safely coerce to one object type.<br/><br/>Expected dashboard structure (documentation only):<pre>hcl<br/>application_dashboard = [<br/>  {<br/>    name                = string<br/>    defaults            = optional(any, {})<br/>    folder_name         = optional(string, "application-dashboard")<br/>    namespace           = optional(string, "prod")<br/>    rows                = optional(any, [])<br/>    time_range_hours    = optional(number, 6)<br/>    data_source         = optional({ uid = optional(string), type = optional(string, "prometheus") }, {})<br/>    loki_datasource_uid = optional(string, "loki")<br/>    variables = optional(list(object({<br/>      name             = string<br/>      type             = optional(string, "custom")<br/>      hide             = optional(number, 0)<br/>      includeAll       = optional(bool, false)<br/>      multi            = optional(bool, false)<br/>      query            = optional(string, "")<br/>      queryValue       = optional(string, "")<br/>      skipUrlSync      = optional(bool, false)<br/>      allowCustomValue = optional(bool, false)<br/>      options = optional(list(object({<br/>        selected = optional(bool, false)<br/>        value    = string<br/>        text     = optional(string)<br/>      })), [])<br/>    })), [])<br/>    alerts = optional(any, { enabled = true })<br/>  }<br/>]</pre> | `any` | `[]` | no |
| <a name="input_dashboards_json_files"></a> [dashboards\_json\_files](#input\_dashboards\_json\_files) | Json definition of dashboard. For quickly provisioning dashboards from files | `list(string)` | `[]` | no |
| <a name="input_deploy_grafana_stack_dashboard"></a> [deploy\_grafana\_stack\_dashboard](#input\_deploy\_grafana\_stack\_dashboard) | Whether to deploy the grafana stack dashboard | `bool` | `true` | no |
| <a name="input_grafana"></a> [grafana](#input\_grafana) | Values to construct the values file for Grafana Helm chart | <pre>object({<br/>    enabled          = optional(bool, true)<br/>    namespace        = optional(string, null) # the namespace fallbacks to var.namespace if not specified<br/>    create_namespace = optional(bool, true)   # whether create namespace if not exist<br/>    chart_version    = optional(string, "15.5.3")<br/>    chart_repository = optional(string, "https://grafana-community.github.io/helm-charts") # Helm repository containing the selected Grafana chart version<br/>    release_name     = optional(string, "grafana")<br/>    resources = optional(object({<br/>      requests = optional(object({<br/>        cpu    = optional(string, "1")<br/>        memory = optional(string, "2Gi")<br/>      }), {})<br/>      limits = optional(object({<br/>        cpu    = optional(string, "2")<br/>        memory = optional(string, "3Gi")<br/>      }), {})<br/>    }), {})<br/>    database = optional(object({           # configure external(or in helm created) database base storing/persisting grafana data<br/>      enabled       = optional(bool, true) # whether database based persistence is enabled<br/>      create        = optional(bool, true) # whether to create mysql databases or use already existing database<br/>      name          = optional(string, "grafana")<br/>      type          = optional(string, "mysql") # when we set external database we can set any sql compatible one like postgresql or ms sql, but when we create database it supports only mysql and changing this field do not affect<br/>      host          = optional(string, null)    # it will set right host for grafana mysql in case create=true<br/>      user          = optional(string, "grafana")<br/>      password      = optional(string, null) # if not set it will use var.grafana_admin_password<br/>      root_password = optional(string, null) # if not set it will use var.grafana_admin_password<br/>      # Declared here as well as in modules/grafana, because terraform object conversion SILENTLY DROPS an<br/>      # attribute the target type does not list -- so without this line a consumer setting it changes<br/>      # nothing and the module keeps its own default, with no error anywhere.<br/>      # Where the created database primary runs. Empty by default: node labels are cluster-specific, and this<br/>      # module is not EKS-only -- a default naming karpenter labels leaves the pod Pending with no<br/>      # explanation on any cluster that does not use karpenter, including on-premise and plain managed<br/>      # kubernetes.<br/>      #<br/>      # Set it where the cluster has capacity worth pinning to. A single-replica database with ReadWriteOnce<br/>      # storage is the worst workload to leave on reclaimable capacity: a spot reclaim kills it<br/>      # involuntarily -- no PodDisruptionBudget or do-not-disrupt annotation prevents that -- and its volume<br/>      # must then detach from a node that is already gone, which has produced multi-minute outages with<br/>      # VolumeInUse errors. On EKS with karpenter that is:<br/>      #   node_selector = { "karpenter.sh/capacity-type" = "on-demand" }<br/>      # and if that capacity is tainted, add the matching toleration through mysql_extra_configs:<br/>      #   mysql_extra_configs = { primary = { tolerations = [{ key = "dedicated", operator = "Equal",<br/>      #                                                        value = "on-demand", effect = "NoSchedule" }] } }<br/>      node_selector = optional(map(string), {})<br/><br/>      # Blocks karpenter from VOLUNTARILY disrupting the node hosting this pod. Off by default, because on<br/>      # the on-demand placement above it costs more than it buys: that pool consolidates WhenEmpty, so a<br/>      # node running this pod is never consolidated anyway, while the annotation also blocks DRIFT -- which<br/>      # is how nodes receive AMI patches. A node holding a do-not-disrupt pod is never replaced by a drift<br/>      # roll, so it stays on its old AMI until a human intervenes, and the eks assessment reports it as<br/>      # needing attention on every run thereafter.<br/>      #<br/>      # Turn it on if you set node_selector = {} and the database lands on a pool that consolidates while<br/>      # non-empty, where it is the only lever a single-replica workload has.<br/>      do_not_disrupt = optional(bool, false)<br/><br/>      persistence = optional(object({            # allows to configure created(when database.create=true) mysql databases storage/persistence configs<br/>        enabled       = optional(bool, true)     # whether to have created in k8s mysql database with persistence<br/>        size          = optional(string, "20Gi") # the size of primary persistent volume of mysql when creating it<br/>        storage_class = optional(string, "")     # default storage class for the mysql database<br/>      }), {})<br/>      # the size of primary persistent volume of mysql when creating it<br/>      extra_flags = optional(string, "--skip-log-bin") # allows to set extra flags(whitespace separated) on grafana mysql primary instance, we have by default skip-log-bin flag set to disable bin-logs which overload mysql disc and/but we do not use multi replica mysql here<br/>    }), {})<br/>    persistence = optional(object({ # configure pvc base storing/persisting grafana data(it uses sqlite DB in this mode), NOTE: we use mysql database for data storage by default and no need to enable persistence if DB is set, so that we have persistence disable here by default<br/>      enabled       = optional(bool, false)<br/>      type          = optional(string, "pvc")<br/>      size          = optional(string, "20Gi")<br/>      storage_class = optional(string, "")<br/>    }), {})<br/>    ingress = optional(object({<br/>      annotations = optional(map(string), {})<br/>      hosts       = optional(list(string), ["grafana.example.com"])<br/>      path        = optional(string, "/")<br/>      path_type   = optional(string, "Prefix")<br/>      type        = optional(string, "nginx")<br/>      public      = optional(bool, true)<br/>      tls_enabled = optional(bool, true)<br/>    }))<br/>    service_account = optional(object({<br/>      name        = optional(string, "grafana")<br/>      enable      = optional(bool, true)<br/>      annotations = optional(map(string), {})<br/>    }), {})<br/>    redundancy = optional(object({<br/>      enabled      = optional(bool, false)<br/>      max_replicas = optional(number, 4)<br/>      # >= 2. The redundancy block renders a PodDisruptionBudget of minAvailable: 1, which at a floor of 1<br/>      # permits ZERO evictions -- blocking drains, spot replacement and node group upgrades.<br/>      min_replicas = optional(number, 2)<br/>    }), {})<br/><br/>    datasources = optional(list(map(any))) # a list of grafana datasource configurations. Based on the type of the datasource the module will fill in the missing configuration for some supported datasources. Mandatory are name and type fields<br/>    trace_log_mapping = optional(object({<br/>      enabled       = optional(bool, false)<br/>      trace_pattern = optional(string, "trace_id=(\\w+)")<br/>    }), {})<br/><br/>    # 1, pending DMVP-10608. Raising this WITHOUT configuring unified_alerting HA peers gives each replica<br/>    # its own embedded alertmanager: both evaluate the same rules from the shared database and both<br/>    # dispatch, so every notification fires twice. The chart already provides POD_IP and the gossip ports<br/>    # and has a headlessService toggle, so the clustering is small to add -- but it belongs with the<br/>    # database HA question rather than in a PodDisruptionBudget fix.<br/>    replicas            = optional(number, 1)<br/>    extra_configs       = optional(any, {}) # allows to pass extra/custom configs to grafana helm chart, this configs will deep-merged with all generated internal configs and can override the default set ones. All available options can be found in for the specified chart version here: https://artifacthub.io/packages/helm/grafana/grafana?modal=values<br/>    mysql_extra_configs = optional(any, {}) # allows to pass extra/custom configs to grafana-mysql created helm chart, this configs will deep-merged with all generated internal configs and can override the default set ones. All available options can be found in for the specified chart version here: https://artifacthub.io/packages/helm/bitnami/mysql?modal=values<br/>    sso_settings = optional(map(object({    # SSO settings for Grafana. Supports OAuth2 providers (gitlab, github, google, azuread, okta, generic_oauth), SAML, and LDAP. The map key should be the provider name, NOTE: that multiple providers can be passed but if a user(email is identifier) got logged in by using one of the providers it may fail to login by using another provider.<br/>      oauth2_settings = optional(object({<br/>        name                       = string                # Display name shown on the login page as "Sign in with...". This is different from the provider name (which is the map key like "gitlab", "github", "google", "azuread", "okta", "generic_oauth", "saml", "ldap"). The provider name determines the OAuth2 endpoints, while this name is just the label shown to users (e.g., "GitLab", "GitHub", "Company SSO")<br/>        client_id                  = string                # The client ID of your OAuth2 application<br/>        client_secret              = string                # The client secret of your OAuth2 application<br/>        auth_url                   = optional(string)      # OAuth2 authorization URL (not needed for built-in providers: gitlab, github, google, azuread, okta)<br/>        token_url                  = optional(string)      # OAuth2 token URL (not needed for built-in providers: gitlab, github, google, azuread, okta)<br/>        api_url                    = optional(string)      # OAuth2 API URL (not needed for built-in providers: gitlab, github, google, azuread, okta)<br/>        allow_sign_up              = optional(bool, true)  # If true, new users can automatically create Grafana accounts on first login<br/>        auto_login                 = optional(bool, false) # If true, automatically logs in users, skipping the login screen<br/>        scopes                     = optional(string)      # Comma or space-separated list of OAuth2 scopes (e.g., "openid email profile" for GitLab)<br/>        allowed_groups             = optional(string)      # Comma or space-separated list of GitLab group names (e.g., "org-1", "org-2", "dev-team"). In GitLab, "group" is the organizational unit (like "organization" in GitHub). User must be a MEMBER of at least one of these groups to log in. This checks GROUP MEMBERSHIP, NOT the user's role within the group (Maintainer/Developer/Guest). For GitHub: organization names. Requires OAuth scope "read_api" for GitLab or "read:org" for GitHub.<br/>        allowed_domains            = optional(string)      # Comma or space-separated list of email domains. User must belong to at least one domain to log in. For GitHub: requires "user:email" scope and the user's email must be verified in GitHub. Email privacy settings in GitHub may prevent this from working.<br/>        role_attribute_path        = optional(string)      # JSONPath expression to map OAuth provider groups to Grafana roles. Checks if user is a member of SPECIFIC groups (not org names). Example: "contains(groups[*], 'grafana-admin') && 'Admin' || contains(groups[*], 'grafana-editor') && 'Editor' || 'Viewer'" means: if user is in "grafana-admin" group → Admin role, if in "grafana-editor" group → Editor role, otherwise → Viewer. These groups (e.g., "grafana-admin", "grafana-editor") must exist in your GitLab/GitHub and users must be added to them. Different from allowed_groups which checks org membership.<br/>        role_attribute_strict      = optional(bool)        # If true, requires role_attribute_path to be set and valid<br/>        allow_assign_grafana_admin = optional(bool)        # If true, allows assigning Grafana Admin role via OAuth<br/>        skip_org_role_sync         = optional(bool)        # If true, skips syncing organization roles from OAuth<br/>      }))<br/>      saml_settings = optional(object({<br/>        name             = string                # Display name shown on the login page as "Sign in with..."<br/>        idp_metadata_url = optional(string)      # URL to the SAML Identity Provider metadata XML file<br/>        allow_sign_up    = optional(bool, true)  # If true, new users can automatically create Grafana accounts on first login<br/>        auto_login       = optional(bool, false) # If true, automatically logs in users, skipping the login screen<br/>      }))<br/>      ldap_settings = optional(object({<br/>        allow_sign_up = optional(bool, true) # If true, new users can automatically create Grafana accounts on first login<br/>        config = object({<br/>          servers = list(object({<br/>            host            = string                # LDAP server hostname or IP address<br/>            port            = optional(number, 389) # LDAP server port (default: 389 for LDAP, 636 for LDAPS)<br/>            search_base_dns = list(string)          # Base DNs to search for users (e.g., ["ou=users,dc=example,dc=com"])<br/>            search_filter   = string                # LDAP search filter to find users (e.g., "(cn=%s)" or "(uid=%s)")<br/>          }))<br/>        })<br/>      }))<br/>    })), {})<br/>  })</pre> | `{}` | no |
| <a name="input_grafana_admin_password"></a> [grafana\_admin\_password](#input\_grafana\_admin\_password) | grafana admin user password | `string` | `""` | no |
| <a name="input_kube_state_metrics"></a> [kube\_state\_metrics](#input\_kube\_state\_metrics) | Independent kube-state-metrics release shared by the selected metrics collector. Set enabled=false for dashboard-only deployments using an external collector. | <pre>object({<br/>    enabled           = optional(bool, true)<br/>    namespace         = optional(string, null)<br/>    create_namespace  = optional(bool, true)<br/>    chart_version     = optional(string, "7.8.1")<br/>    release_name      = optional(string, "kube-state-metrics")<br/>    fullname_override = optional(string, null)<br/>    extra_configs     = optional(any, {})<br/>  })</pre> | `{}` | no |
| <a name="input_loki_stack"></a> [loki\_stack](#input\_loki\_stack) | Values to pass to loki helm chart | <pre>object({<br/>    enabled          = optional(bool, false)  # whether loki-stack is enabled which brings loki and promtail components(promtail can be separately disabled if needed )<br/>    namespace        = optional(string, null) # the namespace fallbacks to var.namespace if not specified<br/>    create_namespace = optional(bool, true)   # whether create namespace if not exist<br/>    loki = optional(object({<br/>      chart_version    = optional(string, "6.34.0")       # the loki chart version, NOTE: the helm versions >=6.35.0 bring loki-0 pod crash-loops with default configs, makes ure you test things before helm upgrade to newer versions<br/>      release_name     = optional(string, "loki")         # the loki chart release name<br/>      deploymentMode   = optional(string, "SingleBinary") # we have SingleBinary mode by default, and in this mode distributor, ingester, querier, ... and several other components are within single binary loki app<br/>      replicas         = optional(number, 1)              # number of main loki replicas in SingleBinary mode<br/>      auth_enabled     = optional(bool, false)            # should authentication be enabled<br/>      structuredConfig = optional(any, {})                # this provide structured way to pass the loki all configs that available in https://grafana.com/docs/loki/latest/configure/ , for additional field support here code change may be needed or one can use extra_configs option<br/>      commonConfig = optional(object({                    # for more info check https://grafana.com/docs/loki/latest/configuration/#common_config<br/>        replication_factor = optional(number, 1)          # the number of ingesters to write to and read from.<br/>      }), {})<br/>      resources = optional(object({ # resources of loki in SingleBinary mode<br/>        requests = optional(object({<br/>          cpu    = optional(string, "1000m")<br/>          memory = optional(string, "1000Mi")<br/>        }), {})<br/>        limits = optional(object({<br/>          cpu    = optional(string, "1500m")<br/>          memory = optional(string, "2500Mi")<br/>        }), {})<br/>      }), {})<br/>      serviceAccount = optional(object({ # the service account configs that will be assigned to loki main component<br/>        enable      = optional(bool, true)<br/>        name        = optional(string, "loki")<br/>        annotations = optional(map(string), {})<br/>      }), {})<br/>      monitoring = optional(object({ # monitoring related configs<br/>        serviceMonitor = optional(object({<br/>          enabled = optional(bool, true) # whether service monitor is enabled<br/>        }), {})<br/>      }), {})<br/>      ingress = optional(object({ # allows to have loki service accessible from external<br/>        enabled = optional(bool, false)<br/>        type    = optional(string, "nginx")<br/>        public  = optional(bool, true)<br/>        tls = optional(object({<br/>          enabled       = optional(bool, true)<br/>          cert_provider = optional(string, "letsencrypt-prod")<br/>        }), {})<br/>        annotations = optional(map(string), {})<br/>        hosts       = optional(list(string), ["loki.example.com"])<br/>        path        = optional(string, "/")<br/>        path_type   = optional(string, "Prefix")<br/>      }), {})<br/>      schemaConfig = optional(list(object({           # Configures the chunk index schema and where it is stored. for more info check https://grafana.com/docs/loki/latest/configure/#schema_config<br/>        from         = optional(string, "2025-01-01") # defines starting at which date this storage schema will be applied        from         = optional(string, "2025-01-01")<br/>        object_store = optional(string, "filesystem")<br/>        store        = optional(string, "tsdb")<br/>        schema       = optional(string, "v13")<br/>        index = optional(object({<br/>          prefix = optional(string, "index_")<br/>          period = optional(string, "24h")<br/>        }), {})<br/>      })), [{}])<br/>      limits_config = optional(object({                                   # this allows setting limitations and enabling some features for loki. https://grafana.com/docs/loki/latest/configure/#limits_config<br/>        max_query_length          = optional(string, "7d1h")              # the limit to length of chunk store queries. 0 to disable.<br/>        volume_enabled            = optional(bool, true)                  # enables Loki log-volume index queries what can be used in grafana visualize log volume (LogQL → bytes_over_time)<br/>        allow_structured_metadata = optional(bool, true)                  # allow user to send structured metadata in push payload.<br/>        discover_log_levels       = optional(bool, true)                  # discover and add log levels(detected_level) during ingestion, if not present already.<br/>        deletion_mode             = optional(string, "filter-and-delete") # the Deletion mode, Can be one of 'disabled','filter-only', "filter-and-delete". When set to 'filter-only' or 'filter-and-delete', and if retention_enabled=true in the compactor config, then the log entry deletion API endpoints are available<br/>        retention_period          = optional(string, "360h")              # retention period to apply to stored data, only applies if retention_enabled=true in the compactor config. Must be either 0(disabled) or a multiple of 24h, 360h=15days<br/>      }), {})<br/>      compactor_options = optional(object({ # compactor component options, for retention the compactor must run/configured, in "SingleBinary" mode compactor runs in loki single binary and there is no need for compactor separate component so we need only<br/>        retention_enabled    = optional(bool, true)<br/>        working_directory    = optional(string, "/var/loki/compactor")<br/>        delete_request_store = optional(string, "filesystem")<br/>      }), {})<br/>      persistence = optional(object({ # enable persistent disk and configure<br/>        enabled      = optional(bool, true)<br/>        size         = optional(string, "20Gi")<br/>        storageClass = optional(string, "")<br/>        selector     = optional(string, null)<br/>        annotations  = optional(any, {})<br/>      }), {})<br/>      storage = optional(any, { # the storage where loki will place its data, Loki requires a bucket for chunks and the ruler<br/>        type = "filesystem",<br/>        filesystem = {<br/>          chunks_directory    = "/var/loki/chunks"<br/>          rules_directory     = "/var/loki/rules"<br/>          admin_api_directory = "/var/loki/admin"<br/>        }<br/>        bucketNames = {<br/>          chunks = "unused-for-filesystem"<br/>          ruler  = "unused-for-filesystem"<br/>          admin  = "unused-for-filesystem"<br/>        }<br/>      })<br/><br/>      # loki stack other components configs(in SingleBinary mode most of them as separate component are disabled)<br/>      chunksCache = optional(object({            # memcached based cache service which being used for chunks caching and improves loki performance when querying data<br/>        enabled         = optional(bool, true)   # whether enabled, we have this enabled by default, but can be disabled manually<br/>        allocatedMemory = optional(number, 8192) # the memory in MBs we attach to this component, the pods requested memory being calculated based on expression round(allocatedMemory * 1.2)<br/>      }), {})<br/>      resultsCache = optional(object({           # memcached based cache service which being used for chunks caching and improves loki performance when querying data<br/>        enabled         = optional(bool, true)   # whether enabled, we have this enabled by default, but can be disabled manually<br/>        allocatedMemory = optional(number, 1024) # the memory in MBs we attach to this component, the pods requested memory being calculated based on expression round(allocatedMemory * 1.2)<br/>      }), {})<br/>      test           = optional(any, { enabled = false })               # helm tests configs<br/>      lokiCanary     = optional(any, { enabled = false })               # the Loki canary pushes logs to and queries from this loki installation to test that it's working correctly<br/>      ruler          = optional(any, { enabled = false, replicas = 0 }) # the internal loki alerting module, which we do not need as we are going to use grafana alerting mechanism<br/>      compactor      = optional(any, { replicas = 0 })                  # compactor component, in SingleBinary mode this included in loki<br/>      read           = optional(any, { replicas = 0 })                  # read component, in SingleBinary mode this included in loki<br/>      write          = optional(any, { replicas = 0 })                  # write component, in SingleBinary mode this included in loki<br/>      backend        = optional(any, { replicas = 0 })                  # backend component, in SingleBinary mode this included in loki<br/>      ingester       = optional(any, { replicas = 0 })                  # ingester component, in SingleBinary mode this included in loki<br/>      querier        = optional(any, { replicas = 0 })                  # querier component, in SingleBinary mode this included in loki<br/>      queryFrontend  = optional(any, { replicas = 0 })                  # queryFrontend component, in SingleBinary mode this included in loki<br/>      queryScheduler = optional(any, { replicas = 0 })                  # queryScheduler component, in SingleBinary mode this included in loki<br/>      distributor    = optional(any, { replicas = 0 })                  # distributor component, in SingleBinary mode this included in loki<br/>      indexGateway   = optional(any, { replicas = 0 })                  # indexGateway component, in SingleBinary mode this included in loki<br/>      bloomBuilder   = optional(any, { replicas = 0 })                  # bloomBuilder component, in SingleBinary mode this included in loki<br/>      bloomPlanner   = optional(any, { replicas = 0 })                  # bloomPlanner component, in SingleBinary mode this included in loki<br/>      bloomGateway   = optional(any, { replicas = 0 })                  # bloomGateway component, in SingleBinary mode this included in loki<br/><br/>      extra_configs = optional(any, {}) # allows to pass extra/custom configs to loki helm chart, this configs will deep-merged with all generated internal configs and can override the default set ones. All available options can be found in for the specified chart version here: https://artifacthub.io/packages/helm/grafana/loki?modal=values<br/>    }), {})<br/>    # TODO: the promtail deprecated, consider to have this replaced with for example fluent/fluent-bit<br/>    promtail = optional(object({<br/>      enabled               = optional(bool, true)<br/>      chart_version         = optional(string, "6.17.1")<br/>      log_level             = optional(string, "info")<br/>      server_port           = optional(string, "3101")<br/>      clients               = optional(list(string), [])<br/>      log_format            = optional(string, "logfmt")<br/>      extra_scrape_configs  = optional(list(any), [])<br/>      extra_label_configs   = optional(list(map(string)), [])<br/>      extra_pipeline_stages = optional(any, [])<br/>      ignored_containers    = optional(list(string), [])<br/>      ignored_namespaces    = optional(list(string), [])<br/>      extra_configs         = optional(any, {}) # allows to pass extra/custom configs to promtail helm chart, this configs will deep-merged with all generated internal configs and can override the default set ones. All available options can be found in for the specified chart version here: https://artifacthub.io/packages/helm/grafana/promtail?modal=values<br/>    }), {})<br/>  })</pre> | `{}` | no |
| <a name="input_metrics_collector"></a> [metrics\_collector](#input\_metrics\_collector) | Active metrics scraper. Supported values are prometheus and victoria\_metrics. Backend enabled flags control installation separately. | `string` | `"prometheus"` | no |
| <a name="input_namespace"></a> [namespace](#input\_namespace) | n/a | `string` | `"monitoring"` | no |
| <a name="input_node_exporter"></a> [node\_exporter](#input\_node\_exporter) | Independent node-exporter release shared by the selected metrics collector. Set enabled=false for dashboard-only deployments using an external collector. | <pre>object({<br/>    enabled           = optional(bool, true)<br/>    namespace         = optional(string, null)<br/>    create_namespace  = optional(bool, true)<br/>    chart_version     = optional(string, "4.47.1")<br/>    release_name      = optional(string, "node-exporter")<br/>    fullname_override = optional(string, "prometheus-node-exporter")<br/>    resources = optional(object({<br/>      requests = optional(object({<br/>        cpu    = optional(string, "100m")<br/>        memory = optional(string, "200Mi")<br/>      }), {})<br/>      limits = optional(object({<br/>        cpu    = optional(string, "200m")<br/>        memory = optional(string, "500Mi")<br/>      }), {})<br/>    }), {})<br/>    extra_configs = optional(any, {})<br/>  })</pre> | `{}` | no |
| <a name="input_prometheus"></a> [prometheus](#input\_prometheus) | values to be used as prometheus's chart values | <pre>object({<br/>    enabled          = optional(bool, true)   # Manage the kube-prometheus-stack release.<br/>    retain_server    = optional(bool, false)  # Keep historical queries available when another collector is active.<br/>    namespace        = optional(string, null) # the namespace fallbacks to var.namespace if not specified<br/>    create_namespace = optional(bool, true)   # whether create namespace if not exist<br/>    release_name     = optional(string, "prometheus")<br/>    chart_version    = optional(string, "75.8.0")<br/>    retention_days   = optional(string, "15d")<br/>    storage_class    = optional(string, "")<br/>    storage_size     = optional(string, "100Gi")<br/>    access_modes     = optional(list(string), ["ReadWriteOnce"])<br/>    resources = optional(object({<br/>      requests = optional(object({<br/>        cpu    = optional(string, "1")<br/>        memory = optional(string, "2500Mi")<br/>      }), {})<br/>      limits = optional(object({<br/>        cpu    = optional(string, "2")<br/>        memory = optional(string, "3Gi")<br/>      }), {})<br/>    }), {})<br/>    replicas                     = optional(number, 1)<br/>    enable_alertmanager          = optional(bool, true)  # allows to enable alertmanager. By default, we enable it.<br/>    scrape_helm_chart_components = optional(bool, false) # enable scraping all servicemonitors. The chart by default has disabled scraping all servicemonitors. https://artifacthub.io/packages/helm/prometheus-community/kube-prometheus-stack#prometheus-io-scrape<br/>    additional_scrape_configs    = optional(any, [])     # allows to specify additional scrape configs for prometheus. Example can be found in tests/prometheus-additional-scrape-configs/1-example.tf<br/>    ingress = optional(object({<br/>      enabled     = optional(bool, false)<br/>      type        = optional(string, "nginx")<br/>      public      = optional(bool, true)<br/>      tls_enabled = optional(bool, true)<br/><br/>      annotations = optional(map(string), {})<br/>      hosts       = optional(list(string), ["prometheus.example.com"])<br/>      path        = optional(list(string), ["/"])<br/>      path_type   = optional(string, "Prefix")<br/>    }), {})<br/>    kubelet_metrics = optional(list(string), ["container_cpu_.*", "container_memory_.*", "kube_pod_container_status_.*",<br/>      "kube_pod_container_resource_.*", "container_network_.*", "kube_pod_resource_limit",<br/>      "kube_pod_resource_request", "pod_cpu_usage_seconds_total", "pod_memory_usage_bytes",<br/>      "kubelet_volume_stats.*", "volume_operation_total_seconds.*", "container_fs_.*"]<br/>    )<br/>    additional_args = optional(list(object({<br/>      name  = string<br/>      value = string<br/>      })), [<br/>      {<br/>        name  = "query.max-concurrency"<br/>        value = "64"<br/>      },<br/>      {<br/>        name  = "query.timeout"<br/>        value = "2m"<br/>      },<br/>      {<br/>        name  = "query.max-samples"<br/>        value = "75000000"<br/>      }<br/>    ])<br/>    extra_configs = optional(any, {}) # additional chart values; collector activation, monitor CRDs, bundled kube-state-metrics, and validation remoteWrite remain selector-owned<br/>  })</pre> | `{}` | no |
| <a name="input_skip_folder_creation"></a> [skip\_folder\_creation](#input\_skip\_folder\_creation) | If true, folders are created in submodules. If false, folders are created centrally. | `bool` | `false` | no |
| <a name="input_tempo"></a> [tempo](#input\_tempo) | Configs for tempo deployment | <pre>object({<br/>    enabled          = optional(bool, false)<br/>    namespace        = optional(string, null) # the namespace fallbacks to var.namespace if not specified<br/>    create_namespace = optional(bool, true)   # whether create namespace if not exist<br/>    chart_version    = optional(string, "1.23.3")<br/>    release_name     = optional(string, "tempo")<br/>    service_account = optional(object({<br/>      name        = optional(string, "tempo")<br/>      annotations = optional(map(string), {})<br/>    }), {})<br/>    storage = optional(object({<br/>      backend = optional(string, "local")<br/>      backend_configuration = optional(map(any), {<br/>        local = { path = "/var/tempo/traces" },<br/>        wal   = { path = "/var/tempo/wal" }<br/>      })<br/>    }), {})<br/>    enable_service_monitor = optional(bool, true)<br/>    oidc_provider_arn      = optional(string, "")<br/><br/>    metrics_generator = optional(object({<br/>      enabled    = optional(bool, true)<br/>      remote_url = optional(string, null)<br/>    }), {})<br/>    service_graph_dimensions = optional(list(string), []) # Optional Tempo metric labels from trace attributes; each label increases series cardinality.<br/><br/>    persistence = optional(object({<br/>      enabled       = optional(bool, true)<br/>      size          = optional(string, "20Gi")<br/>      storage_class = optional(string, "")<br/>    }), {})<br/>    extra_configs = optional(any, {}) # allows to pass extra/custom configs to tempo helm chart, this configs will deep-merged with all generated internal configs and can override the default set ones. All available options can be found in for the specified chart version here: https://artifacthub.io/packages/helm/grafana/tempo?modal=values<br/>  })</pre> | `{}` | no |
| <a name="input_victoria_metrics"></a> [victoria\_metrics](#input\_victoria\_metrics) | Values to deploy the VictoriaMetrics cluster and Operator-managed VMAgent, and wire the selected metrics collector | <pre>object({<br/>    enabled          = optional(bool, false)<br/>    namespace        = optional(string, null) # the namespace fallbacks to var.namespace if not specified<br/>    create_namespace = optional(bool, true)   # whether create namespace if not exist<br/>    chart_version    = optional(string, "0.31.0")<br/>    release_name     = optional(string, "victoria-metrics")<br/>    retention_period = optional(string, "30d")<br/>    vmstorage = optional(object({<br/>      replica_count = optional(number, 3)<br/>      storage_class = optional(string, "")<br/>      storage_size  = optional(string, "100Gi")<br/>      access_modes  = optional(list(string), ["ReadWriteOnce"])<br/>    }), {})<br/>    vminsert = optional(object({<br/>      replica_count = optional(number, 2)<br/>    }), {})<br/>    vmselect = optional(object({<br/>      replica_count = optional(number, 2)<br/>    }), {})<br/>    operator = optional(object({<br/>      use_existing  = optional(bool, false) # Use a compatible operator and CRDs managed outside this module.<br/>      enabled       = optional(bool, false)<br/>      chart_version = optional(string, "0.67.2")<br/>      release_name  = optional(string, "victoria-metrics-operator")<br/>      extra_configs = optional(any, {})<br/>    }), {})<br/>    agent = optional(object({<br/>      name                    = optional(string, "victoria-metrics-agent")<br/>      replica_count           = optional(number, 1)<br/>      kubelet_scrape_enabled  = optional(bool, true)<br/>      cadvisor_scrape_enabled = optional(bool, true)<br/>      resource_scrape_enabled = optional(bool, false)<br/>      kubernetes_component_scrapes = optional(object({<br/>        namespace            = optional(string, "kube-system")<br/>        api_server_namespace = optional(string, "default")<br/>        api_server           = optional(bool, false)<br/>        core_dns             = optional(bool, true)<br/>        kube_proxy           = optional(bool, true)<br/>        controller_manager   = optional(bool, false)<br/>        scheduler            = optional(bool, false)<br/>        etcd                 = optional(bool, true)<br/>        controller_manager_tls = optional(object({<br/>          ca_file              = optional(string, null)<br/>          server_name          = optional(string, null)<br/>          insecure_skip_verify = optional(bool, false)<br/>        }), null)<br/>        scheduler_tls = optional(object({<br/>          ca_file              = optional(string, null)<br/>          server_name          = optional(string, null)<br/>          insecure_skip_verify = optional(bool, false)<br/>        }), null)<br/>      }), {})<br/>      kube_state_metrics_max_scrape_size = optional(string, "32MiB") # Maximum response size for the generated kube-state-metrics scrape.<br/>      managed_service_scrapes = optional(object({<br/>        kube_state_metrics = optional(bool, true)<br/>        node_exporter      = optional(bool, true)<br/>        tempo              = optional(bool, true)<br/>        loki               = optional(bool, true)<br/>      }), {})<br/>      kubelet_metrics = optional(list(string), [<br/>        "container_cpu_.*",<br/>        "container_memory_.*",<br/>        "container_network_.*",<br/>        "pod_cpu_usage_seconds_total",<br/>        "pod_memory_working_set_bytes",<br/>        "kubelet_volume_stats.*",<br/>        "volume_operation_total_seconds.*",<br/>        "container_fs_.*",<br/>      ])<br/>      extra_scrape_configs = optional(any, [])<br/>      extra_configs        = optional(any, {})<br/>    }), {})<br/>    extra_configs = optional(any, {})<br/>  })</pre> | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_alerts"></a> [alerts](#output\_alerts) | Information about created alert rule groups |
| <a name="output_all_folder_names"></a> [all\_folder\_names](#output\_all\_folder\_names) | All folder names and uids |
| <a name="output_application_dashboards"></a> [application\_dashboards](#output\_application\_dashboards) | application\_dashboard sub-module outputs |
| <a name="output_blocks_by_type"></a> [blocks\_by\_type](#output\_blocks\_by\_type) | n/a |
| <a name="output_folder_uids"></a> [folder\_uids](#output\_folder\_uids) | Map of folder names to folder UIDs for use by external modules |
| <a name="output_grafana"></a> [grafana](#output\_grafana) | grafana sub-module outputs |
| <a name="output_grafana_admin_password"></a> [grafana\_admin\_password](#output\_grafana\_admin\_password) | The admin password for Grafana |
| <a name="output_grafana_url"></a> [grafana\_url](#output\_grafana\_url) | The URL of the Grafana instance |
| <a name="output_kube_state_metrics"></a> [kube\_state\_metrics](#output\_kube\_state\_metrics) | kube-state-metrics sub-module outputs |
| <a name="output_loki"></a> [loki](#output\_loki) | loki sub-module outputs |
| <a name="output_metrics_collector"></a> [metrics\_collector](#output\_metrics\_collector) | The active metrics collector selected by metrics\_collector. |
| <a name="output_metrics_collector_status"></a> [metrics\_collector\_status](#output\_metrics\_collector\_status) | Resolved metrics collector installation and rendered scrape configuration status; scrape booleans do not report runtime target health. |
| <a name="output_node_exporter"></a> [node\_exporter](#output\_node\_exporter) | node-exporter sub-module outputs |
| <a name="output_prometheus"></a> [prometheus](#output\_prometheus) | prometheus sub-module outputs |
| <a name="output_service_alert_configs"></a> [service\_alert\_configs](#output\_service\_alert\_configs) | n/a |
| <a name="output_service_alert_defaults"></a> [service\_alert\_defaults](#output\_service\_alert\_defaults) | n/a |
| <a name="output_tempo"></a> [tempo](#output\_tempo) | tempo sub-module outputs |
| <a name="output_victoria_metrics"></a> [victoria\_metrics](#output\_victoria\_metrics) | VictoriaMetrics child-module outputs. |
| <a name="output_widget_alert_rules"></a> [widget\_alert\_rules](#output\_widget\_alert\_rules) | Information about created widget alert rules |
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | ~> 1.3 |
| <a name="requirement_grafana"></a> [grafana](#requirement\_grafana) | ~> 4.0 |
| <a name="requirement_helm"></a> [helm](#requirement\_helm) | ~> 2.17 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_grafana"></a> [grafana](#provider\_grafana) | 4.45.1 |

## Modules

| Name | Source | Version |
|------|--------|---------|
| <a name="module_alerts"></a> [alerts](#module\_alerts) | ./modules/alerts | n/a |
| <a name="module_application_dashboard"></a> [application\_dashboard](#module\_application\_dashboard) | ./modules/dashboard/ | n/a |
| <a name="module_application_dashboard_json"></a> [application\_dashboard\_json](#module\_application\_dashboard\_json) | ./modules/dashboard-json | n/a |
| <a name="module_grafana"></a> [grafana](#module\_grafana) | ./modules/grafana | n/a |
| <a name="module_kube_state_metrics"></a> [kube\_state\_metrics](#module\_kube\_state\_metrics) | ./modules/kube-state-metrics | n/a |
| <a name="module_loki"></a> [loki](#module\_loki) | ./modules/loki-stack | n/a |
| <a name="module_node_exporter"></a> [node\_exporter](#module\_node\_exporter) | ./modules/node-exporter | n/a |
| <a name="module_prometheus"></a> [prometheus](#module\_prometheus) | ./modules/prometheus | n/a |
| <a name="module_tempo"></a> [tempo](#module\_tempo) | ./modules/tempo | n/a |
| <a name="module_victoria_metrics"></a> [victoria\_metrics](#module\_victoria\_metrics) | ./modules/victoria-metrics | n/a |

## Resources

| Name | Type |
|------|------|
| [grafana_folder.shared_folders](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/folder) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_alerts"></a> [alerts](#input\_alerts) | Alerting configurations, NOTE: we have also option to create alert rules attached to dashboard widget blocks | <pre>object({<br/>    alert_interval_seconds  = optional(number, 10)       # The interval, in seconds, at which all rules in the group are evaluated. If a group contains many rules, the rules are evaluated sequentially<br/>    disable_provenance      = optional(bool, true)       # Allow modifying resources from other sources than Terraform or the Grafana API<br/>    create_folder           = optional(bool, false)      # whether to create folder to place app dashboard and alerts there, if folder with provided name exist already no need to create it again<br/>    folder_name             = optional(string, null)     # The folder name for dashboard, if not set it defaults to var.application_dashboard.folder_name<br/>    group                   = optional(string, "custom") # The alerts general group name<br/>    enable_message_template = optional(bool, true)       # Whether to enable the message template for the alerts<br/>    # Predefined annotations structure for all alerts<br/>    # These annotations will be applied to all alerts and can be overridden by rule-specific annotations<br/>    # Values provided here will also be available in notification templates<br/>    annotations = optional(object({<br/>      component    = optional(string, "") # Component or service name (e.g., "kubernetes", "database", "api")<br/>      owner        = optional(string, "") # Team or person responsible for the alert (e.g., "Platform Team", "DevOps")<br/>      issue_phrase = optional(string, "") # Brief description of the issue type (e.g., "Service Issue", "Infrastructure Alert")<br/>      impact       = optional(string, "") # Description of the impact (e.g., "Service degradation", "Complete outage")<br/>      runbook      = optional(string, "") # URL to runbook or documentation for resolving the issue<br/>      provider     = optional(string, "") # Cloud provider or platform (e.g., "AWS EKS", "GCP", "Azure")<br/>      account      = optional(string, "") # Account or environment identifier (e.g., "production", "staging")<br/>      threshold    = optional(string, "") # Threshold value that triggered the alert (e.g., "80%", "100ms")<br/>      metric       = optional(string, "") # Metric name or type being monitored (e.g., "cpu-usage", "response-time")<br/>    }), {})<br/><br/>    # Predefined labels structure for all alerts<br/>    labels = optional(object({<br/>      priority = optional(string, "P2")<br/>      severity = optional(string, "warning")<br/>      env      = optional(string, "")<br/>    }), {})<br/>    disk_capacity = optional(object({<br/>      enabled              = optional(bool, true)        # Whether to create the global PVC disk-capacity alert<br/>      folder_name          = optional(string, null)      # The folder name for this alert, if not set it defaults to var.alerts.folder_name<br/>      group                = optional(string, "storage") # Grafana alert group name for the disk-capacity rule<br/>      datasource           = optional(string, null)      # Datasource UID for the alert; defaults to VictoriaMetrics when enabled, otherwise Prometheus<br/>      datasource_type      = optional(string, "prometheus")<br/>      namespace            = optional(string, ".*") # Namespace regex for matching PVC metrics<br/>      pvc                  = optional(string, ".*") # PersistentVolumeClaim regex<br/>      threshold            = optional(number, 90)   # Disk usage percent threshold<br/>      pending_period       = optional(string, "5m") # How long the threshold must be exceeded before firing<br/>      no_data_state        = optional(string, "NoData")<br/>      exec_err_state       = optional(string, "Error")<br/>      interval_ms          = optional(number, 1000)<br/>      function             = optional(string, "last")<br/>      settings_mode        = optional(string, "replaceNN")<br/>      settings_replaceWith = optional(number, 0)<br/>      labels               = optional(map(any), {})<br/>      annotations          = optional(map(string), {})<br/>    }), {})<br/>    rules = optional(<br/>      list(object({                                 # Describes custom alert rules<br/>        name           = string                     # The name of the alert rule<br/>        folder_name    = optional(string, null)     # The folder name for the alert rule, if not set it defaults to var.alerts.folder_name<br/>        no_data_state  = optional(string, "NoData") # Describes what state to enter when the rule's query returns No Data<br/>        exec_err_state = optional(string, "Error")  # Describes what state to enter when the rule's query is invalid and the rule cannot be executed<br/><br/>        labels               = optional(map(any), {})         # Labels help to define matchers in notification policy to control where to send each alert. Can be any key-value pairs<br/>        annotations          = optional(map(string), {})      # Annotations to set to the alert rule. Annotations will be used to customize the alert message in notifications template. Can be any key-value pairs<br/>        group                = optional(string, "custom")     # Grafana alert group name in which the rule will be created/grouped<br/>        datasource           = string                         # Name of the datasource used for the alert<br/>        datasource_type      = optional(string, "prometheus") # The type of the datasource, possible values are prometheus or loki<br/>        interval_ms          = optional(number, 1000)         # The interval in milliseconds for the alert rule<br/>        expr                 = optional(string, null)         # Full expression for the alert<br/>        metric_name          = optional(string, "")           # Prometheus metric name which queries the data for the alert<br/>        metric_function      = optional(string, "")           # Prometheus function used with metric for queries, like rate, sum etc.<br/>        metric_interval      = optional(string, "")           # The time interval with using functions like rate<br/>        settings_mode        = optional(string, "replaceNN")  # The mode used in B block, possible values are Strict, replaceNN, dropNN<br/>        settings_replaceWith = optional(number, 0)            # The value by which NaN results of the query will be replaced<br/>        filters              = optional(any, {})              # Filters object to identify each service for alerting<br/>        function             = optional(string, "mean")       # One of Reduce functions which will be used in B block for alerting<br/>        equation             = string                         # The equation in the math expression which compares B blocks value with a number and generates an alert if needed. Possible values: gt, lt, gte, lte, e<br/>        threshold            = number                         # The value against which B blocks are compared in the math expression<br/>        pending_period       = optional(string, "0")          # Define for how long to wait to trigger alert if condition satisfies<br/>        condition            = optional(string, null)         # Full custom compare condition on evaluated value $B<br/>    })), [])<br/>    contact_points = optional(object({<br/>      slack = optional(list(object({                                                         # Slack contact points list<br/>        name                    = string                                                     # The name of the contact point<br/>        endpoint_url            = optional(string, "https://slack.com/api/chat.postMessage") # Use this to override the Slack API endpoint URL to send requests to<br/>        icon_emoji              = optional(string, "")                                       # The name of a Slack workspace emoji to use as the bot icon<br/>        icon_url                = optional(string, "")                                       # A URL of an image to use as the bot icon<br/>        recipient               = optional(string, null)                                     # Channel, private group, or IM channel (can be an encoded ID or a name) to send messages to<br/>        text                    = optional(string, "")                                       # Templated content of the message<br/>        title                   = optional(string, "")                                       # Templated title of the message<br/>        token                   = optional(string, "")                                       # A Slack API token,for sending messages directly without the webhook method<br/>        webhook_url             = optional(string, "")                                       # A Slack webhook URL,for sending messages via the webhook method<br/>        username                = optional(string, "")                                       # Username for the bot to use<br/>        disable_resolve_message = optional(bool, false)                                      # Whether to disable sending resolve messages<br/>      })), [])<br/>      opsgenie = optional(list(object({                                                  # OpsGenie contact points list<br/>        name                    = string                                                 # The name of the contact point<br/>        api_key                 = string                                                 # The OpsGenie API key to use<br/>        auto_close              = optional(bool, false)                                  # Whether to auto-close alerts in OpsGenie when they resolve in the Alert manager<br/>        message                 = optional(string, "")                                   # The templated content of the message<br/>        api_url                 = optional(string, "https://api.opsgenie.com/v2/alerts") # Allows customization of the OpsGenie API URL<br/>        disable_resolve_message = optional(bool, false)                                  # Whether to disable sending resolve messages<br/>      })), [])<br/>      teams = optional(list(object({                    # Teams contact points list<br/>        name                    = string                # The name of the contact point<br/>        url                     = string                # The MS Teams Webhook URL to use<br/>        message                 = optional(string, "")  # The templated content of the message<br/>        disable_resolve_message = optional(bool, false) # Whether to disable sending resolve messages<br/>        section_title           = optional(string, "")  # The templated subtitle for each message section.<br/>        title                   = optional(string, "")  # The templated title of the message<br/>      })), [])<br/>      webhook = optional(list(object({                     # Contact points that send notifications to an arbitrary webhook, using the Prometheus webhook format<br/>        name                      = string                 # The name of the contact point<br/>        url                       = string                 # The URL to send webhook requests to<br/>        authorization_credentials = optional(string, null) # Allows a custom authorization scheme - attaches an auth header with this value. Do not use in conjunction with basic auth parameters<br/>        authorization_scheme      = optional(string, null) # Allows a custom authorization scheme - attaches an auth header with this name. Do not use in conjunction with basic auth parameters<br/>        basic_auth_password       = optional(string, null) # The password component of the basic auth credentials to use<br/>        basic_auth_user           = optional(string, null) # The username component of the basic auth credentials to use<br/>        disable_resolve_message   = optional(bool, false)  # Whether to disable sending resolve messages. Defaults to<br/>        settings                  = optional(any, null)    # Additional custom properties to attach to the notifier<br/>      })), [])<br/>    }), null)<br/>    notifications = optional(object({<br/>      contact_point   = optional(string, "Slack")       # The default contact point to route all unmatched notifications to<br/>      group_by        = optional(list(string), ["..."]) # A list of alert labels to group alerts into notifications by<br/>      group_interval  = optional(string, "5m")          # Minimum time interval between two notifications for the same group<br/>      repeat_interval = optional(string, "4h")          # Minimum time interval for re-sending a notification if an alert is still firing<br/><br/>      mute_timing = optional(object({                  # Mute timing config, which will be applied on all policies<br/>        name = optional(string, "Default mute timing") # the name of mute timing<br/>        intervals = optional(list(object({             # the mute timing interval configs<br/>          weekdays      = optional(string, null)<br/>          days_of_month = optional(string, null)<br/>          months        = optional(string, null)<br/>          years         = optional(string, null)<br/>          location      = optional(string, null)<br/>          times = optional(object({<br/>            start = optional(string, "00:00")<br/>            end   = optional(string, "24:59")<br/>          }), null)<br/>        })), [])<br/>      }), null)<br/><br/>      policies = optional(list(object({<br/>        contact_point = optional(string, null) # The contact point to route notifications that match this rule to<br/>        continue      = optional(bool, true)   # Whether to continue matching subsequent rules if an alert matches the current rule. Otherwise, the rule will be 'consumed' by the first policy to match it<br/>        group_by      = optional(list(string), ["..."])<br/><br/>        matchers = optional(list(object({<br/>          label = optional(string, "priority") # The name of the label to match against<br/>          match = optional(string, "=")        # The operator to apply when matching values of the given label. Allowed operators are = for equality, != for negated equality, =~ for regex equality, and !~ for negated regex equality<br/>          value = optional(string, "P1")       # The label value to match against<br/>        })), [])<br/>        policies = optional(list(object({ # sub-policies(there is also possibility to implement also ability for sub.sub.sub-policies, but for not seems existing configs are enough)<br/>          contact_point = optional(string, null)<br/>          continue      = optional(bool, true)<br/>          group_by      = optional(list(string), ["..."])<br/>          mute_timings  = optional(list(string), [])<br/><br/>          matchers = optional(list(object({<br/>            label = optional(string, "priority")<br/>            match = optional(string, "=")<br/>            value = optional(string, "P1")<br/>          })), [])<br/>        })), [])<br/>      })), [])<br/>    }), null)<br/>  })</pre> | `{}` | no |
| <a name="input_application_dashboard"></a> [application\_dashboard](#input\_application\_dashboard) | Dashboard for monitoring applications | <pre>list(object({<br/>    name             = string<br/>    defaults         = optional(any, {})                         # allows to pass/override some general defaults for datasources and widgets<br/>    folder_name      = optional(string, "application-dashboard") # the folder name for dashboard<br/>    namespace        = optional(string, "prod")<br/>    rows             = optional(any, [])<br/>    time_range_hours = optional(number, 6) # dashboard time range in hours (6, 12, 18, 24), default 6<br/>    data_source = optional(object({<br/>      uid  = optional(string, null) # defaults to VictoriaMetrics when enabled, otherwise Prometheus<br/>      type = optional(string, "prometheus")<br/>    }), {})<br/>    loki_datasource_uid = optional(string, "loki") # the default datasource that will be used on loki/logs related widgets/blocks, "block/service" block allows to pass custom value for this variable<br/>    variables = optional(list(object({             # Allows to define variables to be used in dashboard<br/>      name             = string<br/>      type             = optional(string, "custom")<br/>      hide             = optional(number, 0)<br/>      includeAll       = optional(bool, false)<br/>      multi            = optional(bool, false)<br/>      query            = optional(string, "")<br/>      queryValue       = optional(string, "")<br/>      skipUrlSync      = optional(bool, false)<br/>      allowCustomValue = optional(bool, false)<br/>      options = optional(list(object({<br/>        selected = optional(bool, false)<br/>        value    = string<br/>        text     = optional(string, null)<br/>      })), [])<br/>    })), [])<br/>    alerts = optional(any, { enabled = true }) # Allows to configure globally dashboard block/(sla|ingress|service) blocks/widgets related alerts<br/>  }))</pre> | `[]` | no |
| <a name="input_dashboards_json_files"></a> [dashboards\_json\_files](#input\_dashboards\_json\_files) | Json definition of dashboard. For quickly provisioning dashboards from files | `list(string)` | `[]` | no |
| <a name="input_deploy_grafana_stack_dashboard"></a> [deploy\_grafana\_stack\_dashboard](#input\_deploy\_grafana\_stack\_dashboard) | Whether to deploy the grafana stack dashboard | `bool` | `true` | no |
| <a name="input_grafana"></a> [grafana](#input\_grafana) | Values to construct the values file for Grafana Helm chart | <pre>object({<br/>    enabled          = optional(bool, true)<br/>    namespace        = optional(string, null) # the namespace fallbacks to var.namespace if not specified<br/>    create_namespace = optional(bool, true)   # whether create namespace if not exist<br/>    chart_version    = optional(string, "15.5.3")<br/>    chart_repository = optional(string, "https://grafana-community.github.io/helm-charts")<br/>    release_name     = optional(string, "grafana")<br/>    resources = optional(object({<br/>      requests = optional(object({<br/>        cpu    = optional(string, "1")<br/>        memory = optional(string, "2Gi")<br/>      }), {})<br/>      limits = optional(object({<br/>        cpu    = optional(string, "2")<br/>        memory = optional(string, "3Gi")<br/>      }), {})<br/>    }), {})<br/>    database = optional(object({           # configure external(or in helm created) database base storing/persisting grafana data<br/>      enabled       = optional(bool, true) # whether database based persistence is enabled<br/>      create        = optional(bool, true) # whether to create mysql databases or use already existing database<br/>      name          = optional(string, "grafana")<br/>      type          = optional(string, "mysql") # when we set external database we can set any sql compatible one like postgresql or ms sql, but when we create database it supports only mysql and changing this field do not affect<br/>      host          = optional(string, null)    # it will set right host for grafana mysql in case create=true<br/>      user          = optional(string, "grafana")<br/>      password      = optional(string, null)     # if not set it will use var.grafana_admin_password<br/>      root_password = optional(string, null)     # if not set it will use var.grafana_admin_password<br/>      persistence = optional(object({            # allows to configure created(when database.create=true) mysql databases storage/persistence configs<br/>        enabled       = optional(bool, true)     # whether to have created in k8s mysql database with persistence<br/>        size          = optional(string, "20Gi") # the size of primary persistent volume of mysql when creating it<br/>        storage_class = optional(string, "")     # default storage class for the mysql database<br/>      }), {})<br/>      # the size of primary persistent volume of mysql when creating it<br/>      extra_flags = optional(string, "--skip-log-bin") # allows to set extra flags(whitespace separated) on grafana mysql primary instance, we have by default skip-log-bin flag set to disable bin-logs which overload mysql disc and/but we do not use multi replica mysql here<br/>    }), {})<br/>    persistence = optional(object({ # configure pvc base storing/persisting grafana data(it uses sqlite DB in this mode), NOTE: we use mysql database for data storage by default and no need to enable persistence if DB is set, so that we have persistence disable here by default<br/>      enabled       = optional(bool, false)<br/>      type          = optional(string, "pvc")<br/>      size          = optional(string, "20Gi")<br/>      storage_class = optional(string, "")<br/>    }), {})<br/>    ingress = optional(object({<br/>      annotations = optional(map(string), {})<br/>      hosts       = optional(list(string), ["grafana.example.com"])<br/>      path        = optional(string, "/")<br/>      path_type   = optional(string, "Prefix")<br/>      type        = optional(string, "nginx")<br/>      public      = optional(bool, true)<br/>      tls_enabled = optional(bool, true)<br/>    }))<br/>    service_account = optional(object({<br/>      name        = optional(string, "grafana")<br/>      enable      = optional(bool, true)<br/>      annotations = optional(map(string), {})<br/>    }), {})<br/>    redundancy = optional(object({<br/>      enabled      = optional(bool, false)<br/>      max_replicas = optional(number, 4)<br/>      min_replicas = optional(number, 1)<br/>    }), {})<br/><br/>    datasources = optional(list(map(any))) # a list of grafana datasource configurations. Based on the type of the datasource the module will fill in the missing configuration for some supported datasources. Mandatory are name and type fields<br/>    trace_log_mapping = optional(object({<br/>      enabled       = optional(bool, false)<br/>      trace_pattern = optional(string, "trace_id=(\\w+)")<br/>    }), {})<br/><br/>    replicas            = optional(number, 1)<br/>    extra_configs       = optional(any, {}) # allows to pass extra/custom configs to grafana helm chart, this configs will deep-merged with all generated internal configs and can override the default set ones. All available options can be found in for the specified chart version here: https://artifacthub.io/packages/helm/grafana/grafana?modal=values<br/>    mysql_extra_configs = optional(any, {}) # allows to pass extra/custom configs to grafana-mysql created helm chart, this configs will deep-merged with all generated internal configs and can override the default set ones. All available options can be found in for the specified chart version here: https://artifacthub.io/packages/helm/bitnami/mysql?modal=values<br/>    sso_settings = optional(map(object({    # SSO settings for Grafana. Supports OAuth2 providers (gitlab, github, google, azuread, okta, generic_oauth), SAML, and LDAP. The map key should be the provider name, NOTE: that multiple providers can be passed but if a user(email is identifier) got logged in by using one of the providers it may fail to login by using another provider.<br/>      oauth2_settings = optional(object({<br/>        name                       = string                # Display name shown on the login page as "Sign in with...". This is different from the provider name (which is the map key like "gitlab", "github", "google", "azuread", "okta", "generic_oauth", "saml", "ldap"). The provider name determines the OAuth2 endpoints, while this name is just the label shown to users (e.g., "GitLab", "GitHub", "Company SSO")<br/>        client_id                  = string                # The client ID of your OAuth2 application<br/>        client_secret              = string                # The client secret of your OAuth2 application<br/>        auth_url                   = optional(string)      # OAuth2 authorization URL (not needed for built-in providers: gitlab, github, google, azuread, okta)<br/>        token_url                  = optional(string)      # OAuth2 token URL (not needed for built-in providers: gitlab, github, google, azuread, okta)<br/>        api_url                    = optional(string)      # OAuth2 API URL (not needed for built-in providers: gitlab, github, google, azuread, okta)<br/>        allow_sign_up              = optional(bool, true)  # If true, new users can automatically create Grafana accounts on first login<br/>        auto_login                 = optional(bool, false) # If true, automatically logs in users, skipping the login screen<br/>        scopes                     = optional(string)      # Comma or space-separated list of OAuth2 scopes (e.g., "openid email profile" for GitLab)<br/>        allowed_groups             = optional(string)      # Comma or space-separated list of GitLab group names (e.g., "org-1", "org-2", "dev-team"). In GitLab, "group" is the organizational unit (like "organization" in GitHub). User must be a MEMBER of at least one of these groups to log in. This checks GROUP MEMBERSHIP, NOT the user's role within the group (Maintainer/Developer/Guest). For GitHub: organization names. Requires OAuth scope "read_api" for GitLab or "read:org" for GitHub.<br/>        allowed_domains            = optional(string)      # Comma or space-separated list of email domains. User must belong to at least one domain to log in. For GitHub: requires "user:email" scope and the user's email must be verified in GitHub. Email privacy settings in GitHub may prevent this from working.<br/>        role_attribute_path        = optional(string)      # JSONPath expression to map OAuth provider groups to Grafana roles. Checks if user is a member of SPECIFIC groups (not org names). Example: "contains(groups[*], 'grafana-admin') && 'Admin' || contains(groups[*], 'grafana-editor') && 'Editor' || 'Viewer'" means: if user is in "grafana-admin" group → Admin role, if in "grafana-editor" group → Editor role, otherwise → Viewer. These groups (e.g., "grafana-admin", "grafana-editor") must exist in your GitLab/GitHub and users must be added to them. Different from allowed_groups which checks org membership.<br/>        role_attribute_strict      = optional(bool)        # If true, requires role_attribute_path to be set and valid<br/>        allow_assign_grafana_admin = optional(bool)        # If true, allows assigning Grafana Admin role via OAuth<br/>        skip_org_role_sync         = optional(bool)        # If true, skips syncing organization roles from OAuth<br/>      }))<br/>      saml_settings = optional(object({<br/>        name             = string                # Display name shown on the login page as "Sign in with..."<br/>        idp_metadata_url = optional(string)      # URL to the SAML Identity Provider metadata XML file<br/>        allow_sign_up    = optional(bool, true)  # If true, new users can automatically create Grafana accounts on first login<br/>        auto_login       = optional(bool, false) # If true, automatically logs in users, skipping the login screen<br/>      }))<br/>      ldap_settings = optional(object({<br/>        allow_sign_up = optional(bool, true) # If true, new users can automatically create Grafana accounts on first login<br/>        config = object({<br/>          servers = list(object({<br/>            host            = string                # LDAP server hostname or IP address<br/>            port            = optional(number, 389) # LDAP server port (default: 389 for LDAP, 636 for LDAPS)<br/>            search_base_dns = list(string)          # Base DNs to search for users (e.g., ["ou=users,dc=example,dc=com"])<br/>            search_filter   = string                # LDAP search filter to find users (e.g., "(cn=%s)" or "(uid=%s)")<br/>          }))<br/>        })<br/>      }))<br/>    })), {})<br/>  })</pre> | `{}` | no |
| <a name="input_grafana_admin_password"></a> [grafana\_admin\_password](#input\_grafana\_admin\_password) | grafana admin user password | `string` | `""` | no |
| <a name="input_kube_state_metrics"></a> [kube\_state\_metrics](#input\_kube\_state\_metrics) | Independent kube-state-metrics release shared by the selected metrics collector. | <pre>object({<br/>    enabled           = optional(bool, true)<br/>    namespace         = optional(string, null)<br/>    create_namespace  = optional(bool, true)<br/>    chart_version     = optional(string, "7.8.1")<br/>    release_name      = optional(string, "kube-state-metrics")<br/>    fullname_override = optional(string, null)<br/>    extra_configs     = optional(any, {})<br/>  })</pre> | `{}` | no |
| <a name="input_loki_stack"></a> [loki\_stack](#input\_loki\_stack) | Values to pass to loki helm chart | <pre>object({<br/>    enabled          = optional(bool, false)  # whether loki-stack is enabled which brings loki and promtail components(promtail can be separately disabled if needed )<br/>    namespace        = optional(string, null) # the namespace fallbacks to var.namespace if not specified<br/>    create_namespace = optional(bool, true)   # whether create namespace if not exist<br/>    loki = optional(object({<br/>      chart_version    = optional(string, "6.34.0")       # the loki chart version, NOTE: the helm versions >=6.35.0 bring loki-0 pod crash-loops with default configs, makes ure you test things before helm upgrade to newer versions<br/>      release_name     = optional(string, "loki")         # the loki chart release name<br/>      deploymentMode   = optional(string, "SingleBinary") # we have SingleBinary mode by default, and in this mode distributor, ingester, querier, ... and several other components are within single binary loki app<br/>      replicas         = optional(number, 1)              # number of main loki replicas in SingleBinary mode<br/>      auth_enabled     = optional(bool, false)            # should authentication be enabled<br/>      structuredConfig = optional(any, {})                # this provide structured way to pass the loki all configs that available in https://grafana.com/docs/loki/latest/configure/ , for additional field support here code change may be needed or one can use extra_configs option<br/>      commonConfig = optional(object({                    # for more info check https://grafana.com/docs/loki/latest/configuration/#common_config<br/>        replication_factor = optional(number, 1)          # the number of ingesters to write to and read from.<br/>      }), {})<br/>      resources = optional(object({ # resources of loki in SingleBinary mode<br/>        requests = optional(object({<br/>          cpu    = optional(string, "1000m")<br/>          memory = optional(string, "1000Mi")<br/>        }), {})<br/>        limits = optional(object({<br/>          cpu    = optional(string, "1500m")<br/>          memory = optional(string, "2500Mi")<br/>        }), {})<br/>      }), {})<br/>      serviceAccount = optional(object({ # the service account configs that will be assigned to loki main component<br/>        enable      = optional(bool, true)<br/>        name        = optional(string, "loki")<br/>        annotations = optional(map(string), {})<br/>      }), {})<br/>      monitoring = optional(object({ # monitoring related configs<br/>        serviceMonitor = optional(object({<br/>          enabled = optional(bool, true) # whether service monitor is enabled<br/>        }), {})<br/>      }), {})<br/>      ingress = optional(object({ # allows to have loki service accessible from external<br/>        enabled = optional(bool, false)<br/>        type    = optional(string, "nginx")<br/>        public  = optional(bool, true)<br/>        tls = optional(object({<br/>          enabled       = optional(bool, true)<br/>          cert_provider = optional(string, "letsencrypt-prod")<br/>        }), {})<br/>        annotations = optional(map(string), {})<br/>        hosts       = optional(list(string), ["loki.example.com"])<br/>        path        = optional(string, "/")<br/>        path_type   = optional(string, "Prefix")<br/>      }), {})<br/>      schemaConfig = optional(list(object({           # Configures the chunk index schema and where it is stored. for more info check https://grafana.com/docs/loki/latest/configure/#schema_config<br/>        from         = optional(string, "2025-01-01") # defines starting at which date this storage schema will be applied        from         = optional(string, "2025-01-01")<br/>        object_store = optional(string, "filesystem")<br/>        store        = optional(string, "tsdb")<br/>        schema       = optional(string, "v13")<br/>        index = optional(object({<br/>          prefix = optional(string, "index_")<br/>          period = optional(string, "24h")<br/>        }), {})<br/>      })), [{}])<br/>      limits_config = optional(object({                                   # this allows setting limitations and enabling some features for loki. https://grafana.com/docs/loki/latest/configure/#limits_config<br/>        max_query_length          = optional(string, "7d1h")              # the limit to length of chunk store queries. 0 to disable.<br/>        volume_enabled            = optional(bool, true)                  # enables Loki log-volume index queries what can be used in grafana visualize log volume (LogQL → bytes_over_time)<br/>        allow_structured_metadata = optional(bool, true)                  # allow user to send structured metadata in push payload.<br/>        discover_log_levels       = optional(bool, true)                  # discover and add log levels(detected_level) during ingestion, if not present already.<br/>        deletion_mode             = optional(string, "filter-and-delete") # the Deletion mode, Can be one of 'disabled','filter-only', "filter-and-delete". When set to 'filter-only' or 'filter-and-delete', and if retention_enabled=true in the compactor config, then the log entry deletion API endpoints are available<br/>        retention_period          = optional(string, "360h")              # retention period to apply to stored data, only applies if retention_enabled=true in the compactor config. Must be either 0(disabled) or a multiple of 24h, 360h=15days<br/>      }), {})<br/>      compactor_options = optional(object({ # compactor component options, for retention the compactor must run/configured, in "SingleBinary" mode compactor runs in loki single binary and there is no need for compactor separate component so we need only<br/>        retention_enabled    = optional(bool, true)<br/>        working_directory    = optional(string, "/var/loki/compactor")<br/>        delete_request_store = optional(string, "filesystem")<br/>      }), {})<br/>      persistence = optional(object({ # enable persistent disk and configure<br/>        enabled      = optional(bool, true)<br/>        size         = optional(string, "20Gi")<br/>        storageClass = optional(string, "")<br/>        selector     = optional(string, null)<br/>        annotations  = optional(any, {})<br/>      }), {})<br/>      storage = optional(any, { # the storage where loki will place its data, Loki requires a bucket for chunks and the ruler<br/>        type = "filesystem",<br/>        filesystem = {<br/>          chunks_directory    = "/var/loki/chunks"<br/>          rules_directory     = "/var/loki/rules"<br/>          admin_api_directory = "/var/loki/admin"<br/>        }<br/>        bucketNames = {<br/>          chunks = "unused-for-filesystem"<br/>          ruler  = "unused-for-filesystem"<br/>          admin  = "unused-for-filesystem"<br/>        }<br/>      })<br/><br/>      # loki stack other components configs(in SingleBinary mode most of them as separate component are disabled)<br/>      chunksCache = optional(object({            # memcached based cache service which being used for chunks caching and improves loki performance when querying data<br/>        enabled         = optional(bool, true)   # whether enabled, we have this enabled by default, but can be disabled manually<br/>        allocatedMemory = optional(number, 8192) # the memory in MBs we attach to this component, the pods requested memory being calculated based on expression round(allocatedMemory * 1.2)<br/>      }), {})<br/>      resultsCache = optional(object({           # memcached based cache service which being used for chunks caching and improves loki performance when querying data<br/>        enabled         = optional(bool, true)   # whether enabled, we have this enabled by default, but can be disabled manually<br/>        allocatedMemory = optional(number, 1024) # the memory in MBs we attach to this component, the pods requested memory being calculated based on expression round(allocatedMemory * 1.2)<br/>      }), {})<br/>      test           = optional(any, { enabled = false })               # helm tests configs<br/>      lokiCanary     = optional(any, { enabled = false })               # the Loki canary pushes logs to and queries from this loki installation to test that it's working correctly<br/>      ruler          = optional(any, { enabled = false, replicas = 0 }) # the internal loki alerting module, which we do not need as we are going to use grafana alerting mechanism<br/>      compactor      = optional(any, { replicas = 0 })                  # compactor component, in SingleBinary mode this included in loki<br/>      read           = optional(any, { replicas = 0 })                  # read component, in SingleBinary mode this included in loki<br/>      write          = optional(any, { replicas = 0 })                  # write component, in SingleBinary mode this included in loki<br/>      backend        = optional(any, { replicas = 0 })                  # backend component, in SingleBinary mode this included in loki<br/>      ingester       = optional(any, { replicas = 0 })                  # ingester component, in SingleBinary mode this included in loki<br/>      querier        = optional(any, { replicas = 0 })                  # querier component, in SingleBinary mode this included in loki<br/>      queryFrontend  = optional(any, { replicas = 0 })                  # queryFrontend component, in SingleBinary mode this included in loki<br/>      queryScheduler = optional(any, { replicas = 0 })                  # queryScheduler component, in SingleBinary mode this included in loki<br/>      distributor    = optional(any, { replicas = 0 })                  # distributor component, in SingleBinary mode this included in loki<br/>      indexGateway   = optional(any, { replicas = 0 })                  # indexGateway component, in SingleBinary mode this included in loki<br/>      bloomBuilder   = optional(any, { replicas = 0 })                  # bloomBuilder component, in SingleBinary mode this included in loki<br/>      bloomPlanner   = optional(any, { replicas = 0 })                  # bloomPlanner component, in SingleBinary mode this included in loki<br/>      bloomGateway   = optional(any, { replicas = 0 })                  # bloomGateway component, in SingleBinary mode this included in loki<br/><br/>      extra_configs = optional(any, {}) # allows to pass extra/custom configs to loki helm chart, this configs will deep-merged with all generated internal configs and can override the default set ones. All available options can be found in for the specified chart version here: https://artifacthub.io/packages/helm/grafana/loki?modal=values<br/>    }), {})<br/>    # TODO: the promtail deprecated, consider to have this replaced with for example fluent/fluent-bit<br/>    promtail = optional(object({<br/>      enabled               = optional(bool, true)<br/>      chart_version         = optional(string, "6.17.1")<br/>      log_level             = optional(string, "info")<br/>      server_port           = optional(string, "3101")<br/>      clients               = optional(list(string), [])<br/>      log_format            = optional(string, "logfmt")<br/>      extra_scrape_configs  = optional(list(any), [])<br/>      extra_label_configs   = optional(list(map(string)), [])<br/>      extra_pipeline_stages = optional(any, [])<br/>      ignored_containers    = optional(list(string), [])<br/>      ignored_namespaces    = optional(list(string), [])<br/>      extra_configs         = optional(any, {}) # allows to pass extra/custom configs to promtail helm chart, this configs will deep-merged with all generated internal configs and can override the default set ones. All available options can be found in for the specified chart version here: https://artifacthub.io/packages/helm/grafana/promtail?modal=values<br/>    }), {})<br/>  })</pre> | `{}` | no |
| <a name="input_metrics_collector"></a> [metrics\_collector](#input\_metrics\_collector) | Active metrics scraper. Supported values are prometheus and victoria\_metrics. Backend enabled flags control installation separately. | `string` | `"prometheus"` | no |
| <a name="input_namespace"></a> [namespace](#input\_namespace) | n/a | `string` | `"monitoring"` | no |
| <a name="input_node_exporter"></a> [node\_exporter](#input\_node\_exporter) | Independent node-exporter release shared by the selected metrics collector. | <pre>object({<br/>    enabled           = optional(bool, true)<br/>    namespace         = optional(string, null)<br/>    create_namespace  = optional(bool, true)<br/>    chart_version     = optional(string, "4.47.1")<br/>    release_name      = optional(string, "node-exporter")<br/>    fullname_override = optional(string, "prometheus-node-exporter")<br/>    resources = optional(object({<br/>      requests = optional(object({<br/>        cpu    = optional(string, "100m")<br/>        memory = optional(string, "200Mi")<br/>      }), {})<br/>      limits = optional(object({<br/>        cpu    = optional(string, "200m")<br/>        memory = optional(string, "500Mi")<br/>      }), {})<br/>    }), {})<br/>    extra_configs = optional(any, {})<br/>  })</pre> | `{}` | no |
| <a name="input_prometheus"></a> [prometheus](#input\_prometheus) | values to be used as prometheus's chart values | <pre>object({<br/>    enabled          = optional(bool, true)   # Manage the kube-prometheus-stack release.<br/>    retain_server    = optional(bool, false)  # Keep historical queries available when another collector is active.<br/>    namespace        = optional(string, null) # the namespace fallbacks to var.namespace if not specified<br/>    create_namespace = optional(bool, true)   # whether create namespace if not exist<br/>    release_name     = optional(string, "prometheus")<br/>    chart_version    = optional(string, "75.8.0")<br/>    retention_days   = optional(string, "15d")<br/>    storage_class    = optional(string, "")<br/>    storage_size     = optional(string, "100Gi")<br/>    access_modes     = optional(list(string), ["ReadWriteOnce"])<br/>    resources = optional(object({<br/>      requests = optional(object({<br/>        cpu    = optional(string, "1")<br/>        memory = optional(string, "2500Mi")<br/>      }), {})<br/>      limits = optional(object({<br/>        cpu    = optional(string, "2")<br/>        memory = optional(string, "3Gi")<br/>      }), {})<br/>    }), {})<br/>    replicas                     = optional(number, 1)<br/>    enable_alertmanager          = optional(bool, true)  # allows to enable alertmanager. By default, we enable it.<br/>    scrape_helm_chart_components = optional(bool, false) # enable scraping all servicemonitors. The chart by default has disabled scraping all servicemonitors. https://artifacthub.io/packages/helm/prometheus-community/kube-prometheus-stack#prometheus-io-scrape<br/>    additional_scrape_configs    = optional(any, [])     # allows to specify additional scrape configs for prometheus. Example can be found in tests/prometheus-additional-scrape-configs/1-example.tf<br/>    ingress = optional(object({<br/>      enabled     = optional(bool, false)<br/>      type        = optional(string, "nginx")<br/>      public      = optional(bool, true)<br/>      tls_enabled = optional(bool, true)<br/><br/>      annotations = optional(map(string), {})<br/>      hosts       = optional(list(string), ["prometheus.example.com"])<br/>      path        = optional(list(string), ["/"])<br/>      path_type   = optional(string, "Prefix")<br/>    }), {})<br/>    kubelet_metrics = optional(list(string), ["container_cpu_.*", "container_memory_.*", "kube_pod_container_status_.*",<br/>      "kube_pod_container_resource_.*", "container_network_.*", "kube_pod_resource_limit",<br/>      "kube_pod_resource_request", "pod_cpu_usage_seconds_total", "pod_memory_usage_bytes",<br/>      "kubelet_volume_stats.*", "volume_operation_total_seconds.*", "container_fs_.*"]<br/>    )<br/>    additional_args = optional(list(object({<br/>      name  = string<br/>      value = string<br/>      })), [<br/>      {<br/>        name  = "query.max-concurrency"<br/>        value = "64"<br/>      },<br/>      {<br/>        name  = "query.timeout"<br/>        value = "2m"<br/>      },<br/>      {<br/>        name  = "query.max-samples"<br/>        value = "75000000"<br/>      }<br/>    ])<br/>    extra_configs = optional(any, {}) # additional chart values; collector activation, monitor CRDs, bundled kube-state-metrics, and validation remoteWrite remain selector-owned<br/>  })</pre> | `{}` | no |
| <a name="input_skip_folder_creation"></a> [skip\_folder\_creation](#input\_skip\_folder\_creation) | If true, folders are created in submodules. If false, folders are created centrally. | `bool` | `false` | no |
| <a name="input_tempo"></a> [tempo](#input\_tempo) | Configs for tempo deployment | <pre>object({<br/>    enabled          = optional(bool, false)<br/>    namespace        = optional(string, null) # the namespace fallbacks to var.namespace if not specified<br/>    create_namespace = optional(bool, true)   # whether create namespace if not exist<br/>    chart_version    = optional(string, "1.23.3")<br/>    release_name     = optional(string, "tempo")<br/>    service_account = optional(object({<br/>      name        = optional(string, "tempo")<br/>      annotations = optional(map(string), {})<br/>    }), {})<br/>    storage = optional(object({<br/>      backend = optional(string, "local")<br/>      backend_configuration = optional(map(any), {<br/>        local = { path = "/var/tempo/traces" },<br/>        wal   = { path = "/var/tempo/wal" }<br/>      })<br/>    }), {})<br/>    enable_service_monitor = optional(bool, true)<br/>    oidc_provider_arn      = optional(string, "")<br/><br/>    metrics_generator = optional(object({<br/>      enabled    = optional(bool, true)<br/>      remote_url = optional(string, null)<br/>    }), {})<br/><br/>    persistence = optional(object({<br/>      enabled       = optional(bool, true)<br/>      size          = optional(string, "20Gi")<br/>      storage_class = optional(string, "")<br/>    }), {})<br/>    extra_configs = optional(any, {}) # allows to pass extra/custom configs to tempo helm chart, this configs will deep-merged with all generated internal configs and can override the default set ones. All available options can be found in for the specified chart version here: https://artifacthub.io/packages/helm/grafana/tempo?modal=values<br/>  })</pre> | `{}` | no |
| <a name="input_victoria_metrics"></a> [victoria\_metrics](#input\_victoria\_metrics) | Values to deploy the VictoriaMetrics cluster and Operator-managed VMAgent, and wire the selected metrics collector | <pre>object({<br/>    enabled          = optional(bool, false)<br/>    namespace        = optional(string, null) # the namespace fallbacks to var.namespace if not specified<br/>    create_namespace = optional(bool, true)   # whether create namespace if not exist<br/>    chart_version    = optional(string, "0.31.0")<br/>    release_name     = optional(string, "victoria-metrics")<br/>    retention_period = optional(string, "30d")<br/>    vmstorage = optional(object({<br/>      replica_count = optional(number, 3)<br/>      storage_class = optional(string, "")<br/>      storage_size  = optional(string, "100Gi")<br/>      access_modes  = optional(list(string), ["ReadWriteOnce"])<br/>    }), {})<br/>    vminsert = optional(object({<br/>      replica_count = optional(number, 2)<br/>    }), {})<br/>    vmselect = optional(object({<br/>      replica_count = optional(number, 2)<br/>    }), {})<br/>    operator = optional(object({<br/>      use_existing  = optional(bool, false) # Use a compatible operator and CRDs managed outside this module.<br/>      enabled       = optional(bool, false)<br/>      chart_version = optional(string, "0.67.2")<br/>      release_name  = optional(string, "victoria-metrics-operator")<br/>      extra_configs = optional(any, {})<br/>    }), {})<br/>    agent = optional(object({<br/>      name                    = optional(string, "victoria-metrics-agent")<br/>      replica_count           = optional(number, 1)<br/>      kubelet_scrape_enabled  = optional(bool, true)<br/>      cadvisor_scrape_enabled = optional(bool, true)<br/>      resource_scrape_enabled = optional(bool, false)<br/>      kubernetes_component_scrapes = optional(object({<br/>        namespace            = optional(string, "kube-system")<br/>        api_server_namespace = optional(string, "default")<br/>        api_server           = optional(bool, false)<br/>        core_dns             = optional(bool, true)<br/>        kube_proxy           = optional(bool, true)<br/>        controller_manager   = optional(bool, false)<br/>        scheduler            = optional(bool, false)<br/>        etcd                 = optional(bool, true)<br/>        controller_manager_tls = optional(object({<br/>          ca_file              = optional(string, null)<br/>          server_name          = optional(string, null)<br/>          insecure_skip_verify = optional(bool, false)<br/>        }), null)<br/>        scheduler_tls = optional(object({<br/>          ca_file              = optional(string, null)<br/>          server_name          = optional(string, null)<br/>          insecure_skip_verify = optional(bool, false)<br/>        }), null)<br/>      }), {})<br/>      kube_state_metrics_max_scrape_size = optional(string, "32MiB") # Maximum response size for the generated kube-state-metrics scrape.<br/>      managed_service_scrapes = optional(object({<br/>        kube_state_metrics = optional(bool, true)<br/>        node_exporter      = optional(bool, true)<br/>        tempo              = optional(bool, true)<br/>        loki               = optional(bool, true)<br/>      }), {})<br/>      kubelet_metrics = optional(list(string), [<br/>        "container_cpu_.*",<br/>        "container_memory_.*",<br/>        "container_network_.*",<br/>        "pod_cpu_usage_seconds_total",<br/>        "pod_memory_working_set_bytes",<br/>        "kubelet_volume_stats.*",<br/>        "volume_operation_total_seconds.*",<br/>        "container_fs_.*",<br/>      ])<br/>      extra_scrape_configs = optional(any, [])<br/>      extra_configs        = optional(any, {})<br/>    }), {})<br/>    extra_configs = optional(any, {})<br/>  })</pre> | `{}` | no |


## Outputs

| Name | Description |
|------|-------------|
| <a name="output_alerts"></a> [alerts](#output\_alerts) | Information about created alert rule groups |
| <a name="output_all_folder_names"></a> [all\_folder\_names](#output\_all\_folder\_names) | All folder names and uids |
| <a name="output_application_dashboards"></a> [application\_dashboards](#output\_application\_dashboards) | application\_dashboard sub-module outputs |
| <a name="output_blocks_by_type"></a> [blocks\_by\_type](#output\_blocks\_by\_type) | n/a |
| <a name="output_folder_uids"></a> [folder\_uids](#output\_folder\_uids) | Map of folder names to folder UIDs for use by external modules |
| <a name="output_grafana"></a> [grafana](#output\_grafana) | grafana sub-module outputs |
| <a name="output_grafana_admin_password"></a> [grafana\_admin\_password](#output\_grafana\_admin\_password) | The admin password for Grafana |
| <a name="output_grafana_url"></a> [grafana\_url](#output\_grafana\_url) | The URL of the Grafana instance |
| <a name="output_kube_state_metrics"></a> [kube\_state\_metrics](#output\_kube\_state\_metrics) | kube-state-metrics sub-module outputs |
| <a name="output_loki"></a> [loki](#output\_loki) | loki sub-module outputs |
| <a name="output_metrics_collector"></a> [metrics\_collector](#output\_metrics\_collector) | The active metrics collector selected by metrics\_collector. |
| <a name="output_metrics_collector_status"></a> [metrics\_collector\_status](#output\_metrics\_collector\_status) | Resolved metrics collector installation and rendered scrape configuration status; scrape booleans do not report runtime target health. |
| <a name="output_node_exporter"></a> [node\_exporter](#output\_node\_exporter) | node-exporter sub-module outputs |
| <a name="output_prometheus"></a> [prometheus](#output\_prometheus) | prometheus sub-module outputs |
| <a name="output_service_alert_configs"></a> [service\_alert\_configs](#output\_service\_alert\_configs) | n/a |
| <a name="output_service_alert_defaults"></a> [service\_alert\_defaults](#output\_service\_alert\_defaults) | n/a |
| <a name="output_tempo"></a> [tempo](#output\_tempo) | tempo sub-module outputs |
| <a name="output_victoria_metrics"></a> [victoria\_metrics](#output\_victoria\_metrics) | VictoriaMetrics child-module outputs. |
| <a name="output_widget_alert_rules"></a> [widget\_alert\_rules](#output\_widget\_alert\_rules) | Information about created widget alert rules |
<!-- END_TF_DOCS -->
