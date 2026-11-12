import ImportKit
import Foundation
import PortfolioCore

private func profileEntries(_ root: XMLNodeModel, _ set: ChartProfileSet) -> [XMLNodeModel] {
  root.child("settings")?.child("configurationSets")?.all("entry").filter {
    $0.value("string") == set.rawValue
  } ?? []
}
private func profileNodes(_ root: XMLNodeModel, _ set: ChartProfileSet) -> [XMLNodeModel] {
  profileEntries(root, set).flatMap {
    $0.child("config-set")?.child("configurations")?.all("config") ?? []
  }
}

func parseChartProfiles(_ root: XMLNodeModel, document: inout PortfolioDocument) {
  var profiles: [ChartProfile] = []
  let allNodes = ChartProfileSet.allCases.flatMap { profileNodes(root, $0) }
  for set in ChartProfileSet.allCases {
    let entries = profileEntries(root, set)
    let nodes = profileNodes(root, set)
    if entries.contains(where: {
      $0.attributes["reference"] != nil || $0.child("config-set")?.attributes["reference"] != nil
        || $0.child("config-set")?.child("configurations")?.attributes["reference"] != nil
    }) {
      document.warnings.append(
        "Ein referenziertes Diagrammprofil-Set bleibt geschützt im Original-XML.")
      continue
    }
    for node in nodes {
      guard entries.count == 1, node.attributes["reference"] == nil,
        let id = node.value("uuid"), let name = node.child("name")?.text,
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        allNodes.filter({ $0.value("uuid") == id }).count == 1,
        node.all("uuid").count == 1, node.all("name").count == 1, node.all("data").count <= 1,
        node.child("uuid")?.attributes["reference"] == nil,
        node.child("name")?.attributes["reference"] == nil,
        node.child("data")?.attributes["reference"] == nil,
        node.child("name")?.children.isEmpty == true,
        node.child("data")?.children.isEmpty != false
      else {
        document.warnings.append(
          "Ein mehrdeutiges Diagrammprofil bleibt geschützt im Original-XML.")
        continue
      }
      profiles.append(
        ChartProfile(
          id: id, set: set, name: name,
          seriesWire: node.child("data")?.text ?? "", sourcePath: node.path))
    }
  }
  document.chartProfiles = profiles
  document.chartProfilesMetadataVersion = 1
}

public func chartProfileSupportsSeries(
  _ raw: String, profile: ChartProfile, document: PortfolioDocument
)
  -> Bool
{
  let fields = raw.components(separatedBy: ";")
  guard let id = fields.first, !id.isEmpty else { return false }
  let supported: Bool
  if profile.set == .performance {
    supported =
      id == "Client-totals"
      || (id.hasPrefix("[b]Security")
        && document.securities.contains { id == "[b]Security" + $0.id })
  } else {
    let names: Set<String> = [
      "totals", "transferals", "transferals_accumulated", "invested_capital",
      "absolute_invested_capital", "absolute_delta", "absolute_delta_all_records", "dividends",
      "dividends_accumulated", "interest", "interest_accumulated", "interest_charge",
      "interest_charge_accumulated", "earnings", "earnings_accumulated", "fees", "fees_accumulated",
      "taxes", "taxes_accumulated",
    ]
    supported = id.hasPrefix("Client-") && names.contains(String(id.dropFirst(7)))
  }
  guard supported, fields.count == 1 || (4...7).contains(fields.count) else { return false }
  if fields.count >= 4 {
    guard fields[1].range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil,
      ["SOLID", "DASH", "DOT", "DASHDOT", "DASHDOTDOT", "NONE"].contains(fields[2]),
      ["true", "false"].contains(fields[3])
    else { return false }
  }
  if fields.count >= 5 && Int(fields[4]) == nil { return false }
  if fields.count >= 6 && !["true", "false"].contains(fields[5]) { return false }
  if fields.count >= 7
    && fields[6].range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) == nil
  {
    return false
  }
  return true
}

