# Monitoring cutover adoption in terraform-onpremise-grafana

## Outcomes

- An operator can select VictoriaMetrics as the collector and keep the existing Prometheus server available for historical queries in the same Helm release. The retained server selects no scrape or rule objects, has no configured remote-write destination, and drops outgoing alert notifications. Alertmanager remains available to VMAlert.
- A cluster with a compatible VictoriaMetrics Operator already installed can render the VMAgent resources using the existing resources-release name. The base module owns the operator release only when requested. The existing operator’s converter settings stay with its owner.
- A caller can raise the managed kube-state-metrics response limit per scrape or opt out of generating that monitor when an existing kube-state-metrics Helm release manages it. The generated cap defaults to 32 MiB.
- Existing consumers keep their current choices when the new options are omitted.

## Acceptance

- Mocked Terraform plans show that the retained Prometheus server stays enabled and that its historical storage and standalone Alertmanager settings are preserved.
- External-operator mode produces a VMAgent resource and omits the operator Helm release.
- Default and overridden kube-state-metrics caps render as configured, and the existing opt-out omits the extra monitor.
- Reject simultaneous managed and existing operator modes.
- A Sela production plan, imports, the AWS wrapper release, and Grafana rule adoption are separate follow-up work. Existing base PR #118 covers Grafana rule identity and pause inputs.
