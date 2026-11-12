"""Validation and execution shared by standalone and combined Mac checks."""
import re
import subprocess
import sys

from native_toolchain import ROOT
from oracle.upstream import VERSION as PP_VERSION


def check_upstream_dashboard_catalog() -> None:
    source = ROOT / f"work/pp-{PP_VERSION}/name.abuchen.portfolio.ui/src/name/abuchen/portfolio/ui/views/dashboard/WidgetFactory.java"
    if not source.is_file():
        return
    upstream = set(re.findall(r"^    ([A-Z][A-Z_0-9]+)\(", source.read_text(), re.MULTILINE))
    catalog = ROOT / "src/Shared/App/AppPresentation/Dashboards/DashboardCatalog.swift"
    section = catalog.read_text().split("enum DashboardDataSeriesKind", 1)[0]
    native = set(re.findall(r'^\s*case \w+ = "([A-Z][A-Z_0-9]+)"', section, re.MULTILINE))
    if upstream != native:
        raise SystemExit(
            f"Dashboard widget catalog differs. Missing: {upstream - native}. Extra: {native - upstream}."
        )
    print(f"Dashboard widget catalog matches {len(upstream)} upstream identifiers.", flush=True)


def validate_inputs(*, native=True, views=True, environment=None):
    scripts = ['tools/generate-reference-catalog.py', 'tools/generate-pdf-registry.py']
    if native:
        scripts.append('tools/generate-check-registry.py')
    if views:
        scripts.append('tools/generate-view-registry.py')
    for script in scripts:
        subprocess.run([sys.executable, str(ROOT / script), '--check'], check=True, env=environment)
    if views:
        subprocess.run([sys.executable, str(ROOT / 'tools/check-app-boundaries.py')], check=True, env=environment)
        check_upstream_dashboard_catalog()


def run_native_checks(directory, environment):
    subprocess.run([str(directory / 'PortfolioChecks')], check=True, env=environment, cwd=ROOT)


def run_view_checks(directory, environment):
    for arguments in (
        ['--check-fresh-language'],
        ['-interfaceLanguage', 'de'],
        ['-interfaceLanguage', 'en', '--check-english'],
    ):
        subprocess.run([str(directory / 'PortfolioViewChecks'), *arguments],
                       check=True, env=environment, cwd=ROOT)
