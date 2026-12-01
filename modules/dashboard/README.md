# Module to create Grafana dashboard from json/hcl
## Preserve an existing dashboard query contract

The default uses working-set memory for OOM-risk visibility and rollout-aware pod selectors. To keep the v1.28.2 expressions for one existing dashboard during an upgrade, set the dashboard defaults below:

```yaml
defaults:
  query_compatibility:
    legacy_dashboard_queries: true
    legacy_service_block_queries: true
```

Both settings default to `false` and are for upgrades only, not new dashboards. `legacy_dashboard_queries` affects only the nine migrated dashboard widget types: container memory, ingress memory, pod memory, container network, network traffic, network errors, replicas, pod CPU, and pod restarts. `legacy_service_block_queries` is independent and affects only `block/service`: it reproduces the v1.28.0 service-block query contract, including its generic phase selector, strict restarts selector, service phase-alert selector, and memory-alert metric. It will be removed in a future major release after consumers migrate to the modern query contract.

## Yaml example
```
source: dasmeta/grafana/onpremise//modules/dashboard
version: x.y.z
variables:
  name: test-dashboard
  data_source:
    uid: "0000"
  rows:
    - type : block/sla
    - type : "block/ingress"
    - type : "block/service"
      name : "service-name-1"
      host : "example.com"
    - type : "block/service",
      name : "service-name-2"
    -
      - type : "text/title",
        text : "End"
```

## HCL example
```
module "this" {
  source  = "dasmeta/grafana/onpremise//modules/dashboard"
  version = "x.y.z"

  name        = "test-dashboard-with-blocks"
  data_source = {
    uid: "0000"
  }

  rows = [
    { "type" : "block/sla" },
    { type : "block/ingress" },
    { type : "block/service", name : "service-name-1", namespace: "dev", host : "example.com" },
    { type : "block/service", name : "service-name-2", namespace: "dev" },
    { type : text/title, text: "End"}
  ]
}
```

## Optional Kafka monitoring (MSK CloudWatch + Connect status exporter)

Two additive row types, both off until added. Use DEFAULT CloudWatch MSK metrics and `kafka-connect-status-exporter` through VictoriaMetrics.

```hcl
module "this" {
  source  = "dasmeta/grafana/onpremise//modules/dashboard"
  version = "x.y.z"

  name        = "kafka"
  data_source = { uid = "victoriametrics", type = "prometheus" }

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
}
```

See `modules/dashboard/tests/kafka-observability/` and `docs/DMVP-10603-kafka-observability.md`.

## Karpenter monitoring (block/service + block/karpenter)

`block/karpenter` works with any karpenter cloud provider and with any kubernetes cluster, it only needs karpenter
metrics to be scraped. The `block/service` row covers the controller pod health with the standard service widgets
and alerts, the `block/karpenter` row covers nodes, drift, disruption, capacity, cloud provider errors and controller
errors. Alerts of both blocks are created automatically.

```hcl
rows = [
  {
    type          = "block/service"
    name          = "controller" # karpenter container name, used by cpu/memory/restarts widgets and alerts
    workload_name = "karpenter"  # karpenter deployment name, used by replicas/network/logs widgets and replicas alerts
    namespace     = "karpenter"
    alerts        = { cpu = { enabled = false } } # karpenter chart sets no cpu limit by default, so cpu alert has nothing to compare with
  },
  {
    type          = "block/karpenter"
    namespace     = "karpenter" # the `namespace` label of karpenter metrics, set "" to not filter by namespace
    extra_filters = ""          # extra PromQL matchers for every query, for example `cluster="prod"`
    columns       = 3           # widgets per line
    # widget groups: nodes, drift, disruption, capacity, cloud_provider, controller (on by default) and
    # interruption (off by default, only providers with an interruption queue such as AWS SQS expose its metrics)
    widgets = { interruption = true }
    alerts = {
      # each alert has its own enabled/pending_period/labels/annotations and alert specific thresholds
      node_drift_stuck         = { threshold_hours = 24 } # node stays in drifted state for more than a day
      pods_pending             = { threshold_minutes = 15 }
      nodepool_limit           = { threshold_percent = 90 }
      interruption_not_handled = { enabled = true } # opt-in, same reason as the interruption widgets
      disruption_rate          = { enabled = true, threshold = 20, interval = "1h" } # opt-in, the right value depends on cluster size
    }
  }
]
```

