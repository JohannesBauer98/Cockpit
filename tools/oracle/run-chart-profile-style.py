#!/usr/bin/env python3
"""Generate style references using pinned PP DataSeriesSerializer without opening an SWT window."""
import upstream

import hashlib
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
PLUGINS = upstream.PLUGINS
JAVA_HOME = upstream.JAVA_HOME
ECJ = upstream.COMPILER
HARNESS = ROOT / "tools/oracle/ChartProfileStyleOracle.java"
JARS = {
    "core": (upstream.PIN["jars"]['name.abuchen.portfolio']["file"],
             upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"]),
    "ui": (upstream.PIN["jars"]['name.abuchen.portfolio.ui']["file"],
           upstream.PIN["jars"]['name.abuchen.portfolio.ui']["sha256"]),
    "swtChart": (upstream.PIN["jars"]['swtChart']["file"],
                 upstream.PIN["jars"]['swtChart']["sha256"]),
    "swtCocoa": (upstream.PIN["jars"]['swtCocoa']["file"],
                 upstream.PIN["jars"]['swtCocoa']["sha256"]),
}
COMPILER_SHA = upstream.COMPILER_SHA


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


dependencies = [PLUGINS / name for name, _ in JARS.values()]
hashes = {PLUGINS / name: sha for name, sha in JARS.values()}
hashes[ECJ] = COMPILER_SHA
for path, expected in hashes.items():
    if sha256(path) != expected:
        raise SystemExit(f"Unexpected SHA-256 checksum: {path}")

classpath = os.pathsep.join(map(str, dependencies + sorted(
    path for path in PLUGINS.glob("*.jar")
    if path.name.startswith(("com.google.gson_", "org.eclipse.osgi_"))
)))
java = str(upstream.JAVA)
with TemporaryDirectory(prefix="pp-chart-style-oracle-") as classes:
    subprocess.run(
        [java, "-jar", str(ECJ), "-21", "-cp", classpath, "-d", classes, str(HARNESS)], check=True,
    )
    original = json.loads(subprocess.check_output(
        [java, "-cp", os.pathsep.join([classes, classpath]), "ChartProfileStyleOracle"],
        text=True,
    ))

print(json.dumps({
    "provenance": {
        "engine": "Portfolio Performance", "version": upstream.VERSION,
        "sourceCommit": upstream.COMMIT,
        "jarSha256": {label: sha for label, (_, sha) in JARS.items()},
        "compilerSha256": COMPILER_SHA,
        "harnessSha256": sha256(HARNESS), "runnerSha256": sha256(Path(__file__)),
    },
    "scope": "Original style deserialization using synthetic RGB values. SWT pixel output is outside this check.",
    **original,
}, ensure_ascii=False, indent=2))
