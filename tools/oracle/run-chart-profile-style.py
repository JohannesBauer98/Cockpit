#!/usr/bin/env python3
"""Generate style references using PP 0.90.0 DataSeriesSerializer without opening an SWT window."""

import hashlib
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
PLUGINS = Path(os.environ.get("PP_PLUGINS", "/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins"))
JAVA_HOME = Path(os.environ.get(
    "JAVA_HOME",
    str(PLUGINS / "name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home"),
))
ECJ = Path(os.environ.get("PP_ECJ", str(ROOT / ".local/oracle/ecj-3.39.0.jar")))
HARNESS = ROOT / "tools/oracle/ChartProfileStyleOracle.java"
JARS = {
    "core": ("name.abuchen.portfolio_0.90.0.jar",
             "0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8"),
    "ui": ("name.abuchen.portfolio.ui_0.90.0.jar",
           "8678e8a1fc738a426ca0d5bdb7db59017df3184621184c9ad81e843c8c886587"),
    "swtChart": ("org.eclipse.swtchart_1.1.0.202511241716.jar",
                 "39ffad377a8f0fb3a146a769226b98dd96d6ee759791384ef81f2966b453c633"),
    "swtCocoa": ("org.eclipse.swt.cocoa.macosx.aarch64_3.134.0.v20260625-0614.jar",
                 "a728b912de919d4a96b27ec03b819edc9c92ba12d4991e7e55486d46db1af096"),
}
COMPILER_SHA = "01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948"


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
java = str(JAVA_HOME / "bin/java")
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
        "engine": "Portfolio Performance", "version": "0.90.0",
        "sourceCommit": "789cbb149c2d891d9c353dbac467a15f91e5890b",
        "jarSha256": {label: sha for label, (_, sha) in JARS.items()},
        "compilerSha256": COMPILER_SHA,
        "harnessSha256": sha256(HARNESS), "runnerSha256": sha256(Path(__file__)),
    },
    "scope": "Original style deserialization using synthetic RGB values. SWT pixel output is outside this check.",
    **original,
}, ensure_ascii=False, indent=2))