Karpenter alerts treat "no data" as OK: their queries return nothing when there is no problem (no drifted
nodes, no pending pods) or when the cluster does not run karpenter. `block/service` keeps its own defaults.
See `modules/alerts/block-karpenter/variables.tf` for all alert options.

## How add new widget
1. create module in modules/widgets (copy from one)
2. implement data loading as required
3. add new widget tf module in widget-{widget-group-name | single}.tf file
4. add new widget line in widget_result local

## How add new block
1. create module in modules/blocks (copy from one)
2. implement data loading as required
3. add new block tf module in widget-blocks.tf
4. add new block line in blocks_results local
<!-- BEGINNING OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | ~> 1.3 |
| <a name="requirement_deepmerge"></a> [deepmerge](#requirement\_deepmerge) | ~> 1.1 |
| <a name="requirement_grafana"></a> [grafana](#requirement\_grafana) | ~> 4.0 |
| <a name="requirement_random"></a> [random](#requirement\_random) | ~> 3.6 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_grafana"></a> [grafana](#provider\_grafana) | ~> 4.0 |
| <a name="provider_random"></a> [random](#provider\_random) | ~> 3.6 |

## Modules

| Name | Source | Version |
|------|--------|---------|
| <a name="module_alb_ingress_connections_widget"></a> [alb\_ingress\_connections\_widget](#module\_alb\_ingress\_connections\_widget) | ./modules/widgets/alb_ingress/connections | n/a |
| <a name="module_alb_ingress_request_count_widget"></a> [alb\_ingress\_request\_count\_widget](#module\_alb\_ingress\_request\_count\_widget) | ./modules/widgets/alb_ingress/request_count | n/a |
| <a name="module_alb_ingress_target_http_response_widget"></a> [alb\_ingress\_target\_http\_response\_widget](#module\_alb\_ingress\_target\_http\_response\_widget) | ./modules/widgets/alb_ingress/target_http_response | n/a |
| <a name="module_alb_ingress_target_response_time_widget"></a> [alb\_ingress\_target\_response\_time\_widget](#module\_alb\_ingress\_target\_response\_time\_widget) | ./modules/widgets/alb_ingress/target_response_time | n/a |
| <a name="module_block_alb_ingress"></a> [block\_alb\_ingress](#module\_block\_alb\_ingress) | ./modules/blocks/alb_ingress | n/a |
| <a name="module_block_aws_ses"></a> [block\_aws\_ses](#module\_block\_aws\_ses) | ./modules/blocks/aws/ses | n/a |
| <a name="module_block_cloudwatch"></a> [block\_cloudwatch](#module\_block\_cloudwatch) | ./modules/blocks/cloudwatch | n/a |
| <a name="module_block_elasticache_redis"></a> [block\_elasticache\_redis](#module\_block\_elasticache\_redis) | ./modules/blocks/elasticache_redis | n/a |
| <a name="module_block_ingress"></a> [block\_ingress](#module\_block\_ingress) | ./modules/blocks/ingress | n/a |
| <a name="module_block_ingress_nginx_alerts"></a> [block\_ingress\_nginx\_alerts](#module\_block\_ingress\_nginx\_alerts) | ./modules/alerts/block-ingress-nginx | n/a |
| <a name="module_block_kafka_observability"></a> [block\_kafka\_observability](#module\_block\_kafka\_observability) | ./modules/blocks/kafka_observability | n/a |
| <a name="module_block_kafka_observability_alerts"></a> [block\_kafka\_observability\_alerts](#module\_block\_kafka\_observability\_alerts) | ./modules/alerts/block-kafka-observability | n/a |
| <a name="module_block_karpenter"></a> [block\_karpenter](#module\_block\_karpenter) | ./modules/blocks/karpenter | n/a |
| <a name="module_block_karpenter_alerts"></a> [block\_karpenter\_alerts](#module\_block\_karpenter\_alerts) | ./modules/alerts/block-karpenter | n/a |
| <a name="module_block_msk"></a> [block\_msk](#module\_block\_msk) | ./modules/blocks/msk | n/a |
| <a name="module_block_msk_alerts"></a> [block\_msk\_alerts](#module\_block\_msk\_alerts) | ./modules/alerts/block-msk | n/a |
| <a name="module_block_rds"></a> [block\_rds](#module\_block\_rds) | ./modules/blocks/rds | n/a |
| <a name="module_block_redis"></a> [block\_redis](#module\_block\_redis) | ./modules/blocks/redis | n/a |
| <a name="module_block_service"></a> [block\_service](#module\_block\_service) | ./modules/blocks/service | n/a |
| <a name="module_block_service_alerts"></a> [block\_service\_alerts](#module\_block\_service\_alerts) | ./modules/alerts/block-service | n/a |
| <a name="module_block_sla"></a> [block\_sla](#module\_block\_sla) | ./modules/blocks/sla | n/a |
| <a name="module_block_sla_nginx_alerts"></a> [block\_sla\_nginx\_alerts](#module\_block\_sla\_nginx\_alerts) | ./modules/alerts/block-sla-nginx | n/a |
| <a name="module_container_cpu_widget"></a> [container\_cpu\_widget](#module\_container\_cpu\_widget) | ./modules/widgets/container/cpu | n/a |
| <a name="module_container_memory_widget"></a> [container\_memory\_widget](#module\_container\_memory\_widget) | ./modules/widgets/container/memory | n/a |
| <a name="module_container_network_error_widget"></a> [container\_network\_error\_widget](#module\_container\_network\_error\_widget) | ./modules/widgets/container/network-error | n/a |
| <a name="module_container_network_traffic_widget"></a> [container\_network\_traffic\_widget](#module\_container\_network\_traffic\_widget) | ./modules/widgets/container/network-traffic | n/a |
| <a name="module_container_network_widget"></a> [container\_network\_widget](#module\_container\_network\_widget) | ./modules/widgets/container/network | n/a |
| <a name="module_container_replicas_widget"></a> [container\_replicas\_widget](#module\_container\_replicas\_widget) | ./modules/widgets/container/replicas | n/a |
| <a name="module_container_request_count_widget"></a> [container\_request\_count\_widget](#module\_container\_request\_count\_widget) | ./modules/widgets/container/request-count | n/a |
| <a name="module_container_response_time_widget"></a> [container\_response\_time\_widget](#module\_container\_response\_time\_widget) | ./modules/widgets/container/response-time | n/a |
| <a name="module_container_restarts_widget"></a> [container\_restarts\_widget](#module\_container\_restarts\_widget) | ./modules/widgets/container/restarts | n/a |
| <a name="module_container_volume_capacity_widget"></a> [container\_volume\_capacity\_widget](#module\_container\_volume\_capacity\_widget) | ./modules/widgets/container/volume-capacity | n/a |
| <a name="module_container_volume_iops_widget"></a> [container\_volume\_iops\_widget](#module\_container\_volume\_iops\_widget) | ./modules/widgets/container/volume-iops | n/a |
| <a name="module_container_volume_throughput_widget"></a> [container\_volume\_throughput\_widget](#module\_container\_volume\_throughput\_widget) | ./modules/widgets/container/volume-throughput | n/a |
| <a name="module_deployment_error_logs_widget"></a> [deployment\_error\_logs\_widget](#module\_deployment\_error\_logs\_widget) | ./modules/widgets/loki/error-logs | n/a |
| <a name="module_deployment_latest_logs_widget"></a> [deployment\_latest\_logs\_widget](#module\_deployment\_latest\_logs\_widget) | ./modules/widgets/loki/latest-logs | n/a |
| <a name="module_deployment_logs_size_widget"></a> [deployment\_logs\_size\_widget](#module\_deployment\_logs\_size\_widget) | ./modules/widgets/loki/logs-size | n/a |
| <a name="module_deployment_replicas_widget"></a> [deployment\_replicas\_widget](#module\_deployment\_replicas\_widget) | ./modules/widgets/deployment/replicas | n/a |
| <a name="module_deployment_warn_logs_widget"></a> [deployment\_warn\_logs\_widget](#module\_deployment\_warn\_logs\_widget) | ./modules/widgets/loki/warn-logs | n/a |
| <a name="module_elasticache_redis_capacity_widget"></a> [elasticache\_redis\_capacity\_widget](#module\_elasticache\_redis\_capacity\_widget) | ./modules/widgets/elasticache_redis/capacity | n/a |
| <a name="module_elasticache_redis_connections_widget"></a> [elasticache\_redis\_connections\_widget](#module\_elasticache\_redis\_connections\_widget) | ./modules/widgets/elasticache_redis/connections | n/a |
| <a name="module_elasticache_redis_cpu_widget"></a> [elasticache\_redis\_cpu\_widget](#module\_elasticache\_redis\_cpu\_widget) | ./modules/widgets/elasticache_redis/cpu | n/a |
| <a name="module_elasticache_redis_hit_rate_widget"></a> [elasticache\_redis\_hit\_rate\_widget](#module\_elasticache\_redis\_hit\_rate\_widget) | ./modules/widgets/elasticache_redis/hit_rate | n/a |
| <a name="module_elasticache_redis_latency_widget"></a> [elasticache\_redis\_latency\_widget](#module\_elasticache\_redis\_latency\_widget) | ./modules/widgets/elasticache_redis/latency | n/a |
| <a name="module_elasticache_redis_memory_widget"></a> [elasticache\_redis\_memory\_widget](#module\_elasticache\_redis\_memory\_widget) | ./modules/widgets/elasticache_redis/memory | n/a |
| <a name="module_elasticache_redis_new_connections_widget"></a> [elasticache\_redis\_new\_connections\_widget](#module\_elasticache\_redis\_new\_connections\_widget) | ./modules/widgets/elasticache_redis/new_connections | n/a |
| <a name="module_elasticache_redis_reads_widget"></a> [elasticache\_redis\_reads\_widget](#module\_elasticache\_redis\_reads\_widget) | ./modules/widgets/elasticache_redis/reads | n/a |
| <a name="module_elasticache_redis_writes_widget"></a> [elasticache\_redis\_writes\_widget](#module\_elasticache\_redis\_writes\_widget) | ./modules/widgets/elasticache_redis/writes | n/a |
| <a name="module_ingress_connections_widget"></a> [ingress\_connections\_widget](#module\_ingress\_connections\_widget) | ./modules/widgets/ingress/connections | n/a |
| <a name="module_ingress_cpu_widget"></a> [ingress\_cpu\_widget](#module\_ingress\_cpu\_widget) | ./modules/widgets/ingress/cpu | n/a |
| <a name="module_ingress_latency_widget"></a> [ingress\_latency\_widget](#module\_ingress\_latency\_widget) | ./modules/widgets/ingress/latency | n/a |
| <a name="module_ingress_memory_widget"></a> [ingress\_memory\_widget](#module\_ingress\_memory\_widget) | ./modules/widgets/ingress/memory | n/a |
| <a name="module_ingress_request_count_widget"></a> [ingress\_request\_count\_widget](#module\_ingress\_request\_count\_widget) | ./modules/widgets/ingress/request-count | n/a |
| <a name="module_ingress_request_rate_widget"></a> [ingress\_request\_rate\_widget](#module\_ingress\_request\_rate\_widget) | ./modules/widgets/ingress/request-rate | n/a |
| <a name="module_instance_cpu_widget"></a> [instance\_cpu\_widget](#module\_instance\_cpu\_widget) | ./modules/widgets/cloudwatch/instance_cpu | n/a |
| <a name="module_instance_disk_widget"></a> [instance\_disk\_widget](#module\_instance\_disk\_widget) | ./modules/widgets/cloudwatch/instance_disk | n/a |
| <a name="module_instance_network_widget"></a> [instance\_network\_widget](#module\_instance\_network\_widget) | ./modules/widgets/cloudwatch/instance_network | n/a |
| <a name="module_kafka_connect_rest_up_widget"></a> [kafka\_connect\_rest\_up\_widget](#module\_kafka\_connect\_rest\_up\_widget) | ./modules/widgets/kafka/connect_rest_up | n/a |
| <a name="module_kafka_connect_totals_widget"></a> [kafka\_connect\_totals\_widget](#module\_kafka\_connect\_totals\_widget) | ./modules/widgets/kafka/connect_totals | n/a |
| <a name="module_kafka_connector_state_widget"></a> [kafka\_connector\_state\_widget](#module\_kafka\_connector\_state\_widget) | ./modules/widgets/kafka/connector_state | n/a |
| <a name="module_kafka_exporter_health_widget"></a> [kafka\_exporter\_health\_widget](#module\_kafka\_exporter\_health\_widget) | ./modules/widgets/kafka/exporter_health | n/a |
| <a name="module_kafka_task_state_widget"></a> [kafka\_task\_state\_widget](#module\_kafka\_task\_state\_widget) | ./modules/widgets/kafka/task_state | n/a |
| <a name="module_karpenter_widget"></a> [karpenter\_widget](#module\_karpenter\_widget) | ./modules/widgets/karpenter | n/a |
| <a name="module_logs_count_widget"></a> [logs\_count\_widget](#module\_logs\_count\_widget) | ./modules/widgets/loki/count | n/a |
| <a name="module_logs_error_rate_widget"></a> [logs\_error\_rate\_widget](#module\_logs\_error\_rate\_widget) | ./modules/widgets/loki/error-rate | n/a |
| <a name="module_logs_warning_rate_widget"></a> [logs\_warning\_rate\_widget](#module\_logs\_warning\_rate\_widget) | ./modules/widgets/loki/warning-rate | n/a |
| <a name="module_msk_consumer_lag_widget"></a> [msk\_consumer\_lag\_widget](#module\_msk\_consumer\_lag\_widget) | ./modules/widgets/msk/consumer_lag | n/a |
| <a name="module_msk_cpu_widget"></a> [msk\_cpu\_widget](#module\_msk\_cpu\_widget) | ./modules/widgets/msk/cpu | n/a |
| <a name="module_msk_disk_widget"></a> [msk\_disk\_widget](#module\_msk\_disk\_widget) | ./modules/widgets/msk/disk | n/a |
| <a name="module_msk_memory_widget"></a> [msk\_memory\_widget](#module\_msk\_memory\_widget) | ./modules/widgets/msk/memory | n/a |
| <a name="module_msk_offline_partitions_widget"></a> [msk\_offline\_partitions\_widget](#module\_msk\_offline\_partitions\_widget) | ./modules/widgets/msk/offline_partitions | n/a |
| <a name="module_msk_partitions_widget"></a> [msk\_partitions\_widget](#module\_msk\_partitions\_widget) | ./modules/widgets/msk/partitions | n/a |
| <a name="module_msk_throughput_in_widget"></a> [msk\_throughput\_in\_widget](#module\_msk\_throughput\_in\_widget) | ./modules/widgets/msk/throughput_in | n/a |
| <a name="module_msk_throughput_out_widget"></a> [msk\_throughput\_out\_widget](#module\_msk\_throughput\_out\_widget) | ./modules/widgets/msk/throughput_out | n/a |
| <a name="module_msk_under_replicated_widget"></a> [msk\_under\_replicated\_widget](#module\_msk\_under\_replicated\_widget) | ./modules/widgets/msk/under_replicated | n/a |
| <a name="module_pod_cpu_widget"></a> [pod\_cpu\_widget](#module\_pod\_cpu\_widget) | ./modules/widgets/pod/cpu | n/a |
| <a name="module_pod_memory_widget"></a> [pod\_memory\_widget](#module\_pod\_memory\_widget) | ./modules/widgets/pod/memory | n/a |
| <a name="module_pod_restarts_widget"></a> [pod\_restarts\_widget](#module\_pod\_restarts\_widget) | ./modules/widgets/pod/restarts | n/a |
| <a name="module_rds_connections_widget"></a> [rds\_connections\_widget](#module\_rds\_connections\_widget) | ./modules/widgets/rds/connections | n/a |
| <a name="module_rds_cpu_widget"></a> [rds\_cpu\_widget](#module\_rds\_cpu\_widget) | ./modules/widgets/rds/cpu | n/a |
| <a name="module_rds_memory_widget"></a> [rds\_memory\_widget](#module\_rds\_memory\_widget) | ./modules/widgets/rds/memory | n/a |
| <a name="module_rds_network_widget"></a> [rds\_network\_widget](#module\_rds\_network\_widget) | ./modules/widgets/rds/network | n/a |
| <a name="module_rds_read_iops_widget"></a> [rds\_read\_iops\_widget](#module\_rds\_read\_iops\_widget) | ./modules/widgets/rds/read_iops | n/a |
| <a name="module_rds_read_latency_widget"></a> [rds\_read\_latency\_widget](#module\_rds\_read\_latency\_widget) | ./modules/widgets/rds/read_latency | n/a |
| <a name="module_rds_write_latency_widget"></a> [rds\_write\_latency\_widget](#module\_rds\_write\_latency\_widget) | ./modules/widgets/rds/write_latency | n/a |
| <a name="module_redis_clients_widget"></a> [redis\_clients\_widget](#module\_redis\_clients\_widget) | ./modules/widgets/redis/clients | n/a |
| <a name="module_redis_connections_widget"></a> [redis\_connections\_widget](#module\_redis\_connections\_widget) | ./modules/widgets/redis/connections | n/a |
| <a name="module_redis_cpu_widget"></a> [redis\_cpu\_widget](#module\_redis\_cpu\_widget) | ./modules/widgets/redis/cpu | n/a |
| <a name="module_redis_errors_widget"></a> [redis\_errors\_widget](#module\_redis\_errors\_widget) | ./modules/widgets/redis/errors | n/a |
| <a name="module_redis_expired_evicted_keys_widget"></a> [redis\_expired\_evicted\_keys\_widget](#module\_redis\_expired\_evicted\_keys\_widget) | ./modules/widgets/redis/expired-evicted-keys | n/a |
| <a name="module_redis_expiring_notexpiring_keys_widget"></a> [redis\_expiring\_notexpiring\_keys\_widget](#module\_redis\_expiring\_notexpiring\_keys\_widget) | ./modules/widgets/redis/expiring-notexpiring-keys | n/a |
| <a name="module_redis_hits_misses_widget"></a> [redis\_hits\_misses\_widget](#module\_redis\_hits\_misses\_widget) | ./modules/widgets/redis/hits-misses | n/a |
| <a name="module_redis_keys_widget"></a> [redis\_keys\_widget](#module\_redis\_keys\_widget) | ./modules/widgets/redis/keys | n/a |
| <a name="module_redis_latency_widget"></a> [redis\_latency\_widget](#module\_redis\_latency\_widget) | ./modules/widgets/redis/latency | n/a |
| <a name="module_redis_max_uptime_widget"></a> [redis\_max\_uptime\_widget](#module\_redis\_max\_uptime\_widget) | ./modules/widgets/redis/max-uptime | n/a |
| <a name="module_redis_memory_widget"></a> [redis\_memory\_widget](#module\_redis\_memory\_widget) | ./modules/widgets/redis/memory | n/a |
| <a name="module_redis_network_widget"></a> [redis\_network\_widget](#module\_redis\_network\_widget) | ./modules/widgets/redis/network | n/a |
| <a name="module_redis_replicas_widget"></a> [redis\_replicas\_widget](#module\_redis\_replicas\_widget) | ./modules/widgets/redis/replicas | n/a |
| <a name="module_redis_restarts_widget"></a> [redis\_restarts\_widget](#module\_redis\_restarts\_widget) | ./modules/widgets/redis/restarts | n/a |
| <a name="module_redis_total_commands_widget"></a> [redis\_total\_commands\_widget](#module\_redis\_total\_commands\_widget) | ./modules/widgets/redis/total-commands | n/a |
| <a name="module_redis_total_memory_widget"></a> [redis\_total\_memory\_widget](#module\_redis\_total\_memory\_widget) | ./modules/widgets/redis/total-memory | n/a |
| <a name="module_ses_bounce_rate_widget"></a> [ses\_bounce\_rate\_widget](#module\_ses\_bounce\_rate\_widget) | ./modules/widgets/aws/ses/bounce-rate | n/a |
| <a name="module_ses_bounce_reject_widget"></a> [ses\_bounce\_reject\_widget](#module\_ses\_bounce\_reject\_widget) | ./modules/widgets/aws/ses/bounce-reject | n/a |
| <a name="module_ses_bounces_timeseries_widget"></a> [ses\_bounces\_timeseries\_widget](#module\_ses\_bounces\_timeseries\_widget) | ./modules/widgets/aws/ses/bounces-timeseries | n/a |
| <a name="module_ses_complaint_rate_widget"></a> [ses\_complaint\_rate\_widget](#module\_ses\_complaint\_rate\_widget) | ./modules/widgets/aws/ses/complaint-rate | n/a |
| <a name="module_ses_send_delivery_widget"></a> [ses\_send\_delivery\_widget](#module\_ses\_send\_delivery\_widget) | ./modules/widgets/aws/ses/send-delivery | n/a |
| <a name="module_ses_sending_quota_widget"></a> [ses\_sending\_quota\_widget](#module\_ses\_sending\_quota\_widget) | ./modules/widgets/aws/ses/sending-quota | n/a |
| <a name="module_ses_sending_rate_widget"></a> [ses\_sending\_rate\_widget](#module\_ses\_sending\_rate\_widget) | ./modules/widgets/aws/ses/sending-rate | n/a |
| <a name="module_text_title"></a> [text\_title](#module\_text\_title) | ./modules/widgets/text/title | n/a |
| <a name="module_text_title_with_collapse"></a> [text\_title\_with\_collapse](#module\_text\_title\_with\_collapse) | ./modules/widgets/text/title-with-collapse | n/a |
| <a name="module_text_title_with_link"></a> [text\_title\_with\_link](#module\_text\_title\_with\_link) | ./modules/widgets/text/title-with-link | n/a |
| <a name="module_widget_alerts"></a> [widget\_alerts](#module\_widget\_alerts) | ../alerts/modules/rules | n/a |
| <a name="module_widget_custom"></a> [widget\_custom](#module\_widget\_custom) | ./modules/widgets/custom | n/a |
| <a name="module_widget_sla_slo_sli_alb_availability"></a> [widget\_sla\_slo\_sli\_alb\_availability](#module\_widget\_sla\_slo\_sli\_alb\_availability) | ./modules/widgets/sla-slo-sli/alb_availability | n/a |
| <a name="module_widget_sla_slo_sli_alb_latency"></a> [widget\_sla\_slo\_sli\_alb\_latency](#module\_widget\_sla\_slo\_sli\_alb\_latency) | ./modules/widgets/sla-slo-sli/alb_latency | n/a |
| <a name="module_widget_sla_slo_sli_nginx_availability"></a> [widget\_sla\_slo\_sli\_nginx\_availability](#module\_widget\_sla\_slo\_sli\_nginx\_availability) | ./modules/widgets/sla-slo-sli/nginx_availability | n/a |
| <a name="module_widget_sla_slo_sli_nginx_latency"></a> [widget\_sla\_slo\_sli\_nginx\_latency](#module\_widget\_sla\_slo\_sli\_nginx\_latency) | ./modules/widgets/sla-slo-sli/nginx_latency | n/a |

## Resources

| Name | Type |
|------|------|
| [grafana_dashboard.metrics](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/dashboard) | resource |
| [grafana_folder.this](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/folder) | resource |
| [random_string.grafana_dashboard_id](https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/string) | resource |
| [grafana_folder.this](https://registry.terraform.io/providers/grafana/grafana/latest/docs/data-sources/folder) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_alerts"></a> [alerts](#input\_alerts) | Allows to configure globally dashboard block/(sla\|ingress\|service\|msk\|kafka\_observability\|karpenter) blocks/widgets related alerts. For `block/service` alerts, `map_namespace_to_env_label` (default true) maps each alert namespace to `labels.env`; set false to map it to `labels.namespace`. `block/karpenter` alerts are on by default like `block/service`. `block/msk` and `block/kafka_observability` still require `alerts.enabled = true` on the row; dashboard-level `alerts.enabled` does not turn those rows on. | `any` | `{}` | no |
| <a name="input_create_folder"></a> [create\_folder](#input\_create\_folder) | If true, create folder in this module. If false, use existing folder. | `bool` | `false` | no |
| <a name="input_data_source"></a> [data\_source](#input\_data\_source) | The grafana dashboard global/default datasource, will be used in widget items if they have no their custom ones | <pre>object({<br/>    uid  = optional(string, null)<br/>    type = optional(string, "prometheus")<br/>  })</pre> | `{}` | no |
| <a name="input_defaults"></a> [defaults](#input\_defaults) | Default values to be supplied to all modules. Set query\_compatibility.legacy\_dashboard\_queries or query\_compatibility.legacy\_service\_block\_queries to true only while upgrading an existing dashboard; legacy\_service\_block\_queries reproduces the v1.28.0 block/service query contract. Both settings will be removed in a future major release. | `any` | `{}` | no |
| <a name="input_folder_name"></a> [folder\_name](#input\_folder\_name) | The folder name to place grafana dashboard | `string` | `"application-dashboard"` | no |
| <a name="input_folder_name_uids"></a> [folder\_name\_uids](#input\_folder\_name\_uids) | Map of folder names to folder UIDs. If provided, will be used instead of data sources | `map(string)` | `{}` | no |
| <a name="input_loki_datasource_uid"></a> [loki\_datasource\_uid](#input\_loki\_datasource\_uid) | The default datasource uid for the logs widgets | `string` | `"loki"` | no |
| <a name="input_name"></a> [name](#input\_name) | Dashboard name. Should not contain spaces and special chars. | `string` | n/a | yes |
| <a name="input_rows"></a> [rows](#input\_rows) | List of widgets to be inserted into the dashboard. See ./modules/widgets folder to see list of available widgets. | `any` | n/a | yes |
| <a name="input_time_range_hours"></a> [time\_range\_hours](#input\_time\_range\_hours) | Dashboard time range in hours (e.g. 6, 12, 18, 24). Converts to now-{N}h. Set when creating the module. | `number` | `6` | no |
| <a name="input_variables"></a> [variables](#input\_variables) | Allows to define variables to be used in dashboard | <pre>list(object({<br/>    name             = string<br/>    type             = optional(string, "custom")<br/>    hide             = optional(number, 0)<br/>    includeAll       = optional(bool, false)<br/>    multi            = optional(bool, false)<br/>    query            = optional(string, "")<br/>    queryValue       = optional(string, "")<br/>    skipUrlSync      = optional(bool, false)<br/>    allowCustomValue = optional(bool, false)<br/>    options = optional(list(object({<br/>      selected = optional(bool, false)<br/>      value    = string<br/>      text     = optional(string, null)<br/>    })), [])<br/>    }<br/>  ))</pre> | `[]` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_blocks_by_type"></a> [blocks\_by\_type](#output\_blocks\_by\_type) | n/a |
| <a name="output_blocks_results"></a> [blocks\_results](#output\_blocks\_results) | n/a |
| <a name="output_rows"></a> [rows](#output\_rows) | n/a |
| <a name="output_widget_alert_rules"></a> [widget\_alert\_rules](#output\_widget\_alert\_rules) | n/a |
| <a name="output_widget_result"></a> [widget\_result](#output\_widget\_result) | n/a |
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
