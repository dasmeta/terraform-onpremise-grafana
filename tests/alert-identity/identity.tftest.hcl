mock_provider "grafana" {
  mock_resource "grafana_folder" {
    defaults = { uid = "owned-folder" }
  }
  mock_data "grafana_folder" { defaults = { uid = "looked-up-folder" } }
}
mock_provider "random" {}

run "explicit_uid_precedes_hash_and_preserves_pause" {
  command = plan
  module { source = "../../modules/alerts/modules/rules" }
  variables {
    folder_name_uids = { alerts = "existing-folder" }
    alert_rules = [
      { name = "example existing rule", uid = "existing-rule", uid_key = "different-key", datasource = "prometheus", expr = "vector(1)", condition = "$B > 0", group = "example", is_paused = true },
      { name = "example hashed rule", uid_key = "stable-key", datasource = "prometheus", expr = "vector(0)", condition = "$B > 0", group = "example" },
    ]
  }
  assert {
    condition     = grafana_rule_group.this["example"].rule[0].uid == "existing-rule" && grafana_rule_group.this["example"].rule[0].is_paused
    error_message = "Explicit existing identity and pause state must survive planning."
  }
  assert {
    condition     = grafana_rule_group.this["example"].rule[1].uid == "r${substr(sha1("alerts/example/stable-key"), 0, 30)}"
    error_message = "Omitted explicit UID must retain the existing hash contract."
  }
}

run "owned_folder_is_passed_to_alerts" {
  # Mocked apply makes computed folder UIDs available on the CI Terraform 1.9 runtime.
  command = apply
  module { source = "../../modules/dashboard" }
  variables {
    name             = "example monitoring"
    folder_name      = "EKS"
    create_folder    = true
    folder_name_uids = {}
    data_source      = { uid = "prometheus", type = "prometheus" }
    rows             = [{ type = "block/karpenter", namespace = "example", alerts = { nodepool_limit = { is_paused = true } } }]
  }
  assert {
    condition     = module.widget_alerts.rule_group["Karpenter"].folder_uid == "owned-folder"
    error_message = "Alert rules must use the owned folder, not an additional title lookup."
  }
  assert {
    condition     = alltrue([for r in output.widget_alert_rules : r.is_paused if r.uid_key == "karpenter/example//nodepool_limit"])
    error_message = "The single nodepool-limit pause decision must reach the rule."
  }
  assert {
    condition     = alltrue([for r in output.widget_alert_rules : !r.is_paused if r.uid_key != "karpenter/example//nodepool_limit"])
    error_message = "Unspecified Karpenter rules must stay active."
  }
}

run "typed_custom_rule_preserves_identity_and_pause" {
  command = plan
  module { source = "../../modules/alerts" }
  variables {
    create_folder    = false
    folder_name_uids = { alerts = "existing-folder" }
    rules            = [{ name = "example custom rule", uid = "custom-existing", is_paused = true, datasource = "prometheus", expr = "vector(1)", equation = "gt", threshold = 0 }]
  }
  assert {
    condition     = module.alert_rules[0].rule_group["group"].rule[0].uid == "custom-existing" && module.alert_rules[0].rule_group["group"].rule[0].is_paused
    error_message = "The typed custom-rule input must not discard UID or pause state."
  }
}

run "reordered_explicit_uids_keep_name_associations" {
  command = plan
  module { source = "../../modules/alerts/modules/rules" }
  variables {
    folder_name_uids = { alerts = "existing-folder" }
    alert_rules = [
      { name = "second", uid = "existing-second", datasource = "prometheus", expr = "vector(0)", condition = "$B > 0", group = "example" },
      { name = "first", uid = "existing-first", datasource = "prometheus", expr = "vector(1)", condition = "$B > 0", group = "example", is_paused = true },
    ]
  }
  assert {
    condition     = { for r in grafana_rule_group.this["example"].rule : r.name => r.uid } == { first = "existing-first", second = "existing-second" }
    error_message = "Reordering must not remap existing identities by position."
  }
}

run "karpenter_false_overrides_paused_default" {
  command = plan
  module { source = "../../modules/dashboard/modules/alerts/block-karpenter" }
  variables {
    namespace = "example"
    defaults  = { is_paused = true }
    alerts    = { nodepool_limit = { is_paused = false } }
  }
  assert {
    condition     = alltrue([for r in output.alert_rules : !r.is_paused if r.uid_key == "karpenter/example//nodepool_limit"])
    error_message = "An explicit false must override a true pause default."
  }
  assert {
    condition     = alltrue([for r in output.alert_rules : r.is_paused if r.uid_key != "karpenter/example//nodepool_limit"])
    error_message = "Other rules must retain the pause default."
  }
}
