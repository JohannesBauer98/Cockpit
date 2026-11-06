#!/usr/bin/env python3
"""Prüft die nativen Berichts- und CSV-Ansichtsdaten ohne App-Fenster."""

import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
SOURCES = ROOT / "native" / "Sources"
VIEWS = SOURCES / "VermoegenApp" / "Views"
PP_SOURCE = ROOT / "work" / "pp-0.90.0"

widget_factory = PP_SOURCE / "name.abuchen.portfolio.ui/src/name/abuchen/portfolio/ui/views/dashboard/WidgetFactory.java"
if widget_factory.exists():
    original = set(re.findall(r"^    ([A-Z][A-Z_0-9]+)\(", widget_factory.read_text(), re.MULTILINE))
    catalog = (VIEWS / "DashboardCatalog.swift").read_text()
    section = catalog.split("enum DashboardDataSeriesKind", 1)[0]
    native = set(re.findall(r'^\s*case \w+ = "([A-Z][A-Z_0-9]+)"', section, re.MULTILINE))
    if original != native:
        raise SystemExit(f"Widget-Katalog stimmt nicht überein. Fehlend={original-native}, zusätzlich={native-original}.")
    print(f"Widget-Katalog stimmt mit {len(original)} PP-Kennungen überein.", flush=True)

sdk = Path("/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk")
if not sdk.exists():
    sdk = Path(subprocess.check_output(["xcrun", "--show-sdk-path"], text=True).strip())

architecture = platform.machine()
if architecture not in {"arm64", "x86_64"}:
    raise SystemExit(f"Nicht unterstützte macOS-Architektur: {architecture}")

with TemporaryDirectory(prefix="vermoegen-ui-check-") as temporary:
    temp = Path(temporary)
    snapshot = temp / "Sources"
    for folder in ("PortfolioCore", "PortfolioIO", "PortfolioMarketData", "PortfolioPersistence", "CSQLite", "VermoegenApp"):
        shutil.copytree(SOURCES / folder, snapshot / folder)
    snapshot_views = snapshot / "VermoegenApp" / "Views"
    main = temp / "main.swift"
    shutil.copy2(Path(__file__).with_name("main.swift"), main)
    app_checks = temp / "AppModelChecks.swift"
    shutil.copy2(Path(__file__).with_name("AppModelChecks.swift"), app_checks)
    transfer_checks = temp / "AppModelTransferChecks.swift"
    shutil.copy2(Path(__file__).with_name(transfer_checks.name), transfer_checks)
    security_csv_checks = temp / "AppModelSecurityCSVChecks.swift"
    shutil.copy2(Path(__file__).with_name(security_csv_checks.name), security_csv_checks)
    editor_checks = temp / "EditorSessionChecks.swift"
    shutil.copy2(Path(__file__).with_name(editor_checks.name), editor_checks)
    plan_checks = temp / "PlanPreviewChecks.swift"
    shutil.copy2(Path(__file__).with_name(plan_checks.name), plan_checks)
    pdf_detail_checks = temp / "PDFImportDetailChecks.swift"
    shutil.copy2(Path(__file__).with_name(pdf_detail_checks.name), pdf_detail_checks)
    replacement_checks = temp / "DocumentReplacementChecks.swift"
    shutil.copy2(Path(__file__).with_name(replacement_checks.name), replacement_checks)
    heatmap_checks = temp / "DashboardYearlyHeatmapChecks.swift"
    shutil.copy2(Path(__file__).with_name(heatmap_checks.name), heatmap_checks)
    monthly_checks = temp / "DashboardMonthlyHeatmapChecks.swift"
    shutil.copy2(Path(__file__).with_name(monthly_checks.name), monthly_checks)
    environment = dict(os.environ, CLANG_MODULE_CACHE_PATH=str(temp / "clang"))
    base = ["swiftc", "-swift-version", "6", "-sdk", str(sdk), "-target", f"{architecture}-apple-macos14.0", "-I", str(temp), "-L", str(temp), "-I", str(snapshot / "CSQLite")]

    def compile_swift(arguments: list[str]) -> None:
        subprocess.run(base + arguments, check=True, env=environment, cwd=ROOT)

    for module in ("PortfolioCore", "PortfolioIO", "PortfolioMarketData", "PortfolioPersistence"):
        files = [str(path) for path in sorted((snapshot / module).glob("*.swift"))]
        compile_swift([
            "-emit-library", "-static", "-emit-module", "-module-name", module,
            "-emit-module-path", str(temp / f"{module}.swiftmodule"),
            "-o", str(temp / f"lib{module}.a"),
        ] + files)

    files = (
        "Design.swift", "EditorDrafts.swift", "BookingContext.swift", "WorkbenchSearchIndex.swift", "SecurityDiscoveryRules.swift",
        "GroupWeightDraft.swift", "PlanPreviewSnapshot.swift",
        "BookingImportLaunch.swift", "BookingImportLabels.swift", "SecurityCSVImportPanel.swift", "PDFImportLoader.swift", "PDFImportReview.swift",
        "ReportAnalysisRequest.swift", "BookingJournal.swift", "RebalancingDraft.swift",
        "SecuritySelectionOperations.swift",
        "SecurityLedgerReport.swift", "LedgerDetailReport.swift", "SecurityNoteOperations.swift",
        "DividendPresentation.swift",
        "CurrencyHistory.swift", "TradeReportRows.swift", "RiskReturnSeries.swift",
        "TransactionMoneyDraft.swift", "PaymentsPresentation.swift",
        "DashboardCatalog.swift", "DashboardReports.swift", "DashboardClientSeriesSelection.swift",
        "DashboardProfileStyle.swift", "DashboardYearlyHeatmap.swift",
        "DashboardMonthlyHeatmap.swift", "DashboardMonthlyHeatmapReport.swift",
        "ChartProfileDraft.swift",
        "DashboardLayoutOperations.swift",
        "DashboardAdditionalReports.swift", "DashboardAttributesReports.swift",
        "DashboardCharts.swift", "PriceCSVOperations.swift", "PriceEditOperations.swift", "LatestQuoteDraft.swift",
        "SecurityAttributeEditor.swift",
    )
    executable = temp / "view-checks"
    compile_swift([str(snapshot_views / name) for name in files] + [
        str(snapshot / "VermoegenApp" / "ReportScopeSelection.swift"),
        str(snapshot / "VermoegenApp" / "AppModel.swift"),
        str(app_checks), str(replacement_checks), str(editor_checks), str(plan_checks), str(pdf_detail_checks), str(transfer_checks), str(security_csv_checks), str(heatmap_checks), str(monthly_checks), str(main), "-lPortfolioCore", "-lPortfolioIO", "-lPortfolioMarketData", "-lPortfolioPersistence", "-o", str(executable),
    ])
    subprocess.run([str(executable)], check=True, cwd=ROOT)
