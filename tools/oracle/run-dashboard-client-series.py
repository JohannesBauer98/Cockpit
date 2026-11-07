#!/usr/bin/env python3
"""Generate daily series reference results using the original pinned PP core."""
import upstream

from datetime import date, timedelta
import hashlib
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from reference_cases import ReferenceCase, reference_url, reference_glob

ROOT = Path(__file__).resolve().parents[2]
PLUGINS = upstream.PLUGINS
JAVA_HOME = upstream.JAVA_HOME
ECJ = upstream.COMPILER
CORE = PLUGINS / upstream.PIN["jars"]['name.abuchen.portfolio']["file"]
HARNESS = ROOT / "tools/oracle/DashboardClientSeriesOracle.java"

PORTFOLIO = "33333333-3333-4333-8333-333333333333"
ACCOUNT = "22222222-2222-4222-8222-222222222222"
CASES = [
    ("client-full", "payments-charges.xml", "2024-12-31", "2026-01-03", "client", "", None),
    ("client-opening-value", "payments-charges.xml", "2025-02-01", "2026-01-03", "client", "", None),
    ("account", "payments-charges.xml", "2025-02-01", "2026-01-03", "account", ACCOUNT, None),
    ("portfolio", "payments-charges.xml", "2025-02-01", "2026-01-03", "portfolio", PORTFOLIO, None),
    ("portfolio-with-account", "payments-charges.xml", "2025-02-01", "2026-01-03",
     "portfolioWithAccount", PORTFOLIO, None),
    ("client-fx", "payment-fx-gross.xml", "2024-12-31", "2025-06-30", "client", "", "payment-rates.xml"),
    ("portfolio-fx-transfer", "transfer-in-before-out-next-day-fx.xml", "2024-06-30", "2024-07-03",
     "portfolio", PORTFOLIO, "payment-short-long-fx-rates.xml"),
]


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def runs(values):
    offsets = [index for index, value in enumerate(values) if index == 0 or value != values[index - 1]]
    return {"offsets": offsets, "minorUnits": [str(values[index]) for index in offsets]}


core_hash = sha256(CORE)
compiler_hash = sha256(ECJ)
if core_hash != upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"]:
    raise SystemExit("Unexpected original PP core SHA-256 checksum.")
if compiler_hash != upstream.COMPILER_SHA:
    raise SystemExit("Unexpected reference compiler SHA-256 checksum.")

classpath = os.pathsep.join(map(str, [CORE] + sorted(
    path for path in PLUGINS.glob("*.jar") if not path.name.startswith("name.abuchen.portfolio_")
)))
java = str(upstream.JAVA)
results = []
with TemporaryDirectory(prefix="pp-dashboard-client-series-") as classes:
    subprocess.run(
        [java, "-jar", str(ECJ), "-21", "-cp", classpath, "-d", classes, str(HARNESS)], check=True,
    )
    for case_id, filename, start, end, scope, entity, rates_filename in CASES:
        source = reference_url((filename))
        rates = reference_url((rates_filename)) if rates_filename else None
        args = [str(source), end, start, scope, entity] + ([str(rates)] if rates else [])
        original = json.loads(subprocess.check_output(
            [java, "-cp", os.pathsep.join([classes, classpath]), "DashboardClientSeriesOracle", *args],
            text=True,
        ))
        dates = original["dates"]
        first = date.fromisoformat(dates[0])
        if dates != [(first + timedelta(days=index)).isoformat() for index in range(len(dates))]:
            raise SystemExit(f"The original daily series has gaps in {case_id}.")
        if any(len(values) != len(dates) for values in original["series"].values()):
            raise SystemExit(f"The original daily series have different lengths in {case_id}.")
        results.append({
            "id": case_id, "input": filename, "inputSha256": sha256(source),
            "rates": rates_filename, "ratesSha256": sha256(rates) if rates else None,
            "fromDate": start, "endDate": end, "scope": scope, "entityId": entity or None,
            "firstDate": dates[0], "pointCount": len(dates),
            "series": {key: runs(values) for key, values in original["series"].items()},
        })

print(json.dumps({
    "provenance": {
        "engine": "Portfolio Performance", "version": upstream.VERSION,
        "sourceCommit": upstream.COMMIT,
        "coreJarSha256": core_hash, "compilerSha256": compiler_hash,
        "harnessSha256": sha256(HARNESS), "runnerSha256": sha256(Path(__file__)),
    },
    "representation": "Zero-based day indices start at firstDate. Each minorUnits value applies from its offset until the next change.",
    "cases": results,
}, ensure_ascii=False, indent=2))
