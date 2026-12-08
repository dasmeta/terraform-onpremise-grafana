# Widget alerts

locals {
  widget_alert_rules = concat(
    flatten(values(module.block_sla_nginx_alerts).*.alert_rules),
    flatten(values(module.block_ingress_nginx_alerts).*.alert_rules),
    flatten(values(module.block_service_alerts).*.alert_rules),
    flatten(values(module.block_msk_alerts).*.alert_rules),
    flatten(values(module.block_kafka_observability_alerts).*.alert_rules),
    flatten(values(module.block_karpenter_alerts).*.alert_rules)
  )

  deep_merge_alert_configs = merge(
    { for index, item in try(local.blocks_by_type["sla"], []) : "${index}_sla" => provider::deepmerge::mergo(var.alerts, try(item.block.alerts, {})) },
    { for index, item in try(local.blocks_by_type["ingress"], []) : "${index}_ingress" => provider::deepmerge::mergo(var.alerts, try(item.block.alerts, {})) },
    { for index, item in try(local.blocks_by_type["service"], []) : "${index}_service" => provider::deepmerge::mergo(var.alerts, try(item.block.alerts, {})) },
    { for index, item in try(local.blocks_by_type["msk"], []) : "${index}_msk" => provider::deepmerge::mergo(var.alerts, try(item.block.alerts, {})) },
    { for index, item in try(local.blocks_by_type["kafka_observability"], []) : "${index}_kafka_observability" => provider::deepmerge::mergo(var.alerts, try(item.block.alerts, {})) },
    { for index, item in try(local.blocks_by_type["karpenter"], []) : "${index}_karpenter" => provider::deepmerge::mergo(var.alerts, try(item.block.alerts, {})) }
  )
}

module "widget_alerts" {
  source = "../alerts/modules/rules"

  folder_name = var.folder_name
  alert_rules = local.widget_alert_rules
  annotations = try(var.alerts.annotations, {})
  labels      = try(var.alerts.labels, {})
  folder_name_uids = length(var.folder_name_uids) > 0 ? var.folder_name_uids : (
    var.create_folder ? { (var.folder_name) = grafana_folder.this[0].uid } : {}
  )

  depends_on = [grafana_folder.this]
}

module "block_sla_nginx_alerts" {
  source = "./modules/alerts/block-sla-nginx"

  for_each = { for index, item in try(local.blocks_by_type["sla"], []) : index => item if(try(merge(var.alerts, try(item.block.alerts, {})).enabled, true) && try(item.block.sla_ingress_type, null) == "nginx") }

  defaults   = try(local.deep_merge_alert_configs["${each.key}_sla"].defaults, {})
  alerts     = try(local.deep_merge_alert_configs["${each.key}_sla"], {})
  datasource = try(each.value.block.datasource_uid, var.data_source.uid)
}

module "block_ingress_nginx_alerts" {
  source = "./modules/alerts/block-ingress-nginx"

  for_each = { for index, item in try(local.blocks_by_type["ingress"], []) : index => item if try(merge(var.alerts, try(item.block.alerts, {})).enabled, true) }

  name       = try(local.deep_merge_alert_configs["${each.key}_ingress"].name, "controller")
  namespace  = try(local.deep_merge_alert_configs["${each.key}_ingress"].namespace, "ingress-nginx")
  defaults   = try(local.deep_merge_alert_configs["${each.key}_ingress"].defaults, {})
  alerts     = try(local.deep_merge_alert_configs["${each.key}_ingress"], {})
  datasource = try(each.value.block.datasource_uid, var.data_source.uid)
}

module "block_service_alerts" {
  source = "./modules/alerts/block-service"

  for_each = { for index, item in flatten([
    for service_index, service in try(local.blocks_by_type["service"], []) : [
      for namespace in distinct(concat(
        try(service.block.namespace, null) == null || startswith(try(service.block.namespace, ""), "$") ? [] : [service.block.namespace],
        try(service.block.alerts.namespaces, [])
      )) : merge(service, { namespace = namespace, service_index = service_index })
    ]]) : index => item if try(merge(var.alerts, try(item.block.alerts, {})).enabled, true)
  }

