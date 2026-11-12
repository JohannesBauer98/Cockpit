import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runChartProfileChecks() throws -> Int {
  let xml = try String(contentsOf: ReferenceCase(id: "dashboards/chart-profiles-unknown").file("input/chart-profiles-unknown"), encoding: .utf8)
  let original = try parsePortfolioXML(xml)
  try require(
    original.chartProfiles?.map(\.name) == ["Original", "Vergleich", "Vermögen"]
      && original.chartProfilesMetadataVersion == 1, "typed profile order and sets")
  let first = original.chartProfiles![0]
  try require(
    chartProfileSeries(first).count == 2
      && chartProfileSupportsSeries(
        chartProfileSeries(first)[0].raw, profile: first, document: original)
      && !chartProfileSupportsSeries(
        chartProfileSeries(first)[1].raw, profile: first, document: original),
    "unknown series remain visible but protected")
  let hidden = try chartProfileSettingVisibility(first, seriesIndex: 0, visible: false)
  try require(
    hidden.seriesWire.contains(";2;false;#112233")
      && chartProfileSeries(hidden)[1].raw == chartProfileSeries(first)[1].raw,
    "visibility changes only its wire field")
  var edited = original
  edited.chartProfiles![0] = hidden
  edited.chartProfiles![0].name = "Umbenannt"
  edited.chartProfiles!.swapAt(0, 1)
  let duplicate = ChartProfile(
    id: "44444444-aaaa-4aaa-8aaa-444444444444", set: .performance, name: "Kopie",
    seriesWire: original.chartProfiles![1].seriesWire)
  edited.chartProfiles!.insert(duplicate, at: 1)
  let output = try exportPortfolioXML(edited)
  let roundtrip = try parsePortfolioXML(output)
  try require(
    roundtrip.chartProfiles?.map(\.name) == ["Vergleich", "Kopie", "Umbenannt", "Vermögen"],
    "profile creation, rename and ordering survive XML")
  try require(
    output.contains("data-extra=\"preserve\"") && output.contains("keep-profile-meta")
      && output.contains("keep-set-meta") && output.contains("Future-PICKER")
      && output.contains("Future-unknown"), "unmodeled profile and foreign set metadata survive")
  try require(
    roundtrip.chartProfiles?.first(where: { $0.id == first.id })?.seriesWire == hidden.seriesWire,
    "raw unknown series survive edit")
  var damaged = original
  damaged.chartProfiles![0].seriesWire = chartProfileSeries(first)[0].raw
  var rejected = false
  do { _ = try exportPortfolioXML(damaged) } catch { rejected = true }
  try require(rejected, "deleting unknown serialized data is rejected")
  var invalidNew = original
  invalidNew.chartProfiles!.append(
    ChartProfile(id: "new", set: .performance, name: "Bad", seriesWire: "Future-unknown"))
  rejected = false
  do { _ = try exportPortfolioXML(invalidNew) } catch { rejected = true }
  try require(rejected, "new unsupported series are rejected")
  var legacy = original
  legacy.chartProfiles = nil
  legacy.chartProfilesMetadataVersion = nil
  let hydrated = try hydrateLegacyMetadata(legacy)
  try require(
    hydrated.chartProfiles == original.chartProfiles, "legacy profiles hydrate from original")
  var cleared = original
  cleared.chartProfiles = []
  cleared.chartProfilesMetadataVersion = 1
  let clearedOutput = try exportPortfolioXML(cleared)
  let clearedParsed = try parsePortfolioXML(clearedOutput)
  try require(
    clearedParsed.chartProfiles?.isEmpty == true,
    "explicit profile deletion survives hydration and export")
  var referenced = original
  referenced.dashboards = [
    Dashboard(
      id: "dash", name: "Dashboard",
      columns: [
        DashboardColumn(widgets: [
          DashboardWidget(type: "CHART", configuration: ["CONFIG_UUID": first.id])
        ])
      ])
  ]
  rejected = false
  do { try validateChartProfileRemoval(first.id, from: referenced) } catch { rejected = true }
  try require(rejected, "dashboard-referenced profile removal rejected")
  var short = first
  short.seriesWire = "Client-totals;#112233;SOLID;false"
  rejected = false
  do { _ = try chartProfileSettingVisibility(short, seriesIndex: 0, visible: false) } catch {
    rejected = true
  }
  try require(rejected, "legacy short wire does not invent style defaults")
  let originalFixture = try String(contentsOf: ReferenceCase(id: "dashboards/chart-profiles").file("input/chart-profiles"), encoding: .utf8)
  let originalParsed = try parsePortfolioXML(originalFixture)
  let originalOutput = try exportPortfolioXML(originalParsed)
  try require(originalOutput == originalFixture, "untouched profile XML remains byte-identical")
  struct OriginalProfile: Decodable {
    var id: String
    var name: String
    var data: String
    var loadedSeries: [OriginalSeries]
  }
  struct OriginalSeries: Decodable {
    var id: String
    var visible: Bool
  }
  struct OriginalResult: Decodable { var profiles: [OriginalProfile] }
  let pp = try JSONDecoder().decode(
    OriginalResult.self,
    from: Data(contentsOf: ReferenceCase(id: "dashboards/chart-profiles-native").file("oracle/chart-profiles-native")))
  let nativeFixture = try parsePortfolioXML(
    String(contentsOf: ReferenceCase(id: "dashboards/chart-profiles-native").file("input/chart-profiles-native"), encoding: .utf8))
  try require(
    pp.profiles.map(\.id) == nativeFixture.chartProfiles!.map(\.id)
      && pp.profiles.map(\.name) == nativeFixture.chartProfiles!.map(\.name)
      && pp.profiles.map(\.data) == nativeFixture.chartProfiles!.map(\.seriesWire),
    "original ClientFactory reads edited profile identities, order and wire")
  try require(
    pp.profiles.first(where: { $0.name == "Umbenannt" })?.loadedSeries.first?.visible == false,
    "original DataSeriesSerializer reads edited visibility")
  var introduced = original
  introduced.chartProfiles![1].seriesWire += ",Future-new"
  rejected = false
  do { _ = try exportPortfolioXML(introduced) } catch { rejected = true }
  try require(rejected, "new unknown row cannot be introduced through existing profile")
  var duplicateRow = original
  duplicateRow.chartProfiles![1].seriesWire += "," + duplicateRow.chartProfiles![1].seriesWire
  rejected = false
  do { _ = try exportPortfolioXML(duplicateRow) } catch { rejected = true }
  try require(rejected, "duplicate known row cannot be introduced")
  let duplicateXML = xml.replacingOccurrences(
    of: "22222222-aaaa-4aaa-8aaa-222222222222", with: first.id)
  var ambiguous = try parsePortfolioXML(duplicateXML)
  try require(
    ambiguous.chartProfiles?.count == 1
      && ambiguous.warnings.contains(where: { $0.contains("mehrdeutiges Diagrammprofil") }),
    "ambiguous profile IDs remain unmodeled and protected")
  ambiguous.baseCurrency = "USD"
  let ambiguousExport = try exportPortfolioXML(ambiguous)
  try require(
    ambiguousExport.components(separatedBy: first.id).count == 3,
    "unrelated edits preserve both protected original profiles")
  let protectedReferenceXML = xml.replacingOccurrences(
    of: "</client>", with: "<future-reference>" + first.id + "</future-reference></client>")
  let protectedReference = try parsePortfolioXML(protectedReferenceXML)
  rejected = false
  do { try validateChartProfileRemoval(first.id, from: protectedReference) } catch {
    rejected = true
  }
  try require(rejected, "foreign XML reference blocks profile deletion")
  var newClient = PortfolioDocument(
    chartProfiles: [
      ChartProfile(
        id: "new-profile", set: .performance, name: "Neu",
        seriesWire: "Client-totals;#112233;SOLID;false;1;true;#112233")
    ], chartProfilesMetadataVersion: 1)
  let newXML = try exportPortfolioXML(newClient)
  let newParsed = try parsePortfolioXML(newXML)
  try require(
    newParsed.chartProfiles?.first?.name == "Neu", "profile creation needs no original XML")
  newClient.chartProfiles = []
  let stillEmpty = try hydrateLegacyMetadata(newClient)
  try require(stillEmpty.chartProfiles?.isEmpty == true, "explicit empty profile list stays empty")
  var fresh = PortfolioDocument(
    chartProfiles: [
      ChartProfile(id: "fresh", set: .performance, name: "Fresh", seriesWire: "Client-totals")
    ], chartProfilesMetadataVersion: 1)
  fresh.dashboards = [
    Dashboard(
      id: "fresh-dash", name: "Fresh",
      columns: [
        DashboardColumn(widgets: [
          DashboardWidget(type: "CHART", configuration: ["CONFIG_UUID": "fresh"])
        ])
      ])
  ]
  rejected = false
  do { try validateChartProfileRemoval("fresh", from: fresh) } catch { rejected = true }
  try require(rejected, "new unsaved profile with dashboard reference cannot be deleted")
  fresh.chartProfiles = []
  rejected = false
  do { try validateChartProfileReferences(fresh) } catch { rejected = true }
  try require(rejected, "new dangling dashboard profile reference cannot be persisted")
  let danglingId = "missing-profile-original"
  let dashboardXML =
    "<dashboards><dashboard name=\"Test\"><id>dash-original</id><configuration/><columns><column><weight>100</weight><widgets><widget type=\"CHART\"><label>Original</label><configuration><entry><string>CONFIG_UUID</string><string>"
    + danglingId
    + "</string></entry></configuration></widget></widgets></column></columns></dashboard></dashboards>"
  let withDanglingXML = originalFixture.replacingOccurrences(
    of: "<dashboards/>", with: dashboardXML)
  var withDangling = try parsePortfolioXML(withDanglingXML)
  try validateChartProfileReferences(withDangling)
  let unchangedDangling = try exportPortfolioXML(withDangling)
  try require(
    unchangedDangling == withDanglingXML,
    "original dangling configuration survives validation and byte-identical export")
  withDangling.dashboards[0].columns[0].widgets[0].label = "Edited"
  try validateChartProfileReferences(withDangling)
  let changedDanglingXML = try exportPortfolioXML(withDangling)
  let changedDangling = try parsePortfolioXML(changedDanglingXML)
  try require(
    changedDangling.dashboards[0].columns[0].widgets[0].configuration["CONFIG_UUID"] == danglingId,
    "unrelated widget edit preserves original dangling ID")
  var duplicateDangling = withDangling
  var newWidget = duplicateDangling.dashboards[0].columns[0].widgets[0]
  newWidget.sourcePath = nil
  duplicateDangling.dashboards[0].columns[0].widgets.append(newWidget)
  rejected = false
  do { try validateChartProfileReferences(duplicateDangling) } catch { rejected = true }
  try require(rejected, "new widget cannot reuse an originally dangling ID")
  var changedDanglingId = withDangling
  changedDanglingId.dashboards[0].columns[0].widgets[0].configuration["CONFIG_UUID"] =
    "another-missing-profile"
  rejected = false
  do { try validateChartProfileReferences(changedDanglingId) } catch { rejected = true }
  try require(rejected, "new dangling ID on original widget is rejected")
  let referencedXML = withDanglingXML.replacingOccurrences(of: danglingId, with: first.id)
  let oldReference = try parsePortfolioXML(referencedXML)
  rejected = false
  do { try validateChartProfileRemoval(first.id, from: oldReference) } catch { rejected = true }
  try require(rejected, "original dashboard reference blocks profile deletion")
  var rawlessDangling = PortfolioDocument(chartProfiles: [], chartProfilesMetadataVersion: 1)
  rawlessDangling.dashboards = [
    Dashboard(
      id: "rawless", name: "Rawless",
      columns: [
        DashboardColumn(widgets: [
          DashboardWidget(type: "CHART", configuration: ["CONFIG_UUID": danglingId])
        ])
      ])
  ]
  rejected = false
  do { try validateChartProfileReferences(rawlessDangling) } catch { rejected = true }
  try require(rejected, "new dangling ID without source XML is rejected")
  var legacyStored = originalParsed
  legacyStored.chartProfiles = nil
  legacyStored.chartProfilesMetadataVersion = nil
  let legacyDecoded = try JSONDecoder().decode(
    PortfolioDocument.self, from: JSONEncoder().encode(legacyStored))
  let legacyRoundTrip = try exportPortfolioXML(legacyDecoded)
  try require(
    legacyRoundTrip == originalFixture,
    "legacy Codable snapshot hydrates and preserves source bytes")
  var intentionallyEmpty = originalParsed
  intentionallyEmpty.chartProfiles = []
  intentionallyEmpty.chartProfilesMetadataVersion = nil
  let emptyDecoded = try JSONDecoder().decode(
    PortfolioDocument.self, from: JSONEncoder().encode(intentionallyEmpty))
  let clearedLegacy = try parsePortfolioXML(exportPortfolioXML(emptyDecoded))
  try require(
    clearedLegacy.chartProfiles?.isEmpty == true,
    "explicit empty profiles remain deleted even without metadata version")
  let commentXML = originalFixture.replacingOccurrences(
    of: "<name>Vergleich</name>", with: "<name>Ver<!-- Profilkommentar -->gleich</name>")
  let commented = try parsePortfolioXML(commentXML)
  try validateChartProfileReferences(commented)
  try require(try exportPortfolioXML(commented) == commentXML,
    "unchanged embedded profile comment remains byte-identical")
  var renamedComment = commented
  renamedComment.chartProfiles![1].name = "Umbenannt"
  rejected = false
  do { try validateChartProfileReferences(renamedComment) } catch { rejected = true }
  try require(rejected, "save preflight rejects ambiguous text edit around embedded profile comment")
  rejected = false
  do { try validateChartProfileRemoval(commented.chartProfiles![1].id, from: commented) }
  catch { rejected = true }
  try require(rejected, "save preflight rejects removal of profile XML trivia")
  let aliasXML = originalFixture.replacingOccurrences(of: "</client>", with:
    "<profile-alias reference=\"/client/settings/configurationSets/entry[1]/config-set/configurations/config[2]\"/></client>")
  let aliased = try parsePortfolioXML(aliasXML)
  rejected = false
  do { try validateChartProfileRemoval(aliased.chartProfiles![1].id, from: aliased) }
  catch { rejected = true }
  try require(rejected, "save preflight rejects removal of XML alias target")
  var reorderedAlias = aliased
  reorderedAlias.chartProfiles!.swapAt(0, 1)
  try validateChartProfileReferences(reorderedAlias)
  let reorderedXML = try exportPortfolioXML(reorderedAlias)
  let reorderedParsed = try parsePortfolioXML(reorderedXML)
  try require(reorderedParsed.chartProfiles?.first?.id == aliased.chartProfiles![1].id
    && reorderedXML.contains("<profile-alias reference="),
    "save preflight accepts profile reorder while export remaps surviving XML aliases")
  return 37
}

struct ChartProfileCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.xml.chartprofile"
  static func run() async throws -> Int { try runChartProfileChecks() }
}
