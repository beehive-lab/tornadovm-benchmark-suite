#!/usr/bin/env python3
"""perf-history.py: the performance history of the suite across TornadoVM releases.

docs/perf-history.jsonl holds one JSON row per benchmark, device and TornadoVM SDK, and
docs/index.html draws it, one chart per benchmark with the TornadoVM version on the x-axis.

  record   Turn a bin/smoke-test.sh run (its log directory and summary.md) into history rows.
  merge    Add rows to the history file. Rows of the same TornadoVM version, SDK and runner
           replace the ones already there, so re-measuring a release does not duplicate it.

  bin/perf-history.py record --log-dir benchmarks_results/perf --devices devices.txt \\
      --version 8.2.0 --sdk 8.2.0-jdk21-full --jdk 21 --runner nvidia-gpu > rows.jsonl
  bin/perf-history.py merge docs/perf-history.jsonl rows.jsonl [more.jsonl ...]

Only the Python standard library is used.
"""

import argparse
import datetime
import json
import os
import re
import sys

ANSI = re.compile(r"\x1b\[[0-9;]*m")
# A row of bin/smoke-test.sh's summary.md: | `name` | `params` | result | device | speedup |
SUMMARY_ROW = re.compile(r"^\| `([^`]+)` \| `([^`]+)` \| ([^|]+) \|")
# Rows with the same key describe the same measurement; merge keeps the newest.
RUN_KEY = ("tornadovm", "sdk", "runner")
ROW_KEY = RUN_KEY + ("benchmark", "params", "device")


def parse_fields(line):
    """The key=value pairs of a "Performance:" line, as strings."""
    fields = {}
    for part in line[len("Performance:"):].split(","):
        if "=" in part:
            key, value = part.split("=", 1)
            fields[key.strip()] = value.strip()
    return fields


def number(value):
    try:
        result = float(value)
    except (TypeError, ValueError):
        return None
    return None if result != result else result  # NaN


def performance_lines(log_text):
    """The "Performance:" lines of a log, each device line joined with the line after it.

    BenchmarkRunner prints a device result over two lines: the summary ends with a newline and
    the second line starts with ", speedupAvg=".
    """
    lines = log_text.splitlines()
    out = []
    i = 0
    while i < len(lines):
        line = lines[i]
        if line.startswith("Performance: bm="):
            if i + 1 < len(lines) and lines[i + 1].startswith(","):
                line += lines[i + 1]
                i += 1
            out.append(line)
        i += 1
    return out


def read_backends(devices_path):
    """{"0:0": "OpenCL", "1:0": "PTX"} from the output of `tornado --devices`."""
    backends = {}
    if not devices_path or not os.path.isfile(devices_path):
        return backends
    backend = None
    with open(devices_path, errors="replace") as f:
        for raw in f:
            line = ANSI.sub("", raw).strip()
            if line.startswith("Driver: "):
                backend = line.split()[1]
            elif "Tornado device=" in line and backend:
                backends[line.split("Tornado device=", 1)[1].split()[0]] = backend
    return backends


def read_summary(log_dir):
    """[(benchmark, params, result)] from summary.md, in the order the benchmarks ran."""
    path = os.path.join(log_dir, "summary.md")
    rows = []
    with open(path) as f:
        for line in f:
            m = SUMMARY_ROW.match(line)
            if m:
                rows.append((m.group(1), m.group(2), m.group(3).strip()))
    return rows


