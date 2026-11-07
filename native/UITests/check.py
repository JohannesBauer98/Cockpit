#!/usr/bin/env python3
"""Run the view and application-model checks against the same SwiftPM module as the app."""

import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
from native_toolchain import ROOT, macos_sdk, swift_environment, swiftpm_command
from oracle.upstream import VERSION as PP_VERSION


def check_upstream_dashboard_catalog() -> None:
    source = ROOT / f"work/pp-{PP_VERSION}/name.abuchen.portfolio.ui/src/name/abuchen/portfolio/ui/views/dashboard/WidgetFactory.java"
    if not source.is_file():
        return
    upstream = set(re.findall(r"^    ([A-Z][A-Z_0-9]+)\(", source.read_text(), re.MULTILINE))
    catalog = ROOT / "native/Sources/CockpitApp/DesignSystem/Components/Dashboards/DashboardCatalog.swift"
    section = catalog.read_text().split("enum DashboardDataSeriesKind", 1)[0]
    native = set(re.findall(r'^\s*case \w+ = "([A-Z][A-Z_0-9]+)"', section, re.MULTILINE))
    if upstream != native:
        raise SystemExit(
            f"Dashboard widget catalog differs. Missing: {upstream - native}. Extra: {native - upstream}."
        )
    print(f"Dashboard widget catalog matches {len(upstream)} upstream identifiers.", flush=True)


def main() -> None:
    subprocess.run([sys.executable, str(ROOT / "tools/generate-view-registry.py"), "--check"], check=True)
    subprocess.run([sys.executable, str(ROOT / "tools/generate-reference-catalog.py"), "--check"], check=True)
    subprocess.run([sys.executable, str(ROOT / "tools/generate-pdf-registry.py"), "--check"], check=True)
    subprocess.run([sys.executable, str(ROOT / "tools/check-app-boundaries.py")], check=True)
    check_upstream_dashboard_catalog()
    command = swiftpm_command("build", macos_sdk()) + ["-c", "debug"]
    environment = swift_environment()
    subprocess.run(command + ["--product", "PortfolioViewChecks"], check=True, env=environment, cwd=ROOT)
    binary_directory = Path(subprocess.check_output(
        command + ["--show-bin-path"], env=environment, text=True, cwd=ROOT
    ).strip().splitlines()[-1])
    executable = binary_directory / "PortfolioViewChecks"
    for arguments in (
        ["--check-fresh-language"],
        ["-interfaceLanguage", "de"],
        ["-interfaceLanguage", "en", "--check-english"],
    ):
        subprocess.run([str(executable)] + arguments, check=True, env=environment, cwd=ROOT)


if __name__ == "__main__":
    main()
