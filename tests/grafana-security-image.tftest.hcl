mock_provider "helm" {}
mock_provider "grafana" {}
mock_provider "time" {}

variables {
  grafana_admin_password = "test-password"
}

run "default_chart_uses_patched_image" {
  command = plan

  module {
    source = "./modules/grafana"
  }

  assert {
    condition = alltrue([
      helm_release.grafana.version == "15.5.3",
      helm_release.grafana.repository == "https://grafana-community.github.io/helm-charts",
      !contains(keys(yamldecode(helm_release.grafana.values[0])), "image"),
    ])
    error_message = "The default must select the patched chart and inherit its Grafana image without injecting an override."
  }
}

run "unrelated_extra_values_preserve_patch" {
  command = plan

  module {
    source = "./modules/grafana"
  }

  variables {
    extra_configs = {
      nodeSelector = { workload = "monitoring" }
    }
  }

  assert {
    condition = alltrue([
      helm_release.grafana.version == "15.5.3",
      !contains(keys(yamldecode(helm_release.grafana.values[0])), "image"),
      jsondecode(helm_release.grafana.values[1]).nodeSelector.workload == "monitoring",
      length(helm_release.grafana.values) == 3,
    ])
    error_message = "Unrelated extra values must retain the patched chart and the existing Helm values precedence."
  }
}

run "explicit_image_override_retains_precedence" {
  command = plan

  module {
    source = "./modules/grafana"
  }

  variables {
    extra_configs = {
      image = {
        repository = "example/grafana"
        tag        = "13.4.1-distroless"
      }
    }
  }

  assert {
    condition = alltrue([
      merge([for value in helm_release.grafana.values : try(yamldecode(value).image, {})]...).tag == "13.4.1-distroless",
      merge([for value in helm_release.grafana.values : try(yamldecode(value).image, {})]...).repository == "example/grafana",
    ])
    error_message = "Explicit image repository and tag values must retain their Helm override precedence."
  }
}

run "legacy_chart_retains_its_image_default" {
  command = plan

  module {
    source = "./modules/grafana"
  }

  variables {
    chart_repository = "https://grafana.github.io/helm-charts"
    chart_version    = "9.2.9"
  }

  assert {
    condition = alltrue([
      helm_release.grafana.version == "9.2.9",
      !contains(keys(yamldecode(helm_release.grafana.values[0])), "image"),
    ])
    error_message = "An explicit legacy chart must retain its selected version and inherited image."
  }
}

run "alternative_repository_retains_its_image_default" {
  command = plan

  module {
    source = "./modules/grafana"
  }

  variables {
    chart_repository = "https://charts.example.com"
  }

  assert {
    condition = alltrue([
      helm_release.grafana.repository == "https://charts.example.com",
      !contains(keys(yamldecode(helm_release.grafana.values[0])), "image"),
    ])
    error_message = "A chart from an alternative repository must retain its own image contract."
  }
}

run "community_repository_trailing_slash_is_supported" {
  command = plan

  module {
    source = "./modules/grafana"
  }

  variables {
    chart_repository = "https://grafana-community.github.io/helm-charts/"
  }

  assert {
    condition = alltrue([
      helm_release.grafana.version == "15.5.3",
      helm_release.grafana.repository == "https://grafana-community.github.io/helm-charts/",
      !contains(keys(yamldecode(helm_release.grafana.values[0])), "image"),
    ])
    error_message = "A trailing slash must preserve the selected repository and patched chart without an image override."
  }
}
