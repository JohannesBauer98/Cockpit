#!/usr/bin/env python3
"""Führt die unveränderte PP-Version 0.90.0 für alle öffentlichen TR-Belege aus."""
from datetime import datetime, timezone
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import os
import subprocess

oracle = Path(__file__).resolve().parent
root = next(path for path in oracle.parents if (path / "native/Package.swift").is_file())
reference = root / "reference/cases/pdf/traderepublic-complete"
plugins = Path(os.environ.get(
    "PP_PLUGINS", "/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins"))
java = Path(os.environ.get(
    "JAVA_HOME", str(plugins / "name.abuchen.zulu.jre.macosx.aarch64_21.0.5/jre/Contents/Home"))) / "bin/java"
compiler = Path(os.environ.get("PP_ECJ", str(root / ".local/oracle/ecj-3.39.0.jar")))
core = plugins / "name.abuchen.portfolio_0.90.0.jar"
harness = oracle / "PdfOracle.java"
files = sorted((reference / "fixtures").glob("*.txt"))
digest = lambda path: sha256(path.read_bytes()).hexdigest()
core_hash = "0b261b31c829ff4fff9c6fcbfe8bdf0cb93d517e9396684ad891589238c7cec8"
compiler_hash = "01f5a92ac19bb2b3bf85e295a68f2c73c264369109158b566ce9b490af982948"
if len(files) != 248 or digest(core) != core_hash or digest(compiler) != compiler_hash:
    raise SystemExit("Erwartet: 248 öffentliche Belege, geprüftes PP 0.90.0 und ECJ 3.39.0.")
classpath = os.pathsep.join(map(str, [core] + sorted(
    p for p in plugins.glob("*.jar") if not p.name.startswith("name.abuchen.portfolio_"))))
with TemporaryDirectory(prefix="tr-pp-oracle-") as temp:
    subprocess.run([str(java), "-jar", str(compiler), "-21", "-cp", classpath, "-d", temp, str(harness)], check=True)
    # Der lokale, nicht erreichbare Proxy erzwingt den originalen Offline-Pfad.
    original = subprocess.run([
        str(java), "-Duser.home=" + temp, "-Dhttps.proxyHost=127.0.0.1", "-Dhttps.proxyPort=1",
        "-cp", os.pathsep.join([temp, classpath]), "PdfOracle", "traderepublic", *map(str, files)],
        env={k: v for k, v in os.environ.items() if not k.startswith("PP_PDF_SECURITY_")},
        check=True, capture_output=True, text=True)
cases = json.loads(original.stdout)
if len(cases) != len(files):
    raise SystemExit("Unerwartete Fallzahl im Original.")
for case in cases:
    for tx in case["transactions"]:
        if tx["securityTicker"] is None:
            del tx["securityTicker"]
print(json.dumps({
    "bank": "traderepublic", "cases": cases,
    "provenance": {
        "existingSecurity": {"isin": None, "currency": None},
        "engine": "Portfolio Performance", "version": "0.90.0",
        "sourceCommit": "789cbb149c2d891d9c353dbac467a15f91e5890b",
        "coreJarSha256": core_hash, "harnessSha256": digest(harness), "compilerSha256": compiler_hash,
        "textDecoding": "UTF-8 replacement matching PP loadTestCase Scanner; original bytes hashed",
        "fixtures": [{"file": path.name, "sha256": digest(path)} for path in files],
        "executedAt": datetime.now(timezone.utc).isoformat(),
        "cryptoLookup": "Originaler Offline-Fallback ohne erreichbaren CoinGecko-Katalog"
    }}, ensure_ascii=False, indent=2))
