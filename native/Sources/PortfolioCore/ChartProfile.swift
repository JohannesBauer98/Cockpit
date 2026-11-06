import Foundation

/// PP configuration-set identifiers for editable chart profiles.
public enum ChartProfileSet: String, Codable, Sendable, CaseIterable {
  case performance = "PerformanceChartView-PICKER"
  case assets = "StatementOfAssetsHistoryView-PICKER"
}

/// The data field retains the original serialized series and their unknown styles.
public struct ChartProfile: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var set: ChartProfileSet
  public var name: String
  public var seriesWire: String
  public var sourcePath: String?
  public var isProtected: Bool
  public init(
    id: String, set: ChartProfileSet, name: String, seriesWire: String,
    sourcePath: String? = nil, isProtected: Bool = false
  ) {
    self.id = id
    self.set = set
    self.name = name
    self.seriesWire = seriesWire
    self.sourcePath = sourcePath
    self.isProtected = isProtected
  }
}

/// Change only an existing visibility field; older short records remain protected.
public func chartProfileSettingVisibility(_ profile: ChartProfile, seriesIndex: Int, visible: Bool)
  throws -> ChartProfile
{
  guard !profile.isProtected else {
    throw PortfolioCalculationError.unsupported("Dieses Diagrammprofil ist geschützt.")
  }
  var entries = profile.seriesWire.components(separatedBy: ",")
  guard entries.indices.contains(seriesIndex) else {
    throw PortfolioCalculationError.unsupported("Diagrammreihe nicht vorhanden.")
  }
  var fields = entries[seriesIndex].components(separatedBy: ";")
  guard fields.count >= 6, ["true", "false"].contains(fields[5]) else {
    throw PortfolioCalculationError.unsupported(
      "Sichtbarkeit dieser älteren oder unbekannten Diagrammreihe ist nicht sicher bearbeitbar.")
  }
  fields[5] = visible ? "true" : "false"
  entries[seriesIndex] = fields.joined(separator: ";")
  var result = profile
  result.seriesWire = entries.joined(separator: ",")
  return result
}

public struct ChartProfileSeries: Sendable, Equatable {
  public var id: String
  public var raw: String
  public var fields: [String]
  public var visible: Bool? {
    guard fields.count >= 6 else { return nil }
    if fields[5] == "true" { return true }
    if fields[5] == "false" { return false }
    return nil
  }
}

/// Splitting is lossless; empty or unknown records are not discarded.
public func chartProfileSeries(_ profile: ChartProfile) -> [ChartProfileSeries] {
  guard !profile.seriesWire.isEmpty else { return [] }
  return profile.seriesWire.components(separatedBy: ",").map { raw in
    let fields = raw.components(separatedBy: ";")
    return ChartProfileSeries(id: fields[0], raw: raw, fields: fields)
  }
}
