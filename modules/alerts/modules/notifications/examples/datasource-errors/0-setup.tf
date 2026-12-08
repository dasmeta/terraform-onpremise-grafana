terraform {
  required_version = "~> 1.3"
  required_providers {
    grafana = {
      source  = "grafana/grafana"
      version = "~> 4.0"
    }
  }
}
# Supply GRAFANA_URL and GRAFANA_AUTH securely in the execution environment.
provider "grafana" {}
