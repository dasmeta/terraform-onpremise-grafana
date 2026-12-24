mock_provider "helm" {}
mock_provider "grafana" {}

run "retained_prometheus_keeps_history_and_disables_collection" {
  command = plan

  module {
    source = "../../modules/prometheus"
  }

  variables {
    collector_enabled = false
    retain_server     = true
    configs = {
      storage_size        = "400Gi"
      enable_alertmanager = true
    }
    extra_configs = {
      prometheus = {
        enabled = false
        prometheusSpec = {
          additionalScrapeConfigs             = [{ job_name = "legacy" }]
          remoteWrite                         = [{ url = "https://remote.example/api/v1/write" }]
          enableRemoteWriteReceiver           = true
          additionalAlertRelabelConfigsSecret = { name = "admin-config", key = "rules" }
        }
      }
    }
  }

  assert {
    condition = alltrue([
      jsondecode(helm_release.prometheus.values[2]).prometheus.enabled,
      yamldecode(helm_release.prometheus.values[0]).alertmanager.enabled,
      yamldecode(helm_release.prometheus.values[0]).prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.resources.requests.storage == "400Gi",
      !jsondecode(helm_release.prometheus.values[2]).prometheus.prometheusSpec.enableRemoteWriteReceiver,
      length(jsondecode(helm_release.prometheus.values[2]).prometheus.prometheusSpec.remoteWrite) == 0,
      length(jsondecode(helm_release.prometheus.values[2]).prometheus.prometheusSpec.additionalScrapeConfigs) == 0,
      !jsondecode(helm_release.prometheus.values[2]).prometheus.prometheusSpec.additionalScrapeConfigsSecret.enabled,
      jsondecode(helm_release.prometheus.values[2]).prometheus.prometheusSpec.additionalAlertRelabelConfigs[0].action == "drop",
      jsondecode(helm_release.prometheus.values[2]).prometheus.prometheusSpec.additionalAlertRelabelConfigsSecret == null,
    ])
    error_message = "Historical mode must keep its TSDB and Alertmanager, clear scrape and remote-write overrides, and disable notifications."
  }

  assert {
    condition = alltrue([
      for selector in ["serviceMonitorSelector", "podMonitorSelector", "probeSelector", "scrapeConfigSelector", "ruleSelector"] :
      toset([for expr in jsondecode(helm_release.prometheus.values[2]).prometheus.prometheusSpec[selector].matchExpressions : expr.operator]) == toset(["Exists", "DoesNotExist"])
    ])
    error_message = "Historical Prometheus must select no scrape objects or rules."
  }
}

run "external_operator_with_tuned_scrape" {
  command = plan

  module {
    source = "../../modules/victoria-metrics"
  }

  variables {
    operator_use_existing                    = true
    agent_enabled                            = true
    agent_kube_state_metrics_enabled         = true
    agent_kube_state_metrics_max_scrape_size = "80MiB"
  }

  assert {
    condition = alltrue([
      length(helm_release.victoria_metrics_operator) == 0,
      length(helm_release.victoria_metrics_resources) == 1,
      output.operator_release == null,
      output.resources_release.name == "victoria-metrics-operator-resources",
      length([for obj in output.resource_objects : obj if obj.kind == "VMAgent"]) == 1,
      one([for obj in jsondecode(helm_release.victoria_metrics_resources[0].values[0]).objects :
        obj.spec.endpoints[0].max_scrape_size if try(obj.kind == "VMServiceScrape" && obj.metadata.name == "prometheus-kube-state-metrics-victoria-metrics", false)
      ]) == "80MiB",
    ])
    error_message = "The external mode must generate the VMAgent and its selected scrape limit without creating a second Operator."
  }
}

run "cutover_through_root_contract" {
  command = plan

  module {
    source = "../.."
  }

  variables {
    metrics_collector = "victoria_metrics"
    grafana           = { enabled = false }
    prometheus        = { retain_server = true }
    victoria_metrics = {
      enabled  = true
      operator = { use_existing = true }
      agent = {
        managed_service_scrapes = { kube_state_metrics = false }
      }
    }
    tempo      = { enabled = false }
    loki_stack = { enabled = false }
    alerts = {
      disk_capacity  = { enabled = false }
      rules          = []
      contact_points = null
      notifications  = null
    }
  }

  assert {
    condition = alltrue([
      output.metrics_collector_status.prometheus_server_enabled,
      !output.metrics_collector_status.prometheus_scraping_enabled,
      !output.metrics_collector_status.prometheus_remote_write_enabled,
      !output.metrics_collector_status.victoria_metrics_operator_installed,
      output.metrics_collector_status.victoria_metrics_uses_existing_operator,
      output.metrics_collector_status.victoria_metrics_agent_enabled,
      !output.metrics_collector_status.kube_state_metrics_vm_service_scrape_enabled,
    ])
    error_message = "The root must expose the existing Operator, retain Prometheus history, and suppress the generated scrape when one is already owned."
  }
}

run "operator_ownership_modes_are_exclusive" {
  command = plan

  module {
    source = "../.."
  }

  variables {
    victoria_metrics = {
      enabled  = true
      operator = { enabled = true, use_existing = true }
    }
    grafana = { enabled = false }
  }

  expect_failures = [var.victoria_metrics]
}

run "managed_scrape_rejects_unsupported_size_unit" {
  command = plan

  module {
    source = "../../modules/victoria-metrics"
  }

  variables {
    agent_kube_state_metrics_max_scrape_size = "80MB"
  }

  expect_failures = [var.agent_kube_state_metrics_max_scrape_size]
}

run "managed_scrape_rejects_fractional_size" {
  command = plan

  module {
    source = "../../modules/victoria-metrics"
  }

  variables {
    agent_kube_state_metrics_max_scrape_size = "1.5MiB"
  }

  expect_failures = [var.agent_kube_state_metrics_max_scrape_size]
}
