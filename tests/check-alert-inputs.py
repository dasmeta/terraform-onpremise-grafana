#!/usr/bin/env python3
"""Verify the real root input schema without installing or applying cloud resources."""
import json
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
for explicit in [False, True]:
    rule = dict(name="example", datasource="prometheus", expr="vector(1)", equation="gt", threshold=0)
    if explicit:
        rule.update(uid="existing-rule", is_paused=True)
    with tempfile.TemporaryDirectory(prefix="alert-input-contract-") as directory:
        path = Path(directory)
        (path / "variables.tf").write_text((root / "variables.tf").read_text())
        (path / "inputs.auto.tfvars.json").write_text(json.dumps({"alerts": {"rules": [rule]}}))
        subprocess.run(["terraform", "-chdir=" + directory, "init", "-backend=false", "-input=false", "-no-color"], check=True, timeout=120, stdout=subprocess.DEVNULL)
        result = subprocess.run(["terraform", "-chdir=" + directory, "console", "-no-color"], input="jsonencode({uid=var.alerts.rules[0].uid,paused=var.alerts.rules[0].is_paused})\n", text=True, capture_output=True, check=True, timeout=120)
        actual = json.loads(json.loads(result.stdout.strip()))
        expected = {"uid": "existing-rule" if explicit else None, "paused": explicit}
        if actual != expected:
            raise SystemExit("Typed custom-alert contract failed")
print("Root custom-alert input contracts: explicit and omitted UID/pause PASS")
