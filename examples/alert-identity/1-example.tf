# Add these inputs to the existing monitoring module invocation after adopting
# the fixed release. These locals do not create a parallel alert resource.
locals {
  existing_custom_alert = {
    name       = "Example existing alert"
    uid        = "example-existing-rule"
    is_paused  = true
    datasource = "prometheus"
    expr       = "vector(1)"
    equation   = "gt"
    threshold  = 0
  }
}
