#!/usr/bin/env python3
"""Read a native synthetic XML export using pinned PP and its AspectConfig.

Create work/experiments/dashboard-selection, then generate the input: PP_DASHBOARD_SELECTION_XML_OUTPUT="$PWD/work/experiments/dashboard-selection/selection.xml" python3 native/macOS/ViewChecks/check.py
"""
import upstream

import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
PLUGINS = upstream.PLUGINS
JAVA_HOME = upstream.JAVA_HOME
ECJ = upstream.COMPILER
CORE = PLUGINS / upstream.PIN["jars"]['name.abuchen.portfolio']["file"]
UI = PLUGINS / upstream.PIN["jars"]['name.abuchen.portfolio.ui']["file"]
HARNESS = ROOT / "tools/oracle/DashboardSelectionOracle.java"


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


if len(sys.argv) != 2:
    raise SystemExit(f"Usage: {sys.argv[0]} XML_EXPORT")
xml = Path(sys.argv[1])
expected_hashes = {
    CORE: upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"],
    UI: upstream.PIN["jars"]['name.abuchen.portfolio.ui']["sha256"],
    ECJ: upstream.COMPILER_SHA,
}
for path, expected in expected_hashes.items():
    if sha256(path) != expected:
        raise SystemExit(f"Unexpected SHA-256 checksum: {path}")
classpath = os.pathsep.join(map(str, [CORE, UI] + sorted(
    path for path in PLUGINS.glob("*.jar")
    if not path.name.startswith(("name.abuchen.portfolio_", "name.abuchen.portfolio.ui_"))
)))
java = str(upstream.JAVA)
with TemporaryDirectory(prefix="pp-dashboard-selection-") as classes:
    subprocess.run(
        [java, "-jar", str(ECJ), "-21", "-cp", classpath, "-d", classes, str(HARNESS)], check=True,
    )
    original = json.loads(subprocess.check_output(
        [java, "-cp", os.pathsep.join([classes, classpath]),
         "DashboardSelectionOracle", str(xml)],
        text=True,
    ))

print(json.dumps({
    "provenance": {
        "engine": "Portfolio Performance", "version": upstream.VERSION,
        "methods": ["ClientFactory.load", "ClientDataSeriesChartWidget.AspectConfig"],
        "coreJarSha256": expected_hashes[CORE], "uiJarSha256": expected_hashes[UI],
        "compilerSha256": expected_hashes[ECJ], "xmlSha256": sha256(xml),
        "harnessSha256": sha256(HARNESS), "runnerSha256": sha256(Path(__file__)),
    },
    **original,
}, ensure_ascii=False, indent=2))
