#!/usr/bin/env python3
"""Check active and inactive assets using the pinned pinned PP JAR."""
import upstream

from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
import hashlib
import json
import os
import subprocess

root = Path(__file__).resolve().parents[2]
plugins = upstream.PLUGINS
runtime = upstream.JAVA_HOME
java = str(upstream.JAVA)
core = plugins / upstream.PIN["jars"]['name.abuchen.portfolio']["file"]
compiler = upstream.COMPILER
harness = Path(__file__).with_name("AssetVisibilityOracle.java")


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


for path, expected in [
    (core, upstream.PIN["jars"]['name.abuchen.portfolio']["sha256"]),
    (compiler, upstream.COMPILER_SHA),
]:
    if sha(path) != expected:
        raise SystemExit(f"Unexpected checksum: {path}")

dependencies = sorted(path for path in plugins.glob("*.jar") if not path.name.startswith("name.abuchen.portfolio_"))
classpath = os.pathsep.join(map(str, [core, *dependencies]))
with TemporaryDirectory(prefix="pp-asset-visibility-") as classes:
    subprocess.run([java, "-jar", compiler, "-21", "-cp", classpath, "-d", classes, harness], check=True)
    cases = json.loads(subprocess.check_output(
        [java, "-cp", classes + os.pathsep + classpath, "AssetVisibilityOracle"], text=True))

print(json.dumps({
    "cases": cases,
    "provenance": {
        "sourceCommit": upstream.COMMIT,
        "engine": f"PP {upstream.VERSION} Client.getActiveSecurities, getActiveAccounts, getActivePortfolios, getSecurities, getAccounts and getPortfolios",
        "coreJarSha256": sha(core),
        "compilerSha256": sha(compiler),
        "harnessSha256": sha(harness),
        "runnerSha256": sha(Path(__file__)),
        "executedAtUTC": datetime.now(timezone.utc).isoformat(),
        "limits": "Synthetic active and inactive securities, accounts, and portfolios. The check reads the PP model lists without opening the UI."
    },
}, indent=2, ensure_ascii=False))
