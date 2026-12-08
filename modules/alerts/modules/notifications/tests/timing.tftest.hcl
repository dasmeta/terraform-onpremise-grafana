mock_provider "grafana" {}

run "explicit_timing_at_every_depth" {
  command = plan
  variables {
    notifications = {
      contact_point   = "example"
      group_wait      = "2m"
      group_interval  = "5m"
      repeat_interval = "4h"
      policies = [{
        contact_point   = "non-production"
        group_wait      = "10m"
        group_interval  = "10m"
        repeat_interval = "8h"
        matchers        = [{ label = "alertname", match = "=", value = "DatasourceError" }]
        policies = [{
          contact_point   = "example-team"
          group_wait      = "12m"
          group_interval  = "15m"
          repeat_interval = "12h"
        }]
      }]
    }
  }
  assert {
    condition     = grafana_notification_policy.this[0].group_wait == "2m"
    error_message = "Root initial wait was discarded."
  }
  assert {
    condition     = alltrue([for p in grafana_notification_policy.this[0].policy : p.group_wait == "10m" && p.group_interval == "10m" && p.repeat_interval == "8h"])
    error_message = "First-level policy timing was discarded."
  }
  assert {
    condition     = alltrue(flatten([for p in grafana_notification_policy.this[0].policy : [for c in p.policy : c.group_wait == "12m" && c.group_interval == "15m" && c.repeat_interval == "12h"]]))
    error_message = "Second-level policy timing was discarded."
  }
  assert {
    condition     = alltrue([for p in grafana_notification_policy.this[0].policy : p.contact_point == "non-production" && alltrue([for m in p.matcher : m.label == "alertname" && m.match == "=" && m.value == "DatasourceError"])])
    error_message = "Timing changes must preserve routing and matching."
  }
}

run "omitted_timing_keeps_defaults_and_inheritance" {
  command = plan
  variables {
    notifications = { policies = [{ policies = [{}] }] }
  }
  assert {
    condition     = grafana_notification_policy.this[0].group_wait == null && grafana_notification_policy.this[0].group_interval == "5m" && grafana_notification_policy.this[0].repeat_interval == "4h"
    error_message = "Existing root provider/module defaults changed."
  }
  assert {
    condition     = alltrue([for p in grafana_notification_policy.this[0].policy : p.group_wait == null && p.group_interval == null && p.repeat_interval == null])
    error_message = "Omitted child timing must inherit its parent."
  }
}

run "null_timing_keeps_inheritance" {
  command = plan
  variables {
    notifications = { group_wait = null, policies = [{ group_wait = null, group_interval = null, repeat_interval = null, policies = [{ group_wait = null, group_interval = null, repeat_interval = null }] }] }
  }
  assert {
    condition     = grafana_notification_policy.this[0].group_wait == null && alltrue(flatten([for p in grafana_notification_policy.this[0].policy : [p.group_wait == null, p.group_interval == null, p.repeat_interval == null, alltrue([for c in p.policy : c.group_wait == null && c.group_interval == null && c.repeat_interval == null])]]))
    error_message = "Explicit null timing must preserve root defaults and child inheritance."
  }
}
