"""Versioned PP toolchain configuration shared by independent runners.

PP_UPSTREAM_PIN selects a separate candidate manifest without weakening the
baseline checks. PP_PLUGINS, JAVA_HOME and PP_ECJ support Linux reference jobs.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil

ROOT = Path(__file__).resolve().parents[2]


def read_pin(path):
    pin = json.loads(Path(path).read_text())
    if pin['repository'] != 'portfolio-performance/portfolio':
        raise ValueError('Unexpected upstream repository')
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", pin["version"]) or not re.fullmatch(r"[a-f0-9]{40}", pin["sourceCommit"]):
        raise ValueError("Invalid PP release pin")
    for record in [*pin["jars"].values(), pin["compiler"]]:
        if not re.fullmatch(r"[a-f0-9]{64}", record["sha256"]):
            raise ValueError("Invalid toolchain SHA-256")
        if "file" in record and (Path(record["file"]).name != record["file"] or not record["file"].endswith(".jar")):
            raise ValueError("Invalid pinned JAR filename")
    if type(pin["autoGo"]) is not bool:
        raise ValueError("autoGo must be boolean")
    for key in ['name.abuchen.portfolio', 'name.abuchen.portfolio.ui']:
        if pin['jars'][key]['file'] != f'{key}_{pin["version"]}.jar':
            raise ValueError('Pinned core/UI JAR version differs from the release')
    return pin


PIN = read_pin(os.environ.get("PP_UPSTREAM_PIN", Path(__file__).with_name("upstream.json")))
VERSION, COMMIT = PIN["version"], PIN["sourceCommit"]
CORE_SHA = PIN["jars"]["name.abuchen.portfolio"]["sha256"]
COMPILER_SHA = PIN["compiler"]["sha256"]
PLUGINS = Path(os.environ.get("PP_PLUGINS", "/Applications/PortfolioPerformance.app/Contents/Eclipse/plugins"))
COMPILER = Path(os.environ.get("PP_ECJ", ROOT / f'.local/oracle/ecj-{PIN["compiler"]["version"]}.jar'))
_runtimes = sorted(PLUGINS.glob("name.abuchen.zulu.jre.macosx.*/jre/Contents/Home"))
JAVA_HOME = Path(os.environ.get("JAVA_HOME", str(_runtimes[-1]) if _runtimes else "/usr"))
JAVA = JAVA_HOME / "bin/java"


def provenance():
    return {"version": VERSION, "sourceCommit": COMMIT, "coreJarSha256": CORE_SHA}


def verify(path, expected):
    if hashlib.sha256(Path(path).read_bytes()).hexdigest() != expected:
        raise ValueError(f"Unexpected checksum: {path}")


def verify_toolchain():
    for record in PIN["jars"].values():
        verify(PLUGINS / record["file"], record["sha256"])
    verify(COMPILER, COMPILER_SHA)
