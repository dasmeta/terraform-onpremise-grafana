#!/usr/bin/env python3
"""Opt-in loopback regression using checksum-verified v1.132.0-cluster binaries.

No cloud credentials, cluster, containers, or pre-existing data are used. A
successful response after alternating outages is deliberately NOT evidence
of complete historical data; this test records the missing-copy limitation.
"""

import argparse
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request


def port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def request(url, data=None):
    req = urllib.request.Request(url, data=data)
    try:
        with urllib.request.urlopen(req, timeout=8) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()


def wait_for(check, description, timeout=30):
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        try:
            last = check()
            if last:
                return last
        except (OSError, ValueError):
            pass
        time.sleep(0.2)
    raise AssertionError(f"Timed out: {description}; last result: {last}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin-dir", type=Path, required=True)
    parser.add_argument("--skip-slow-replicas", choices=["true", "false"], default="false")
    args = parser.parse_args()
    binaries = {}
    for component in ["vmstorage", "vminsert", "vmselect"]:
        binary = args.bin_dir.resolve() / f"{component}-prod"
        version = subprocess.check_output([str(binary), "-version"], stderr=subprocess.STDOUT, text=True)
        if "tags-v1.132.0-cluster-" not in version:
            raise SystemExit(f"Expected checksum-verified v1.132.0-cluster binary: {binary}")
        binaries[component] = binary

    processes, logs, results = {}, {}, []
    with tempfile.TemporaryDirectory(prefix="vm-failover-") as temporary:
        root = Path(temporary)
        storage_ports = [{key: port() for key in ["http", "insert", "select"]} for _ in range(2)]
        insert_http, select_http = port(), port()
        env = dict(os.environ, GOMAXPROCS="2")
        diagnostics = {}

        def start(name, component, flags, http_port):
            log = open(root / f"{name}-{time.time_ns()}.log", "wb")
            logs[name] = log
            processes[name] = subprocess.Popen(
                [str(binaries[component]), "-memory.allowedBytes=128MiB", *flags],
                stdout=log, stderr=subprocess.STDOUT, env=env,
            )
            wait_for(lambda: request(f"http://127.0.0.1:{http_port}/health")[0] == 200, name)

        def storage(index):
            ports = storage_ports[index]
            start(f"storage-{index}", "vmstorage", [
                f"-storageDataPath={root / f'data-{index}'}",
                "-retentionPeriod=1d", "-storage.minFreeDiskSpaceBytes=1MiB",
                f"-httpListenAddr=127.0.0.1:{ports['http']}",
                f"-vminsertAddr=127.0.0.1:{ports['insert']}",
                f"-vmselectAddr=127.0.0.1:{ports['select']}",
            ], ports["http"])

        def stop(name):
            process = processes.pop(name, None)
            if process is not None:
                process.terminate()
                try:
                    process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait(timeout=5)
            log = logs.pop(name, None)
            if log is not None:
                log.close()

        def query(expression):
            parameters = urllib.parse.urlencode({"query": expression, "nocache": "1"})
            status, body = request(f"http://127.0.0.1:{select_http}/select/0/prometheus/api/v1/query?{parameters}")
            return status, json.loads(body)

        def value(expression, expected):
            status, body = query(expression)
            result = body.get("data", {}).get("result", [])
            return status == 200 and len(result) == 1 and float(result[0]["value"][1]) == expected

        def range_value(expression, expected):
            # Keep this synthetic range outside the pinned server's default
            # 30s latency offset; otherwise fresh points are intentionally hidden.
            end = int(time.time()) - 45
            parameters = urllib.parse.urlencode({
                "query": expression, "start": end - 5, "end": end,
                "step": 1, "nocache": "1",
            })
            status, raw = request(f"http://127.0.0.1:{select_http}/select/0/prometheus/api/v1/query_range?{parameters}")
            diagnostics["last_range_response"] = {"status": status, "body": raw.decode()[:1000]}
            result = json.loads(raw).get("data", {}).get("result", [])
            return status == 200 and len(result) == 1 and bool(result[0]["values"]) and all(
                float(sample[1]) == expected for sample in result[0]["values"]
            )

        def ingest(metric, number, age=10):
            timestamp = int((time.time() - age) * 1000)
            status, body = request(
                f"http://127.0.0.1:{insert_http}/insert/0/prometheus/api/v1/import/prometheus",
                f"{metric} {number} {timestamp}\n".encode(),
            )
            assert status in [200, 204], (status, body)

        def passed(name, **details):
            results.append({"check": name, "result": "PASS", **details})
            print(json.dumps(results[-1]), flush=True)

        try:
            storage(0)
            storage(1)
            start("insert", "vminsert", [
                f"-httpListenAddr=127.0.0.1:{insert_http}", "-replicationFactor=2",
                *[f"-storageNode=127.0.0.1:{ports['insert']}" for ports in storage_ports],
            ], insert_http)
            start("select", "vmselect", [
                f"-httpListenAddr=127.0.0.1:{select_http}", "-replicationFactor=2",
                "-search.denyPartialResponse=true", "-dedup.minScrapeInterval=1ms",
                f"-search.skipSlowReplicas={args.skip_slow_replicas}",
                "-search.maxQueryDuration=3s",
                *[f"-storageNode=127.0.0.1:{ports['select']}" for ports in storage_ports],
            ], select_http)

            ingest("replicated_probe", 7, age=120)
            wait_for(lambda: value("sum(replicated_probe)", 7), "replicated baseline")
            passed("healthy replicated samples deduplicate", expected=7)

            stop("storage-0")
            wait_for(lambda: value("sum(replicated_probe)", 7), "node 1 serves replicated history")
            wait_for(lambda: range_value("sum(last_over_time(replicated_probe[5m]))", 7), "node 1 serves range queries")
            ingest("only_on_second", 11)
            wait_for(lambda: value("sum(only_on_second)", 11), "new writes on surviving node 1")
            passed("node 1 alone serves history and new writes")

            storage(0)
            stop("storage-1")
            wait_for(lambda: value("sum(replicated_probe)", 7), "node 0 serves replicated history")
            wait_for(lambda: range_value("sum(last_over_time(replicated_probe[5m]))", 7), "node 0 serves range queries")
            ingest("only_on_first", 13)
            wait_for(lambda: value("sum(only_on_first)", 13), "new writes on surviving node 0")
            passed("node 0 alone serves history and new writes")

            status, body = query("only_on_second")
            assert status == 200 and body.get("data", {}).get("result") == [], body
            passed("known incomplete-history limit exposed", limitation="survivor lacks writes made while it was offline; HTTP success is not completeness")

            storage(1)
            expression = 'sum({__name__=~"only_on_first|only_on_second"})'
            wait_for(lambda: value(expression, 24), "both healthy histories merge")
            for _ in range(10):
                assert value(expression, 24), "Repeated queries must include both healthy histories"
            wait_for(lambda: value("sum(replicated_probe)", 7), "replicated overlap remains deduplicated")
            passed("both healthy histories merge without double counting", expected=24)

            stop("storage-0")
            stop("storage-1")
            wait_for(lambda: query("sum(replicated_probe)")[0] == 503, "zero storage returns HTTP503")
            passed("zero healthy storage fails visibly", expected_http=503)
        except Exception:
            print(json.dumps(diagnostics), flush=True)
            for name, log in logs.items():
                log.flush()
                print(f"Diagnostic log {name}: {Path(log.name).read_text(errors='replace')[-1500:]}", flush=True)
            raise
        finally:
            for name in list(processes):
                stop(name)
    print(json.dumps({"checks": len(results), "version": "v1.132.0-cluster", "production_changes": False}))


if __name__ == "__main__":
    main()
