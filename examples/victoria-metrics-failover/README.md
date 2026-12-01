# Two-node monitoring storage

This uses the shared replicated-query defaults with two storage nodes. It does
not select a capacity class; the cluster may place the pods on Spot. Verify
that they run on different hosts. Host anti-affinity is preferred and can be
made required through extra_configs when the cluster has enough capacity.

Initialize with `terraform init -backend=false`; then review the configuration
with `terraform validate` and an authorized plan before any apply. Supply your
own Helm provider configuration; this example does not create a cluster.

One surviving copy serves queries, but samples written during an outage have
only one copy. Existing historical-copy gaps are not repaired automatically.
See [the recovery limits](../../modules/victoria-metrics/README.md#two-node-recovery-limit).
<!-- BEGINNING OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | ~> 1.3 |
| <a name="requirement_helm"></a> [helm](#requirement\_helm) | ~> 2.17 |

## Providers

No providers.

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_monitoring_storage"></a> [monitoring\_storage](#module\_monitoring\_storage) | ../../modules/victoria-metrics | n/a |

## Resources

No resources.

## Inputs

No inputs.

## Outputs

No outputs.
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
