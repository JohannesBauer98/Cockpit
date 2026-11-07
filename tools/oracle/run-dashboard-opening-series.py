#!/usr/bin/env python3
"""Run six inclusive-opening-day series with the pinned original PP core."""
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
    reference_url(('payments-charges.xml')): "9ead74cd6223dc8f7676940b91d70e7fb49ef70a921601e8c598b592c74a4d59",
    reference_url(('payment-fx-gross.xml')): "f4485c8659b4846b28558f37761cff803f40f662d19c9264927833a8ae1e9f54",
    reference_url(('payment-rates.xml')): "a9e9e310f8ced2c1ba80fa986452c0fe65efff27f68ae29aa4109893edb25c80",
}
CASES = [
    ("client", "2025-01-01", "payments-charges.xml", "client", "", None),
    ("client", "2025-06-04", "payments-charges.xml", "client", "", None),
    ("client", "2025-06-01", "payments-charges.xml", "client", "", None),
    ("account", "2025-01-02", "payments-charges.xml", "account", "22222222-2222-4222-8222-222222222222", None),
    ("portfolio", "2025-01-02", "payments-charges.xml", "portfolio", "33333333-3333-4333-8333-333333333333", None),
    ("fx", "2025-01-02", "payment-fx-gross.xml", "client", "", "payment-rates.xml"),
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
        args = [str(source), "2025-06-30", start, scope, entity] + ([str(rates)] if rates else [])
        result = json.loads(subprocess.check_output([java, "-cp", classes + os.pathsep + classpath, "DashboardClientSeriesOracle", *args], text=True))
        result.update(start=start, scope=name, fixtureSha256=sha256(source), ratesSha256=sha256(rates) if rates else None)
        cases.append(result)
print(json.dumps({
    "provenance": {"coreSha256": sha256(CORE), "compilerSha256": sha256(COMPILER),
                   "harnessSha256": sha256(HARNESS), "runnerSha256": sha256(Path(__file__)),
                   "executedAtUTC": datetime.now(timezone.utc).isoformat()},
    "cases": cases,
}, ensure_ascii=False, indent=2))
