import ReferenceCases
@testable import CockpitApp
import CoreGraphics
import CoreText
import Foundation
import PortfolioCore
import PortfolioIO
import PortfolioMarketData
import PortfolioPersistence

@MainActor func checkSavedChartProfileEditor() throws {
  let id = "10000000-0000-4000-8000-000000000002"
  let copyID = "10000000-0000-4000-8000-000000000003"
  var workspace = PortfolioDocument(
    securities: [security], accounts: [account], portfolios: [portfolio], transactions: [deposit])
  var profile = ChartProfileDraft.create(.performance, name: " Vergleich ", id: id)
  try ChartProfileDraft.add("[b]Securityb", to: &profile, in: workspace)
  let additions = chartProfileSeries(profile)
  try require(
    additions.map(\.id) == ["Client-totals", "[b]Securityb"]
      && additions.allSatisfy { $0.fields.count == 7 && $0.visible == true },
    "A native project creates the original wire fields for portfolios and benchmarks")
  try ChartProfileDraft.move(1, offset: -1, in: &profile, document: workspace)
  try require(
    chartProfileSeries(profile).map(\.raw) == additions.reversed().map(\.raw),
    "Reordering preserves format and style data")
  try ChartProfileDraft.setVisibility(false, at: 1, in: &profile, document: workspace)
  let hidden = chartProfileSeries(profile)
  try require(
    hidden[0] == additions[1] && hidden[1].visible == false
      && hidden[1].fields.enumerated().filter { $0.offset != 5 }.map(\.element)
        == additions[0].fields.enumerated().filter { $0.offset != 5 }.map(\.element),
    "Changing visibility writes only the selected series field")
  let copy = try ChartProfileDraft.duplicate(
    profile, name: "Kopie", in: workspace, id: copyID)
  try require(
    copy.id != profile.id && copy.sourcePath == nil && copy.seriesWire == profile.seriesWire,
    "A duplicate gets a new identity and preserves series order and style")
  let stamp = DocumentStamp(identity: UUID(), revision: 0)
  let other = DocumentStamp(identity: UUID(), revision: 0)
  let stale: Void? = try? ChartProfileDraft.save(
    [profile], expected: stamp, current: other, to: &workspace)
  let later = DocumentStamp(identity: stamp.identity, revision: 1)
  let revisionConflict: Void? = try? ChartProfileDraft.save(
    [profile], expected: stamp, current: later, to: &workspace)
  try require(
    stale == nil && revisionConflict == nil && workspace.chartProfiles == nil,
    "The unrelated project and newer revision remain intact")
  try ChartProfileDraft.save([profile, copy], expected: stamp, current: stamp, to: &workspace)
  try require(
    workspace.rawXml == nil && workspace.chartProfiles?.first?.name == "Vergleich",
    "The profile name is saved in the native document without an XML template")

  let options = OverviewOptions(date: "2025-01-03", from: "2025-01-01")
  let request = ReportAnalysisRequest(document: workspace, scope: .account("a"), options: options)
  let rendered = try renderPerformanceChartProfile(id, request: request)
  let prepared = try request.prepare()
  let expected = try calculateBenchmark(prepared.document, securityId: "b", options: prepared.options)
  guard case .chart(let comparison, isReturn: true) = rendered.report else {
    throw CheckFailure(description: "The native profile is missing from the performance view")
  }
  try require(
    comparison.series.map(\.id) == ["[b]Securityb"]
      && comparison.series[0].points.map(\.id) == expected.timeline.map(\.date)
      && comparison.series[0].points.map(\.value) == expected.timeline.map(\.returnPercent),
    "The performance view uses the same account scope as the benchmark tab")

  var previewDraft = profile
  try ChartProfileDraft.setVisibility(true, at: 1, in: &previewDraft, document: workspace)
  let preview = try renderChartProfilePreview(previewDraft, request: request)
  guard case .chart(let previewChart, isReturn: true) = preview.report else {
    throw CheckFailure(description: "The return preview did not render the unsaved draft")
  }
  try require(
    previewChart.series.map(\.id) == ["[b]Securityb", "Client-totals"]
      && workspace.chartProfiles?.first?.seriesWire == profile.seriesWire,
    "The preview uses the draft's series visibility and order without changing the saved profile")

  let widget = DashboardWidget(type: "CHART", configuration: ["CONFIG_UUID": id])
  workspace.dashboards = [
    Dashboard(id: "profile-dashboard", name: "Vergleich", columns: [
      DashboardColumn(widgets: [widget])
    ])
  ]
  let blockedWithoutXML: Void? = try? validateChartProfileRemoval(id, from: workspace)
  try require(blockedWithoutXML == nil, "A profile in use is protected before XML export")
  let exported = try exportPortfolioXML(workspace)
  let reread = try parsePortfolioXML(exported)
  try require(
    reread.chartProfiles?.map(\.id) == [id, copyID]
      && reread.chartProfiles?.map(\.seriesWire) == [profile.seriesWire, copy.seriesWire]
      && reread.dashboards[0].columns[0].widgets[0].configuration["CONFIG_UUID"] == id,
    "Native profiles and dashboard references survive the PP XML round trip")
  var cache = DashboardReportCache(document: reread, costMethod: "fifo")
  let dashboard = cache.evaluate(
    reread.dashboards[0].columns[0].widgets[0], kind: .returnChart,
    interval: DashboardInterval(start: "2025-01-01", end: "2025-01-03"))
  guard case .chart(let dashboardChart, isReturn: true) = dashboard.report else {
    throw CheckFailure(description: "The exported chart profile is missing from the dashboard")
  }
  try require(
    dashboardChart.series.map(\.id) == ["[b]Securityb"]
      && approximate(dashboardChart.series[0].points.last?.value, 20),
    "The dashboard renders the same saved profile after XML import")
  let blocked: Void? = try? validateChartProfileRemoval(id, from: reread)
  let allowed: Void? = try? validateChartProfileRemoval(copyID, from: reread)
  try require(blocked == nil && allowed != nil, "Only the unused profile can be deleted")

  var opaque = profile
  opaque.seriesWire += ",Securityb;#123456;FUTURE_STYLE;false;2;true;#123456"
  let originalOpaque = opaque
  let opaqueMove: Void? = try? ChartProfileDraft.move(
    0, offset: 1, in: &opaque, document: workspace)
  let opaqueCopy = try? ChartProfileDraft.duplicate(opaque, name: "Kopie", in: workspace)
  try require(
    opaqueMove == nil && opaqueCopy == nil && opaque == originalOpaque,
    "Security position series remain distinct from benchmarks and protect mixed profiles")
  var assets = ChartProfileDraft.create(.assets, name: "Vermögen")
  try ChartProfileDraft.add("Client-interest", to: &assets, in: workspace)
  let benchmarkInAssets: Void? = try? ChartProfileDraft.add("[b]Securityb", to: &assets, in: workspace)
  try require(
    chartProfileSeries(assets).map(\.id) == ["Client-totals", "Client-transferals", "Client-interest"]
      && benchmarkInAssets == nil && ChartProfileDraft.options(.assets, in: workspace).count == 19,
    "Asset profiles offer verified client series and exclude benchmark quote returns")
  let assetPreview = try renderChartProfilePreview(assets, request: request)
  guard case .chart(let assetChart, isReturn: false) = assetPreview.report else {
    throw CheckFailure(description: "The asset preview did not render a new profile")
  }
  try require(
    assetChart.series.map(\.id) == ["Client-totals", "Client-transferals", "Client-interest"]
      && assetChart.series.first?.points.last?.value == Double(deposit.amount),
    "The asset preview applies the reporting account to a profile that has never been saved")
  var standard = ChartProfile(id: "standard", set: .performance, name: "Standard", seriesWire: "")
  let standardRows = chartProfileSeries(ChartProfileDraft.withDefaults(standard))
  try require(
    standard.seriesWire.isEmpty && standardRows.map(\.id) == ["Client-totals"],
    "An empty imported profile shows the editor default and preserves the raw value")
  try ChartProfileDraft.setVisibility(false, at: 0, in: &standard, document: workspace)
  try require(
    chartProfileSeries(standard).first?.visible == false,
    "Hiding the default saves an original series with explicit visibility")

  struct BenchmarkGolden: Decodable {
    struct Row: Decodable {
      let securityId: String
      let start: String
      let end: String
      let `return`: String
    }
    let benchmarks: [Row]
  }
  let late = try JSONDecoder().decode(
    BenchmarkGolden.self,
    from: Data(contentsOf: ReferenceCase(id: "performance/benchmark-late").file("oracle/benchmark-late")))
    .benchmarks[0]
  var lateDocument = try parsePortfolioXML(
    String(contentsOf: ReferenceCase(id: "performance/benchmark-late").file("input/benchmark-late"), encoding: .utf8))
  var lateProfile = ChartProfileDraft.create(.performance, name: "Später Einstieg")
  let benchmarkID = "[b]Security" + late.securityId
  try ChartProfileDraft.add(benchmarkID, to: &lateProfile, in: lateDocument)
  try ChartProfileDraft.save([lateProfile], expected: stamp, current: stamp, to: &lateDocument)
  let lateResult = try renderPerformanceChartProfile(
    lateProfile.id,
    request: ReportAnalysisRequest(
      document: lateDocument, scope: .client,
      options: OverviewOptions(date: "2025-06-30", from: "2024-12-31")))
  guard case .chart(let lateChart, isReturn: true) = lateResult.report,
    let lateSeries = lateChart.series.first(where: { $0.id == benchmarkID }),
    let expectedPercent = Double(late.return)
  else { throw CheckFailure(description: "The original late-starting benchmark is missing") }
  try require(
    lateSeries.points.first?.id == late.start && lateSeries.points.last?.id == late.end
      && approximate(lateSeries.points.last?.value, expectedPercent * 100),
    "The saved profile shows the original PP 0.90 benchmark boundaries and return")
}

struct CheckSavedChartProfileEditorScenario: ViewCheckSuite {
  static let name = "dashboards.savedchartprofileeditor"
  static func run() throws { try checkSavedChartProfileEditor() }
}
