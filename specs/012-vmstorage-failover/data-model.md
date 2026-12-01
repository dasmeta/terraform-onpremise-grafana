# Existing chart value contract

Defaults: vminsert.extraArgs.replicationFactor=2; vmselect.extraArgs.replicationFactor=2; vmselect.extraArgs.search.skipSlowReplicas=false; vmselect.extraArgs.search.denyPartialResponse=true. Preserve dedup interval. vmstorage podDisruptionBudget enabled, maxUnavailable1. Preferred hostname anti-affinity uses chart-derived release labels. Caller extra_configs remains the later Helm values layer and can override these defaults.

No new resource identity, PVC, interface field, capacity label or secret is added.