  name      = each.value.block.name
  namespace = each.value.namespace
  defaults = provider::deepmerge::mergo(
    try(local.deep_merge_alert_configs["${each.value.service_index}_service"].defaults, {}),
    { labels = { (try(local.deep_merge_alert_configs["${each.value.service_index}_service"].map_namespace_to_env_label, true) == true ? "env" : "namespace") = each.value.namespace } },
    # block level workload_name(used also by dashboard widgets) is the default for alerts, alerts.defaults.workload_name still overrides it
    { for key, value in { workload_name = try(each.value.block.workload_name, null) } : key => value if value != null && try(local.deep_merge_alert_configs["${each.value.service_index}_service"].defaults.workload_name, null) == null }
  )
  alerts                       = try(local.deep_merge_alert_configs["${each.value.service_index}_service"], {})
  datasource                   = try(each.value.block.datasource_uid, var.data_source.uid)
  legacy_service_block_queries = local.legacy_service_block_queries
}

module "block_msk_alerts" {
  source = "./modules/alerts/block-msk"

  for_each = { for index, item in try(local.blocks_by_type["msk"], []) : index => item if try(item.block.alerts.enabled, false) }

  cluster_names   = try(each.value.block.cluster_names, [])
  consumer_groups = try(each.value.block.consumer_groups, [])
  topics          = try(each.value.block.topics, [])
  lag_threshold   = try(each.value.block.lag_threshold, 10000)
  region          = try(each.value.block.region, local.widget_default_values.cloudwatch.region)
  defaults        = try(local.deep_merge_alert_configs["${each.key}_msk"].defaults, {})
  alerts          = try(local.deep_merge_alert_configs["${each.key}_msk"], {})
  datasource      = try(each.value.block.datasource_uid, local.widget_default_values.cloudwatch.datasource_uid)
}

module "block_kafka_observability_alerts" {
  source = "./modules/alerts/block-kafka-observability"

  for_each = { for index, item in try(local.blocks_by_type["kafka_observability"], []) : index => item if try(item.block.alerts.enabled, false) }

  namespace               = each.value.block.namespace
  extra_filters           = try(each.value.block.extra_filters, "")
  exporter_scrape_filters = try(each.value.block.exporter_scrape_filters, try(each.value.block.extra_filters, ""))
  cluster_label           = try(each.value.block.cluster_label, "")
  cluster                 = try(each.value.block.cluster, "")
  stopped_connectors      = try(each.value.block.stopped_connectors, [])
  pending_period          = try(each.value.block.pending_period, "5m")
  failed_state            = try(each.value.block.failed_state, "failed")
  dashboard_url           = try(each.value.block.dashboard_url, "")
  runbook_url             = try(each.value.block.runbook_url, "")
  defaults                = try(local.deep_merge_alert_configs["${each.key}_kafka_observability"].defaults, {})
  alerts                  = try(local.deep_merge_alert_configs["${each.key}_kafka_observability"], {})
  datasource              = try(each.value.block.datasource_uid, var.data_source.uid)
}

module "block_karpenter_alerts" {
  source = "./modules/alerts/block-karpenter"

  for_each = { for index, item in try(local.blocks_by_type["karpenter"], []) : index => item if try(merge(var.alerts, try(item.block.alerts, {})).enabled, true) }

  namespace     = try(each.value.block.namespace, "karpenter")
  extra_filters = try(each.value.block.extra_filters, "")
  defaults      = try(local.deep_merge_alert_configs["${each.key}_karpenter"].defaults, {})
  alerts        = try(local.deep_merge_alert_configs["${each.key}_karpenter"], {})
  datasource    = try(each.value.block.datasource_uid, var.data_source.uid)
}
