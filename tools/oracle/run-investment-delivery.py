#!/usr/bin/env python3
"""Generate independent reference values for the investment heatmap and delivery reversal."""

import argparse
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
JARS = {
    "name.abuchen.portfolio_0.90.0.jar": "0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8",
    "name.abuchen.portfolio.ui_0.90.0.jar": "8678e8a1fc738a426ca0d5bdb7db59017df3184621184c9ad81e843c8c886587",
}
COMPILER_SHA = "01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948"
CASES = [
    ("standard", "payments-charges.xml", "2025-01-15", "2025-06-15", None, None, None, "client"),
    ("brutto", "payments-charges.xml", "2025-01-15", "2025-06-15", None, "GROSS", "AVERAGE", "client"),
    ("zugaenge", "payments-charges.xml", "2024-12-15", "2025-06-15", "INVESTMENTS", None, "AVERAGE", "client"),
    ("depot-uebertrag", "dashboard-investment-transfer.xml", "2024-06-30", "2024-07-05", None, None, "AVERAGE", "portfolio"),
    ("alle-depots", "dashboard-investment-transfer.xml", "2024-06-30", "2024-07-05", None, None, "AVERAGE", "client"),
    ("anteilig", "dashboard-investment-transfer.xml", "2024-06-30", "2024-08-01", None, "GROSS", "AVERAGE", "weighted"),
    ("historisches-fx", "payment-fx.xml", "2025-01-15", "2025-06-15", None, "GROSS", "AVERAGE", "client"),
    ("monatsende", "payments-charges.xml", "2025-06-30", "2025-06-30", None, None, "AVERAGE", "client"),
]


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("mode", choices=["delivery", "heatmap"])
args = parser.parse_args()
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
name = "DeliveryReversalOracle" if args.mode == "delivery" else "DashboardInvestmentHeatmapOracle"
harness = ROOT / "tools/oracle" / (name + ".java")
with TemporaryDirectory(prefix="pp-investment-delivery-") as classes:
    subprocess.run([java, "-jar", str(ECJ), "-21", "-cp", classpath, "-d", classes, str(harness)], check=True)
    command = [java, "-Duser.language=en", "-Duser.country=US", "-cp", classes + os.pathsep + classpath, name]
    if args.mode == "delivery":
        results = json.loads(subprocess.check_output(command, text=True))
    else:
        results = []
        for case, filename, start, end, mode, amount, layout, scope in CASES:
            source = reference_url((filename))
            original = json.loads(subprocess.check_output(
                command + [str(source), start, end, mode or "-", amount or "-", layout or "-", scope], text=True,
            ))
            results.append({
                "id": case, "input": filename, "inputSha256": sha256(source), "fromDate": start,
                "endDate": end, "scope": scope, "earningType": mode, "netGross": amount,
                "layout": layout, **original,
            })

print(json.dumps({
    "provenance": {
        "engine": "Portfolio Performance", "version": "0.90.0",
        "sourceCommit": "789cbb149c2d891d9c353dbac467a15f91e5890b",
        "jarSha256": JARS, "compilerSha256": COMPILER_SHA,
        "harnessSha256": sha256(harness), "runnerSha256": sha256(Path(__file__)),
    },
    "cases": results,
}, ensure_ascii=False, indent=2))
