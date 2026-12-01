#!/usr/bin/env python3
"""Render actual mocked Terraform plans with the pinned cluster Helm chart."""

import argparse
import json
from pathlib import Path
import subprocess
import tempfile

import yaml


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--plan-json", type=Path, required=True)
    parser.add_argument("--chart", type=Path, required=True)
    args = parser.parse_args()
    plans = {}
    for line in args.plan_json.read_text().splitlines():
        event = json.loads(line)
        if event.get("type") != "test_plan":
            continue
        for resource in event["test_plan"]["resource_changes"]:
            if resource["address"] == "helm_release.victoria_metrics":
                plans[event["@testrun"]] = resource["change"]["after"]

    assert len(plans) == 4, f"Expected four actual planned configurations, got {list(plans)}"
    with tempfile.TemporaryDirectory(prefix="vm-render-") as temporary:
        for name, plan in plans.items():
            assert plan["version"] == "0.31.0", "Update the pinned chart and render checks together"
            command = ["helm", "template", plan["name"], str(args.chart.resolve()), "-n", "monitoring"]
            for index, value in enumerate(plan["values"]):
                path = Path(temporary) / f"{name}-{index}.json"
                path.write_text(value)
                command.extend(["-f", str(path)])
            rendered = subprocess.check_output(command, text=True)
            documents = [doc for doc in yaml.safe_load_all(rendered) if doc]
            storage = next(doc for doc in documents if doc["kind"] == "StatefulSet")
            pod = storage["spec"]["template"]
            budgets = [doc for doc in documents if doc["kind"] == "PodDisruptionBudget"]
            select = next(doc for doc in documents if doc["kind"] == "Deployment" and doc["metadata"]["name"].endswith("vmselect"))
            query_args = select["spec"]["template"]["spec"]["containers"][0]["args"]

            if name == "explicit_strict_query_and_placement_overrides_survive":
                assert not budgets
                assert not pod["spec"].get("affinity", {}).get("podAntiAffinity")
                assert "--replicationFactor=1" in query_args
                assert "--search.skipSlowReplicas" in query_args or "--search.skipSlowReplicas=true" in query_args
            else:
                term = pod["spec"]["affinity"]["podAntiAffinity"]["preferredDuringSchedulingIgnoredDuringExecution"][0]["podAffinityTerm"]
                assert term["topologyKey"] == "kubernetes.io/hostname"
                assert all(pod["metadata"]["labels"][key] == value for key, value in term["labelSelector"]["matchLabels"].items())
                if name == "caller_min_available_does_not_conflict_with_default_budget":
                    assert budgets[0]["spec"]["minAvailable"] == "50%"
                    assert "maxUnavailable" not in budgets[0]["spec"]
                else:
                    assert budgets[0]["spec"]["maxUnavailable"] == 1
                    assert "minAvailable" not in budgets[0]["spec"]
                assert "--replicationFactor=2" in query_args
                assert "--search.denyPartialResponse" in query_args
                assert "--search.skipSlowReplicas=false" in query_args

            assert not pod["spec"].get("nodeSelector")
            assert not pod["spec"].get("tolerations")
            assert storage["spec"]["volumeClaimTemplates"][0]["spec"]["resources"]["requests"]["storage"] == "100Gi"
            print(f"PASS pinned chart render: {name}")


if __name__ == "__main__":
    main()
