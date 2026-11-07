#!/usr/bin/env python3
"""Read public DAB statement text with the original PP 0.90.0 parser."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from reference_cases import ReferenceCase, reference_url, reference_glob

HERE = Path(__file__).resolve()
ROOT = next(path for path in HERE.parents if (path / "native" / "Package.swift").is_file())
PLUGINS = Path(os.environ.get("PP_PLUGINS", "/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins"))
JAVA_HOME = Path(os.environ.get("JAVA_HOME", str(
    PLUGINS / "name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home"
)))
CORE = PLUGINS / "name.abuchen.portfolio_0.90.0.jar"
COMPILER = Path(os.environ.get("PP_ECJ", str(ROOT / ".local/oracle/ecj-3.39.0.jar")))
HARNESS = HERE.with_name("DABPDFOracle.java")
CORE_SHA256 = "0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8"
COMPILER_SHA256 = "01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948"
folder = Path(sys.argv[1]) if len(sys.argv) > 1 else ReferenceCase('pdf/dab').directory
fixtures = sorted(folder.glob("*.txt"))
if not fixtures:
    raise SystemExit("No DAB statement text fixtures found.")

def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

for path, expected in ((CORE, CORE_SHA256), (COMPILER, COMPILER_SHA256)):
    if sha256(path) != expected:
        raise SystemExit(f"Unexpected SHA-256 checksum for {path.name}")

classpath = os.pathsep.join(map(str, [CORE] + sorted(
    p for p in PLUGINS.glob("*.jar") if not p.name.startswith("name.abuchen.portfolio_")
)))
java = str(JAVA_HOME / "bin/java")
with TemporaryDirectory(prefix="pp-dab-pdf-") as classes:
    subprocess.run(
        [java, "-jar", str(COMPILER), "-21", "-cp", classpath, "-d", classes, str(HARNESS)],
        check=True,
    )
    cases = json.loads(subprocess.check_output(
        [java, "-Duser.language=de", "-Duser.country=DE", "-cp", os.pathsep.join([classes, classpath]),
         "DABPDFOracle", *map(str, fixtures)],
        text=True,
    ))

print(json.dumps({
    "bank": "dab",
    "cases": cases,
    "provenance": {
        "engine": "Portfolio Performance",
        "version": "0.90.0",
        "sourceCommit": "789cbb149c2d891d9c353dbac467a15f91e5890b",
        "originalClass": "name.abuchen.portfolio.datatransfer.pdf.DABPDFExtractor",
        "coreJarSha256": CORE_SHA256,
        "compilerSha256": COMPILER_SHA256,
        "harnessSha256": sha256(HARNESS),
        "runnerSha256": sha256(HERE),
        "fixtureLicense": "EPL-1.0",
        "textDecoding": "UTF-8 with replacement characters as in the PP test parser. SHA-256 covers the original bytes.",
        "fixtures": [{"file": path.name, "sha256": sha256(path)} for path in fixtures],
    },
}, ensure_ascii=False, indent=2, sort_keys=True))
