mock_provider "helm" {}

run "caller_min_available_does_not_conflict_with_default_budget" {
  command = plan

  module {
    source = "./modules/victoria-metrics"
  }

  variables {
    extra_configs = {
      vmstorage = { podDisruptionBudget = { minAvailable = "50%" } }
    }
  }

  assert {
    condition = (
      jsondecode(helm_release.victoria_metrics.values[0]).vmstorage.podDisruptionBudget.maxUnavailable == null &&
      jsondecode(helm_release.victoria_metrics.values[1]).vmstorage.podDisruptionBudget.minAvailable == "50%"
    )
    error_message = "A caller minAvailable must suppress the maxUnavailable default so the chart renders a valid PDB."
  }
}

run "custom_release_and_storage_labels_match_chart_identity" {
  command = plan

  module {
    source = "./modules/victoria-metrics"
  }

  variables {
    release_name = "example-metrics"
    extra_configs = {
      argocdReleaseOverride = "example-release"
      disableNameTruncation = null
      global                = { disableNameTruncation = null }
      vmstorage             = { name = "example-storage" }
    }
  }

  assert {
    condition = (
      jsondecode(helm_release.victoria_metrics.values[0]).vmstorage.affinity.podAntiAffinity.preferredDuringSchedulingIgnoredDuringExecution[0].podAffinityTerm.labelSelector.matchLabels.app == "example-storage" &&
      jsondecode(helm_release.victoria_metrics.values[0]).vmstorage.affinity.podAntiAffinity.preferredDuringSchedulingIgnoredDuringExecution[0].podAffinityTerm.labelSelector.matchLabels["app.kubernetes.io/instance"] == "example-release"
    )
    error_message = "Preferred anti-affinity must follow the chart's customized storage and release labels."
  }
}

run "two_storage_nodes_keep_replicated_queries_available" {
  command = plan

  module {
    source = "./modules/victoria-metrics"
  }

  variables {
    configs = { vmstorage = { replica_count = 2 } }
  }

  assert {
    condition = (
      jsondecode(helm_release.victoria_metrics.values[0]).vminsert.extraArgs.replicationFactor == 2 &&
      jsondecode(helm_release.victoria_metrics.values[0]).vmselect.extraArgs.replicationFactor == 2 &&
      jsondecode(helm_release.victoria_metrics.values[0]).vmselect.extraArgs["search.skipSlowReplicas"] == false &&
      try(jsondecode(helm_release.victoria_metrics.values[0]).vmselect.extraArgs["search.denyPartialResponse"], false) == true
    )
    error_message = "Replicated queries must tolerate one lost copy, merge available histories, and reject responses classified partial."
  }

  assert {
    condition = (
      jsondecode(helm_release.victoria_metrics.values[0]).vmstorage.replicaCount == 2 &&
      try(jsondecode(helm_release.victoria_metrics.values[0]).vmstorage.podDisruptionBudget.enabled, false) &&
      try(jsondecode(helm_release.victoria_metrics.values[0]).vmstorage.podDisruptionBudget.maxUnavailable, 0) == 1 &&
      try(jsondecode(helm_release.victoria_metrics.values[0]).vmstorage.affinity.podAntiAffinity.preferredDuringSchedulingIgnoredDuringExecution[0].podAffinityTerm.topologyKey, "") == "kubernetes.io/hostname" &&
      !contains(keys(jsondecode(helm_release.victoria_metrics.values[0]).vmstorage), "nodeSelector") &&
      !contains(keys(jsondecode(helm_release.victoria_metrics.values[0]).vmstorage), "tolerations")
    )
    error_message = "Prefer independent hosts and allow one voluntary eviction without requiring a capacity class or changing the requested storage count."
  }
}

run "explicit_strict_query_and_placement_overrides_survive" {
  command = plan

  module {
    source = "./modules/victoria-metrics"
  }

  variables {
    extra_configs = {
      vmselect = {
        extraArgs = { replicationFactor = "1", "search.skipSlowReplicas" = "true" }
      }
      vmstorage = {
        affinity            = { podAntiAffinity = null }
        podDisruptionBudget = { enabled = false }
      }
    }
  }

  assert {
    condition = (
      jsondecode(helm_release.victoria_metrics.values[1]).vmselect.extraArgs.replicationFactor == "1" &&
      jsondecode(helm_release.victoria_metrics.values[1]).vmselect.extraArgs["search.skipSlowReplicas"] == "true" &&
      jsondecode(helm_release.victoria_metrics.values[1]).vmstorage.affinity.podAntiAffinity == null &&
      jsondecode(helm_release.victoria_metrics.values[1]).vmstorage.podDisruptionBudget.enabled == false
    )
    error_message = "Caller overrides must remain in the later Helm values layer; upgrading defaults must not silently remove an explicit strict query policy."
  }
}
