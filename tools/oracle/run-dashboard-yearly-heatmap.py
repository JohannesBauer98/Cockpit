#!/usr/bin/env python3
"""Read the heatmap table from the original PP 0.90.0 widget."""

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
PLUGINS = Path(os.environ.get("PP_PLUGINS", "/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins"))
JAVA_HOME = Path(os.environ.get(
    "JAVA_HOME",
    str(PLUGINS / "name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home"),
))
ECJ = Path(os.environ.get("PP_ECJ", str(ROOT / ".local/oracle/ecj-3.39.0.jar")))
HARNESS = ROOT / "tools/oracle/DashboardYearlyHeatmapOracle.java"
JARS = {
    "name.abuchen.portfolio_0.90.0.jar": "0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8",
    "name.abuchen.portfolio.ui_0.90.0.jar": "8678e8a1fc738a426ca0d5bdb7db59017df3184621184c9ad81e843c8c886587",
}
COMPILER_SHA = "01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948"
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
java = str(JAVA_HOME / "bin/java")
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
        "engine": "Portfolio Performance", "version": "0.90.0",
        "sourceCommit": "789cbb149c2d891d9c353dbac467a15f91e5890b",
        "jarSha256": JARS, "compilerSha256": COMPILER_SHA,
        "harnessSha256": sha256(HARNESS), "runnerSha256": sha256(Path(__file__)),
    },
    "representation": "Original HeatmapModel cells contain return ratios. The registry uses public synthetic fixtures. The SWT view is outside this check.",
    "cases": results,
}, ensure_ascii=False, indent=2))
