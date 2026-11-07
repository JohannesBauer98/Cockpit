#!/usr/bin/env python3
"""Read the heatmap table from the original pinned PP widget."""
import upstream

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
HARNESS = ROOT / "tools/oracle/DashboardYearlyHeatmapOracle.java"
JARS = {
    upstream.PIN["jars"]['name.abuchen.portfolio']["file"]: upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"],
    upstream.PIN["jars"]['name.abuchen.portfolio.ui']["file"]: upstream.PIN["jars"]['name.abuchen.portfolio.ui']["sha256"],
}
COMPILER_SHA = upstream.COMPILER_SHA
CLIENT = "Client-totals"
ACCOUNT = "Account22222222-2222-4222-8222-222222222222"
PORTFOLIO = "Portfolio33333333-3333-4333-8333-333333333333"
SECURITY = "Security11111111-1111-4111-8111-111111111111"
LAYOUT = "STANDARD_DEVIATION,SUM,GEOMETRIC_MEAN"
STYLE = ";#147d73;SOLID;false;2;false;#147d73"
CASES = [
    ("multiple", "payments-charges.xml", "2024-07-15", "2025-06-15", [ACCOUNT, CLIENT, PORTFOLIO, "[+]" + PORTFOLIO, SECURITY], LAYOUT, "client"),
    ("default", "payments-charges.xml", "2024-12-31", "2025-01-01", None, None, "client"),
    ("weighted", "payments-charges.xml", "2024-12-31", "2026-01-03", [CLIENT], LAYOUT, "weighted"),
    ("benchmark", "benchmark-late.xml", "2024-12-31", "2025-01-01", ["[b]" + SECURITY, CLIENT], LAYOUT, "client"),
    ("repeated-series", "payments-charges.xml", "2024-12-31", "2025-06-15", [CLIENT, ACCOUNT, CLIENT], "GEOMETRIC_MEAN", "client"),
    ("benchmark-no-history", "benchmark-late.xml", "2023-12-31", "2024-06-15", ["[b]" + SECURITY], None, "client"),
]


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


for jar, expected in JARS.items():
    if sha256(PLUGINS / jar) != expected:
        raise SystemExit(f"Unexpected SHA-256 checksum: {jar}")
if sha256(ECJ) != COMPILER_SHA:
    raise SystemExit("Unexpected compiler SHA-256 checksum.")

classpath = os.pathsep.join(map(str, [PLUGINS / jar for jar in JARS] + sorted(
    path for path in PLUGINS.glob("*.jar")
    if not path.name.startswith(("name.abuchen.portfolio_", "name.abuchen.portfolio.ui_"))
)))
java = str(upstream.JAVA)
results = []
with TemporaryDirectory(prefix="pp-dashboard-yearly-heatmap-") as classes:
    subprocess.run([java, "-jar", str(ECJ), "-21", "-cp", classpath, "-d", classes, str(HARNESS)], check=True)
    for case_id, filename, start, end, ids, layout, scope in CASES:
        source = reference_url((filename))
        wire = ",".join(identifier + STYLE for identifier in ids) if ids else None
        original = json.loads(subprocess.check_output(
            [java, "-cp", os.pathsep.join([classes, classpath]), "DashboardYearlyHeatmapOracle",
             str(source), start, end, wire or "-", layout or "-", scope],
            text=True,
        ))
        results.append({
            "id": case_id, "input": filename, "inputSha256": sha256(source), "fromDate": start,
            "endDate": end, "scope": scope, "wire": wire, "layout": layout,
            "seriesIds": ids or [CLIENT], "headers": original["headers"],
            "rows": [{"label": row["label"], "values": row["values"]} for row in original["rows"]],
        })

print(json.dumps({
    "provenance": {
        "engine": "Portfolio Performance", "version": upstream.VERSION,
        "sourceCommit": upstream.COMMIT,
        "jarSha256": JARS, "compilerSha256": COMPILER_SHA,
        "harnessSha256": sha256(HARNESS), "runnerSha256": sha256(Path(__file__)),
    },
    "representation": "Original HeatmapModel cells contain return ratios. The registry uses public synthetic fixtures. The SWT view is outside this check.",
    "cases": results,
}, ensure_ascii=False, indent=2))
