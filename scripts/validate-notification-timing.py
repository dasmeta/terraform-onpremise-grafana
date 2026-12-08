#!/usr/bin/env python3
"""Check actual typed notification inputs with Terraform; no credentials or provider init needed."""
import json
import pathlib
import re
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
TARGETS = [('variables.tf', 'alerts'), ('modules/alerts/variables.tf', 'notifications'), ('modules/alerts/modules/notifications/variables.tf', 'notifications')]
CHILD = {"contact_point": "example-team", "group_wait": "10m", "group_interval": "15m", "repeat_interval": "8h"}

for relative, variable in TARGETS:
    source = (ROOT / relative).read_text()
    start = re.search(r'^variable "' + variable + r'" \{', source, re.M).start()
    end = re.search(r'^variable "', source[start + 1:], re.M)
    declaration = source[start:start + 1 + end.start()] if end else source[start:]
    for case in ["explicit", "omitted", "null"]:
        child = dict(CHILD) if case == "explicit" else {}
        if case == "null":
            child = {key: None for key in ["group_wait", "group_interval", "repeat_interval"]}
        notification = {"policies": [dict(child, policies=[dict(child)])]}
        if case == "explicit":
            notification["group_wait"] = "2m"
        elif case == "null":
            notification["group_wait"] = None
        value = {"notifications": notification} if variable == "alerts" else notification
        with tempfile.TemporaryDirectory(prefix="notification-schema-") as tmp:
            path = pathlib.Path(tmp)
            (path / "main.tf").write_text(declaration)
            (path / "input.tfvars.json").write_text(json.dumps({variable: value}))
            expr = "var.alerts.notifications" if variable == "alerts" else "var.notifications"
            result = subprocess.run(["terraform", "-chdir=" + tmp, "console", "-no-color", "-var-file=input.tfvars.json"], input="jsonencode(" + expr + ")\n", text=True, capture_output=True)
            if result.returncode:
                raise RuntimeError(result.stderr)
            actual = json.loads(json.loads(result.stdout))
        assert actual["group_wait"] == ("2m" if case == "explicit" else None), (relative, case)
        for node in [actual["policies"][0], actual["policies"][0]["policies"][0]]:
            for field in ["group_wait", "group_interval", "repeat_interval"]:
                assert node[field] == (CHILD[field] if case == "explicit" else None), (relative, case, field)
            if case == "explicit":
                assert node["contact_point"] == "example-team"
        print(f"{relative}: {case} timing preserved")
