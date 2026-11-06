#!/usr/bin/env python3
"""Prüft aktive und inaktive Stammdaten im gepinnten PP-0.90.0-JAR."""

from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
import hashlib
import json
import os
import subprocess

root = Path(__file__).resolve().parents[2]
plugins = Path(os.environ.get("PP_PLUGINS", "/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins"))
runtime = plugins / "name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home"
java = Path(os.environ.get("JAVA_HOME", str(runtime))) / "bin/java"
core = plugins / "name.abuchen.portfolio_0.90.0.jar"
compiler = Path(os.environ.get("PP_ECJ", str(root / ".local/oracle/ecj-3.39.0.jar")))
harness = Path(__file__).with_name("AssetVisibilityOracle.java")


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


for path, expected in [
    (core, "0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8"),
    (compiler, "01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948"),
]:
    if sha(path) != expected:
        raise SystemExit(f"Unerwartete Prüfsumme: {path}")

dependencies = sorted(path for path in plugins.glob("*.jar") if not path.name.startswith("name.abuchen.portfolio_"))
classpath = os.pathsep.join(map(str, [core, *dependencies]))
with TemporaryDirectory(prefix="pp-asset-visibility-") as classes:
    subprocess.run([java, "-jar", compiler, "-21", "-cp", classpath, "-d", classes, harness], check=True)
    cases = json.loads(subprocess.check_output(
        [java, "-cp", classes + os.pathsep + classpath, "AssetVisibilityOracle"], text=True))

print(json.dumps({
    "cases": cases,
    "provenance": {
        "sourceCommit": "789cbb149c2d891d9c353dbac467a15f91e5890b",
        "engine": "PP 0.90.0 Client.getActiveSecurities, getActiveAccounts, getActivePortfolios, getSecurities, getAccounts und getPortfolios",
        "coreJarSha256": sha(core),
        "compilerSha256": sha(compiler),
        "harnessSha256": sha(harness),
        "runnerSha256": sha(Path(__file__)),
        "executedAtUTC": datetime.now(timezone.utc).isoformat(),
        "limits": "Synthetische Stammdaten mit aktiven und inaktiven Wertpapieren, Konten und Depots. Der Lauf prüft die PP-Modelllisten ohne PP-Oberfläche."
    },
}, indent=2, ensure_ascii=False))
