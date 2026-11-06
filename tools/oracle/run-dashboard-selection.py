#!/usr/bin/env python3
"""Liest den nativen synthetischen XML-Export mit PP 0.90.0 und dessen AspectConfig.

Eingabe erzeugen: PP_DASHBOARD_SELECTION_XML_OUTPUT="$PWD/work/selection.xml" python3 native/UITests/check.py
"""

import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
PLUGINS = Path(os.environ.get("PP_PLUGINS", "/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins"))
JAVA_HOME = Path(os.environ.get(
    "JAVA_HOME",
    str(PLUGINS / "name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home"),
))
ECJ = Path(os.environ.get("PP_ECJ", str(ROOT / ".local/oracle/ecj-3.39.0.jar")))
CORE = PLUGINS / "name.abuchen.portfolio_0.90.0.jar"
UI = PLUGINS / "name.abuchen.portfolio.ui_0.90.0.jar"
HARNESS = ROOT / "tools/oracle/DashboardSelectionOracle.java"


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


if len(sys.argv) != 2:
    raise SystemExit(f"Aufruf: {sys.argv[0]} XML-Export")
xml = Path(sys.argv[1])
expected_hashes = {
    CORE: "0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8",
    UI: "8678e8a1fc738a426ca0d5bdb7db59017df3184621184c9ad81e843c8c886587",
    ECJ: "01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948",
}
for path, expected in expected_hashes.items():
    if sha256(path) != expected:
        raise SystemExit(f"Unerwartete SHA256-Prüfsumme: {path}")
classpath = os.pathsep.join(map(str, [CORE, UI] + sorted(
    path for path in PLUGINS.glob("*.jar")
    if not path.name.startswith(("name.abuchen.portfolio_", "name.abuchen.portfolio.ui_"))
)))
java = str(JAVA_HOME / "bin/java")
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
        "engine": "Portfolio Performance", "version": "0.90.0",
        "methods": ["ClientFactory.load", "ClientDataSeriesChartWidget.AspectConfig"],
        "coreJarSha256": expected_hashes[CORE], "uiJarSha256": expected_hashes[UI],
        "compilerSha256": expected_hashes[ECJ], "xmlSha256": sha256(xml),
        "harnessSha256": sha256(HARNESS), "runnerSha256": sha256(Path(__file__)),
    },
    **original,
}, ensure_ascii=False, indent=2))
