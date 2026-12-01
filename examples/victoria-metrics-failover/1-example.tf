module "monitoring_storage" {
  source = "../../modules/victoria-metrics"

  release_name = "example-metrics"
  configs = {
    vmstorage = { replica_count = 2 }
    vminsert  = { replica_count = 2 }
    vmselect  = { replica_count = 2 }
  }
}