def record(args):
    backends = read_backends(args.devices)
    timestamp = args.timestamp or datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    run = {
        "tornadovm": args.version,
        "sdk": args.sdk,
        "jdk": args.jdk,
        "runner": args.runner,
        "timestamp": timestamp,
        "commit": args.commit,
        "run_id": args.run_id,
    }
    count = 0
    for benchmark, params, result in read_summary(args.log_dir):
        log_path = os.path.join(args.log_dir, benchmark + ".log")
        text = open(log_path, errors="replace").read() if os.path.isfile(log_path) else ""
        java = {}
        devices = []
        for line in performance_lines(text):
            fields = parse_fields(line)
            if fields.get("id") == "java-reference":
                java = fields
            elif "device" in fields:
                devices.append(fields)
        status = "pass" if result == "pass" else ("skipped" if result.startswith("skipped") else "fail")
        if not devices:
            # Nothing ran on a device: keep one row so the page can show the failure.
            devices = [{"device": None}]
        for d in devices:
            row = dict(run)
            row.update({
                "benchmark": benchmark,
                "params": params,
                "device": d.get("device"),
                "backend": backends.get(d.get("device")),
                "device_name": d.get("deviceName"),
                "result": status,
                "detail": None if status == "pass" else result,
                "median_ns": number(d.get("median(ns)")),
                "average_ns": number(d.get("average(ns)")),
                "best_ns": number(d.get("best(ns)")),
                "first_iteration_ns": number(d.get("firstIteration(ns)")),
                "cv_percent": number(d.get("CV")),
                "speedup_median": number(d.get("speedupMedian")),
                "java_median_ns": number(java.get("median(ns)")),
                "java_average_ns": number(java.get("average(ns)")),
            })
            sys.stdout.write(json.dumps(row, sort_keys=True) + "\n")
            count += 1
    print(f"{count} rows from {args.log_dir}", file=sys.stderr)


def version_key(version):
    return tuple(int(p) if p.isdigit() else 0 for p in re.split(r"[.-]", version or "0"))


def read_jsonl(path):
    rows = []
    if os.path.isfile(path):
        with open(path) as f:
            for n, line in enumerate(f, 1):
                line = line.strip()
                if line:
                    try:
                        rows.append(json.loads(line))
                    except json.JSONDecodeError as e:
                        sys.exit(f"{path}:{n}: {e}")
    return rows


def merge(args):
    history = read_jsonl(args.history)
    incoming = [row for path in args.rows for row in read_jsonl(path)]
    replaced_runs = {tuple(row.get(k) for k in RUN_KEY) for row in incoming}
    kept = [row for row in history if tuple(row.get(k) for k in RUN_KEY) not in replaced_runs]
    merged = {}
    for row in kept + incoming:
        merged[tuple(row.get(k) for k in ROW_KEY)] = row
    rows = sorted(merged.values(), key=lambda r: (version_key(r.get("tornadovm")), r.get("runner") or "", r.get("sdk") or "",
                                                  r.get("benchmark") or "", r.get("device") or ""))
    os.makedirs(os.path.dirname(os.path.abspath(args.history)), exist_ok=True)
    with open(args.history, "w") as f:
        for row in rows:
            f.write(json.dumps(row, sort_keys=True) + "\n")
    print(f"{args.history}: {len(incoming)} rows added, {len(history) - len(kept)} replaced, {len(rows)} in all",
          file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    r = sub.add_parser("record", help="turn a bin/smoke-test.sh run into history rows (JSON lines on stdout)")
    r.add_argument("--log-dir", required=True, help="the SMOKE_LOG_DIR of the run (with summary.md and <benchmark>.log)")
    r.add_argument("--devices", help="the output of `tornado --devices`, to name each device's backend")
    r.add_argument("--version", required=True, help="TornadoVM version, e.g. 8.2.0")
    r.add_argument("--sdk", required=True, help="TornadoVM SDK, e.g. 8.2.0-jdk21-full")
    r.add_argument("--jdk", required=True, help="Java version that ran the benchmarks, e.g. 21")
    r.add_argument("--runner", required=True, help="the machine, e.g. nvidia-gpu")
    r.add_argument("--commit", help="commit of the suite that was measured")
    r.add_argument("--run-id", help="GitHub Actions run id")
    r.add_argument("--timestamp", help="ISO 8601 UTC time of the run (default: now)")
    r.set_defaults(func=record)

    m = sub.add_parser("merge", help="add rows to the history file")
    m.add_argument("history", help="the history file, e.g. docs/perf-history.jsonl")
    m.add_argument("rows", nargs="+", help="files of rows from record")
    m.set_defaults(func=merge)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