func exportChartProfiles(
  _ root: XMLNodeModel, document: PortfolioDocument, original: PortfolioDocument
) throws {
  guard let wanted = document.chartProfiles else { return }
  let previous = original.chartProfiles ?? []
  let ids = wanted.map(\.id)
  let protectedIDs = Set(
    ChartProfileSet.allCases.flatMap { profileNodes(root, $0) }.compactMap { $0.value("uuid") }
  ).subtracting(Set(previous.map(\.id)))
  guard Set(ids).isDisjoint(with: protectedIDs) else {
    throw PortfolioIOError.invalid(
      "Diagrammprofil-ID gehört zu einer geschützten Originalkonfiguration")
  }
  guard Set(ids).count == ids.count else {
    throw PortfolioIOError.invalid("Doppelte Diagrammprofil-ID")
  }
  for profile in wanted {
    guard !profile.id.isEmpty, !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { throw PortfolioIOError.invalid("Diagrammprofil benötigt ID und Namen") }
    if let old = previous.first(where: { $0.id == profile.id }) {
      guard old.set == profile.set, old.sourcePath == profile.sourcePath,
        old.isProtected == profile.isProtected,
        !old.isProtected || old == profile
      else { throw PortfolioIOError.invalid("Geschütztes oder verschobenes Diagrammprofil") }
      let opaque = chartProfileSeries(old).filter {
        !chartProfileSupportsSeries($0.raw, profile: old, document: original)
      }.map(\.raw)
      var remaining = chartProfileSeries(profile).map(\.raw)
      for raw in opaque {
        guard let index = remaining.firstIndex(of: raw) else {
          throw PortfolioIOError.invalid(
            "Unbekannte Diagrammreihe oder Stil darf nicht entfernt oder verändert werden")
        }
        remaining.remove(at: index)
      }
      if old.seriesWire != profile.seriesWire {
        guard
          remaining.allSatisfy({
            chartProfileSupportsSeries($0, profile: profile, document: document)
          })
        else {
          throw PortfolioIOError.invalid(
            "Neue oder veränderte Diagrammreihe wird nicht unterstützt")
        }
        let rows = chartProfileSeries(profile)
        guard Set(rows.map(\.id)).count == rows.count else {
          throw PortfolioIOError.invalid("Doppelte Diagrammreihe")
        }
      }
    } else {
      guard profile.sourcePath == nil, !profile.isProtected else {
        throw PortfolioIOError.invalid("Neues Diagrammprofil mit fremder Quelle")
      }
      let rows = chartProfileSeries(profile)
      guard
        rows.allSatisfy({ chartProfileSupportsSeries($0.raw, profile: profile, document: document) }
        ), Set(rows.map(\.id)).count == rows.count
      else {
        throw PortfolioIOError.invalid(
          "Neues Diagrammprofil enthält unbekannte, doppelte oder nicht unterstützte Reihen")
      }
    }
  }
  let oldIds = Set(previous.map(\.id))
  let wantedIds = Set(ids)
  let removed = oldIds.subtracting(wantedIds)
  let removedNodes = Set(
    ChartProfileSet.allCases.flatMap { profileNodes(root, $0) }.filter {
      removed.contains($0.value("uuid") ?? "")
    }.map(ObjectIdentifier.init))
  func referenced(_ node: XMLNodeModel, _ id: String) -> Bool {
    if removedNodes.contains(ObjectIdentifier(node)) { return false }
    return node.text.contains(id) || node.attributes.values.contains(where: { $0.contains(id) })
      || node.children.contains { referenced($0, id) }
  }
  for id in removed where referenced(root, id) {
    throw PortfolioIOError.invalid(
      "Diagrammprofil \(id) wird noch referenziert; Löschen abgebrochen")
  }
  func chartWidgets(_ dashboards: [Dashboard]) -> [DashboardWidget] {
    dashboards.flatMap(\.columns).flatMap(\.widgets).filter {
      ["CHART", "ASSET_CHART"].contains($0.type)
    }
  }
  let originalDangling = chartWidgets(original.dashboards).filter { widget in
    guard let id = widget.configuration["CONFIG_UUID"], !id.isEmpty else { return false }
    return !oldIds.contains(id)
  }
  for widget in chartWidgets(document.dashboards) {
    guard let id = widget.configuration["CONFIG_UUID"], !id.isEmpty else { continue }
    if wantedIds.contains(id) { continue }
    let preserved =
      widget.sourcePath != nil
      && originalDangling.contains { previous in
        previous.sourcePath == widget.sourcePath && previous.type == widget.type
          && previous.configuration["CONFIG_UUID"] == id
      }
    guard preserved else {
      throw PortfolioIOError.invalid(
        "Diagrammprofil \(id) wird noch im Dashboard verwendet oder fehlt")
    }
  }
  for set in ChartProfileSet.allCases {
    let entries = profileEntries(root, set)
    let nodes = profileNodes(root, set)
    let previousSet = previous.filter { $0.set == set }
    let wantedSet = wanted.filter { $0.set == set }
    let protectedIds = Set(nodes.compactMap { $0.value("uuid") }).subtracting(
      Set(previousSet.map(\.id)))
    if wantedSet.isEmpty && previousSet.isEmpty { continue }
    guard entries.count <= 1, wantedSet.allSatisfy({ !protectedIds.contains($0.id) }) else {
      throw PortfolioIOError.invalid("Diagrammprofil ist mehrdeutig geschützt")
    }
    if root.child("settings")?.attributes["reference"] != nil
      || root.child("settings")?.child("configurationSets")?.attributes["reference"] != nil
      || entries.contains(where: {
        $0.attributes["reference"] != nil || $0.child("config-set")?.attributes["reference"] != nil
          || $0.child("config-set")?.child("configurations")?.attributes["reference"] != nil
      })
    {
      throw PortfolioIOError.invalid(
        "Referenziertes Diagrammprofil-Set ist nicht sicher bearbeitbar")
    }
    let parent = root.container("settings").container("configurationSets")
    let entry = entries.first ?? parent.add("entry")
    if entry.child("string") == nil { entry.add("string").text = set.rawValue }
    let configs = entry.container("config-set").container("configurations")
    let byId = Dictionary(
      nodes.compactMap { node in node.value("uuid").map { ($0, node) } },
      uniquingKeysWith: { first, _ in first })
    let ordered = wantedSet.map { profile -> XMLNodeModel in
      let node = byId[profile.id] ?? XMLNodeModel("config")
      let old = previousSet.first(where: { $0.id == profile.id })
      if old == nil { node.set("uuid", profile.id) }
      if old?.name != profile.name { node.set("name", profile.name) }
      if old?.seriesWire != profile.seriesWire {
        node.container("data").text = profile.seriesWire
      }
      node.parent = configs
      return node
    }
    let owned = Set(previousSet.map(\.id))
    var next = 0
    var output: [XMLNodeModel] = []
    for node in configs.children {
      if node.name == "config", owned.contains(node.value("uuid") ?? "") {
        if next < ordered.count {
          output.append(ordered[next])
          next += 1
        }
      } else {
        output.append(node)
      }
    }
    output.append(contentsOf: ordered.dropFirst(next))
    configs.children = output
  }
}

public func validateChartProfileReferences(_ document: PortfolioDocument) throws {
  let source =
    document.rawXml
    ?? "<client><version>70</version><baseCurrency>EUR</baseCurrency><securities/><accounts/><portfolios/></client>"
  let original = try parsePortfolioXML(source)
  try preflightChartProfileXML(
    hydrateLegacyMetadata(document, original: original), original: original, source: source)
}

public func validateChartProfileRemoval(_ id: String, from document: PortfolioDocument) throws {
  var proposed = try hydrateLegacyMetadata(document)
  proposed.chartProfiles?.removeAll { $0.id == id }
  try validateChartProfileReferences(proposed)
}
