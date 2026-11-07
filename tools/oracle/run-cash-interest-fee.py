#!/usr/bin/env python3
"""Run four interest-fee cases with the pinned original PP core."""
from datetime import datetime, timezone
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
JAVA_HOME = Path(os.environ.get("JAVA_HOME", str(PLUGINS / "name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home")))
CORE = PLUGINS / "name.abuchen.portfolio_0.90.0.jar"
COMPILER = Path(os.environ.get("PP_ECJ", str(ROOT / ".local/oracle/ecj-3.39.0.jar")))
HARNESS = ROOT / "tools/oracle/DashboardClientSeriesOracle.java"
EXPECTED = {
    CORE: "0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8",
    COMPILER: "01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948",
    reference_url(('cash-interest-fee.xml')): "778d68f4998fef0582fdc9f5978d81195c683188db1035ce18305c83af793b77",
    reference_url(('cash-interest-fee-fx.xml')): "c2fec60f0f630f4b8691797caf24d6b8051225128dd39437cb21b4c335ef042e",
    reference_url(('cash-interest-fee-rates.xml')): "28c84c895fbb32c7c776726fe6db99e16762eb0e605952669f57e904d662e54f",
}
CASES = [
    ("client", "2025-06-02", "cash-interest-fee.xml", "client", "", None),
    ("opening", "2025-06-03", "cash-interest-fee.xml", "client", "", None),
    ("account", "2025-06-02", "cash-interest-fee.xml", "account", "22222222-2222-4222-8222-222222222222", None),
    ("fx", "2025-06-02", "cash-interest-fee-fx.xml", "client", "", "cash-interest-fee-rates.xml"),
]

def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

for path, expected in EXPECTED.items():
    if sha256(path) != expected:
        raise SystemExit(f"Checksum mismatch: {path}")
classpath = os.pathsep.join(map(str, [CORE] + sorted(p for p in PLUGINS.glob("*.jar") if not p.name.startswith("name.abuchen.portfolio_"))))
java = str(JAVA_HOME / "bin/java")
cases = []
with TemporaryDirectory(prefix="pp-dashboard-opening-") as classes:
    subprocess.run([java, "-jar", str(COMPILER), "-21", "-cp", classpath, "-d", classes, str(HARNESS)], check=True)
    for name, start, filename, scope, entity, ratefile in CASES:
        source = reference_url((filename))
        rates = reference_url((ratefile)) if ratefile else None
        args = [str(source), "2025-06-04", start, scope, entity] + ([str(rates)] if rates else [])
        result = json.loads(subprocess.check_output([java, "-cp", classes + os.pathsep + classpath, "DashboardClientSeriesOracle", *args], text=True))
        result.update(start=start, scope=name, fixtureSha256=sha256(source), ratesSha256=sha256(rates) if rates else None)
        cases.append(result)
print(json.dumps({
    "provenance": {"coreSha256": sha256(CORE), "compilerSha256": sha256(COMPILER),
                   "harnessSha256": sha256(HARNESS), "runnerSha256": sha256(Path(__file__)),
                   "executedAtUTC": datetime.now(timezone.utc).isoformat()},
    "cases": cases,
}, ensure_ascii=False, indent=2))
