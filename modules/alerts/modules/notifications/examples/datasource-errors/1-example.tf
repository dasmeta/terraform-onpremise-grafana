module "notifications" {
  source = "../.."
  notifications = {
    contact_point = "example-operations"
    policies = [{
      contact_point   = "example-operations"
      continue        = false
      group_by        = ["alertname", "datasource_uid"]
      group_wait      = "10m"
      group_interval  = "10m"
      repeat_interval = "4h"
      matchers = [
        { label = "alertname", match = "=", value = "DatasourceError" },
        { label = "environment", match = "=", value = "non-production" },
      ]
    }]
  }
}
