import AppContracts
import Foundation
import PortfolioCore
import PortfolioIO

extension ChartProfileSet {
  package var title: String {
    switch self {
    case .performance: L10n.text("Return")
    case .assets: L10n.text("Portfolio Value")
    }
  }

  package var isReturn: Bool { self == .performance }
}

package struct ChartProfileOption: Identifiable {
  package let id: String
  package let title: String
  package var searchTerms = ""
  package var retired: Bool? = nil

  package func matches(_ query: String) -> Bool {
    let input = WorkbenchFormat.trimmed(query)
    return input.isEmpty || title.localizedStandardContains(input)
      || searchTerms.localizedStandardContains(input)
  }

  package init(id: String, title: String, searchTerms: String = "", retired: Bool? = nil) {
    self.id = id
    self.title = title
    self.searchTerms = searchTerms
    self.retired = retired
  }
}

package enum ChartProfileDraft {
  package static func options(_ set: ChartProfileSet, in document: PortfolioDocument)
    -> [ChartProfileOption]
  {
    if set == .assets {
      return DashboardClientSeriesSelection.options.map {
        ChartProfileOption(id: "Client-" + $0.rawValue, title: $0.selectionLabel)
      }
    }
    let benchmarks = document.securities.filter { !$0.prices.isEmpty }
    let names = Dictionary(grouping: benchmarks, by: \.name)
    return [
      ChartProfileOption(id: "Client-totals", title: L10n.text("Return for Reporting Scope"))
    ]
      + benchmarks.map { security in
        let title =
          names[security.name, default: []].count > 1
          ? "\(security.name) · \(security.ticker ?? security.isin ?? security.currency) · \(security.id)"
          : security.name
        return ChartProfileOption(
          id: "[b]Security" + security.id,
          title: "Benchmark · " + assetStatusLabel(title, retired: security.retired),
          searchTerms: [security.ticker, security.isin, security.wkn].compactMap { $0 }
            .joined(separator: " "), retired: security.retired)
      }
  }

  package static func isEditable(_ profile: ChartProfile, in document: PortfolioDocument) -> Bool {
    let rows = chartProfileSeries(profile)
    return !profile.isProtected && Set(rows.map(\.id)).count == rows.count
      && rows.allSatisfy {
        chartProfileSupportsSeries($0.raw, profile: profile, document: document)
      }
  }

  package static func create(_ set: ChartProfileSet, name: String, id: String = UUID().uuidString)
    -> ChartProfile
  {
    let defaults =
      set == .performance ? ["Client-totals"] : ["Client-totals", "Client-transferals"]
    let wire = defaults.enumerated().map { record($0.element, position: $0.offset) }
      .joined(separator: ",")
    return ChartProfile(id: id, set: set, name: name, seriesWire: wire)
  }

  package static func withDefaults(_ profile: ChartProfile) -> ChartProfile {
    guard profile.seriesWire.isEmpty else { return profile }
    var effective = profile
    effective.seriesWire = create(profile.set, name: profile.name, id: profile.id).seriesWire
    return effective
  }

  package static func duplicate(
    _ profile: ChartProfile, name: String, in document: PortfolioDocument,
    id: String = UUID().uuidString
  ) throws -> ChartProfile {
    try requireEditable(profile, in: document)
    return ChartProfile(id: id, set: profile.set, name: name, seriesWire: profile.seriesWire)
  }

  package static func add(
    _ id: String, to profile: inout ChartProfile, in document: PortfolioDocument
  )
    throws
  {
    try requireEditable(profile, in: document)
    guard options(profile.set, in: document).contains(where: { $0.id == id }) else {
      throw ViewInputError(
        L10n.text("The selected series is unavailable for this profile."))
    }
    let rows = chartProfileSeries(withDefaults(profile))
    guard !rows.contains(where: { $0.id == id }) else { return }
    profile.seriesWire = (rows.map(\.raw) + [record(id, position: rows.count)]).joined(
      separator: ",")
  }

  package static func move(
    _ index: Int, offset: Int, in profile: inout ChartProfile, document: PortfolioDocument
  ) throws {
    try requireEditable(profile, in: document)
    var rows = chartProfileSeries(withDefaults(profile)).map(\.raw)
    let destination = index + offset
    guard rows.indices.contains(index), rows.indices.contains(destination), index != destination
    else { return }
    rows.insert(rows.remove(at: index), at: destination)
    profile.seriesWire = rows.joined(separator: ",")
  }

  package static func remove(
    _ index: Int, from profile: inout ChartProfile, in document: PortfolioDocument
  )
    throws
  {
    try requireEditable(profile, in: document)
    var rows = chartProfileSeries(withDefaults(profile)).map(\.raw)
    guard rows.indices.contains(index) else { return }
    guard rows.count > 1 else {
      throw ViewInputError(
        L10n.text("Hide the last series to show an empty chart."))
    }
    rows.remove(at: index)
    profile.seriesWire = rows.joined(separator: ",")
  }

  package static func setVisibility(
    _ visible: Bool, at index: Int, in profile: inout ChartProfile, document: PortfolioDocument
  ) throws {
    try requireEditable(profile, in: document)
    profile = try chartProfileSettingVisibility(
      withDefaults(profile), seriesIndex: index, visible: visible)
  }

  package static func save(
    _ profiles: [ChartProfile], expected: DocumentStamp, current: DocumentStamp,
    to document: inout PortfolioDocument
  ) throws {
    guard expected == current else {
      throw ViewInputError(
        L10n.text("The project has changed. Reopen chart profiles."))
    }
    let existing = document.chartProfiles ?? []
    var validated = profiles
    for index in validated.indices {
      let profile = validated[index]
      if let old = existing.first(where: { $0.id == profile.id }) {
        guard old.set == profile.set, old.sourcePath == profile.sourcePath else {
          throw ViewInputError(L10n.text("The source of the chart profile has changed."))
        }
        if old == profile { continue }
        try requireEditable(old, in: document)
      }
      try requireEditable(profile, in: document)
      validated[index].name = try WorkbenchFormat.validatedName(
        profile.name, label: L10n.text("Profile Name"))
    }
    for profile in existing where !validated.contains(where: { $0.id == profile.id }) {
      try requireEditable(profile, in: document)
    }
    document.chartProfiles = validated
  }

  package static func validateRemoval(_ profile: ChartProfile, in document: PortfolioDocument) throws {
    if (document.chartProfiles ?? []).contains(where: { $0.id == profile.id }) {
      try validateChartProfileRemoval(profile.id, from: document)
    }
  }

  private static func requireEditable(_ profile: ChartProfile, in document: PortfolioDocument)
    throws
  {
    guard isEditable(profile, in: document) else {
      throw ViewInputError(
        L10n.text("This imported profile contains protected series or styles."))
    }
  }

  private static func record(_ id: String, position: Int) -> String {
    let colors = ["#147d73", "#b37722", "#406ab4", "#9a5379", "#53703b", "#8b533c", "#62718f"]
    let color = colors[position % colors.count]
    return [id, color, "SOLID", "false", "2", "true", color].joined(separator: ";")
  }
}

package func profileChoiceTitle(
  _ profile: ChartProfile, among profiles: [ChartProfile]
) -> String {
  profiles.filter { $0.name == profile.name }.count > 1
    ? "\(profile.name) · \(profile.id)" : profile.name
}
