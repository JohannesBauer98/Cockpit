import AppContracts
import Combine
import Foundation

struct SidebarLayout: Codable, Equatable {
  struct Group: Codable, Equatable, Identifiable {
    let id: String
    var customName: String?
    var entries: [String]

    var title: String {
      if let customName { return customName }
      switch id {
      case "portfolio": return "Portfolio"
      case "analysis": return L10n.text("Analysis")
      case "transactions": return L10n.text("Transactions & Import")
      case "administration": return L10n.text("Administration")
      default: return L10n.text("New Group")
      }
    }

    var sections: [AppSection] { entries.compactMap(AppSection.init(rawValue:)) }
  }

  static let minimumWidth = 220.0
  static let maximumWidth = 360.0
  static let standard = SidebarLayout(groups: [
    Group(id: "portfolio", entries: ["overview", "securities", "accounts", "groups", "watchlists"]),
    Group(id: "analysis", entries: ["performance", "allocation", "trades", "payments", "dashboards"]),
    Group(id: "transactions", entries: ["transactions", "plans", "transfer"]),
    Group(id: "administration", entries: ["currencies"]),
  ])

  private(set) var version = 1
  var groups: [Group]
  var hidden: Set<String> = []
  var collapsed: Set<String> = []
  var width = 240.0

  var firstVisibleSection: AppSection {
    groups.lazy.flatMap(\.sections).first(where: isVisible) ?? .settings
  }

  func isVisible(_ section: AppSection) -> Bool {
    section == .settings || !hidden.contains(section.rawValue)
  }

  func groupID(for section: AppSection) -> String? {
    groups.first { $0.entries.contains(section.rawValue) }?.id
  }

  mutating func toggleVisibility(_ section: AppSection) {
    guard section != .settings else { return }
    if !hidden.insert(section.rawValue).inserted { hidden.remove(section.rawValue) }
  }

  mutating func setExpanded(_ expanded: Bool, groupID: String) {
    if expanded { collapsed.remove(groupID) } else { collapsed.insert(groupID) }
  }

  static func clampedWidth(_ width: Double) -> Double {
    width.isFinite ? min(max(width, minimumWidth), maximumWidth) : standard.width
  }

  mutating func addGroup(named name: String) {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return }
    groups.append(Group(id: UUID().uuidString, customName: name, entries: []))
  }

  mutating func renameGroup(_ id: String, to name: String) {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, let index = groups.firstIndex(where: { $0.id == id }) else { return }
    groups[index].customName = name
  }

  mutating func deleteGroup(_ id: String, movingEntriesTo destination: String?) {
    guard groups.count > 1, let source = groups.firstIndex(where: { $0.id == id }) else { return }
    if !groups[source].entries.isEmpty {
      guard let target = groups.firstIndex(where: { $0.id == destination }), target != source else { return }
      groups[target].entries.append(contentsOf: groups[source].entries)
    }
    groups.remove(at: source)
    collapsed.remove(id)
  }

  mutating func moveGroup(_ id: String, relativeTo anchor: String, after: Bool) {
    guard id != anchor, let source = groups.firstIndex(where: { $0.id == id }),
      let target = groups.firstIndex(where: { $0.id == anchor })
    else { return }
    let insertion = target + (after ? 1 : 0) - (source < target ? 1 : 0)
    let group = groups.remove(at: source)
    groups.insert(group, at: insertion)
  }

  mutating func move(
    _ section: AppSection, to groupID: String, relativeTo anchor: AppSection? = nil, after: Bool = false
  ) {
    guard section != .settings, section != anchor,
      let source = groups.firstIndex(where: { $0.entries.contains(section.rawValue) }),
      let target = groups.firstIndex(where: { $0.id == groupID }),
      anchor.map({ groups[target].entries.contains($0.rawValue) }) ?? true
    else { return }
    groups[source].entries.removeAll { $0 == section.rawValue }
    let entries = groups[target].entries
    let insertion = anchor.flatMap { entries.firstIndex(of: $0.rawValue) }
      .map { $0 + (after ? 1 : 0) } ?? entries.count
    groups[target].entries.insert(section.rawValue, at: insertion)
  }

  func normalized() -> SidebarLayout {
    guard version == Self.standard.version else { return .standard }
    var result = self
    var groupIDs = Set<String>()
    var assigned = Set<String>()
    let valid = Set(AppSection.allCases.filter { $0 != .settings }.map(\.rawValue))
    result.groups = groups.filter { !$0.id.isEmpty && groupIDs.insert($0.id).inserted }
    for index in result.groups.indices {
      result.groups[index].entries = result.groups[index].entries.filter {
        valid.contains($0) && assigned.insert($0).inserted
      }
    }
    for group in Self.standard.groups {
      let missing = group.entries.filter { assigned.insert($0).inserted }
      guard !missing.isEmpty else { continue }
      if let index = result.groups.firstIndex(where: { $0.id == group.id }) {
        result.groups[index].entries.append(contentsOf: missing)
      } else {
        result.groups.append(Group(id: group.id, entries: missing))
      }
    }
    // New destinations without an explicit default group still remain reachable.
    result.groups[0].entries.append(contentsOf: valid.subtracting(assigned).sorted())
    result.hidden.formIntersection(valid)
    result.collapsed.formIntersection(result.groups.map(\.id))
    result.width = Self.clampedWidth(width)
    return result
  }
}

@MainActor final class SidebarPreferences: ObservableObject {
  static let key = "sidebarLayoutV1"

  @Published private(set) var layout: SidebarLayout
  private(set) var revision = 0
  private let defaults: UserDefaults?
  private let file: URL?

  init(defaults: UserDefaults? = nil, file: URL? = nil, initial: SidebarLayout = .standard) {
    self.defaults = defaults
    self.file = file
    let data = defaults?.data(forKey: Self.key) ?? file.flatMap { try? Data(contentsOf: $0) }
    let saved = data.flatMap { try? JSONDecoder().decode(SidebarLayout.self, from: $0) }
    layout = (saved ?? initial).normalized()
  }

  static func live() -> SidebarPreferences {
    if let directory = ProcessInfo.processInfo.environment["COCKPIT_DATA_DIR"]
      ?? Bundle.main.object(forInfoDictionaryKey: "CockpitDataDirectory") as? String
    {
      return SidebarPreferences(file: URL(fileURLWithPath: directory, isDirectory: true)
        .appendingPathComponent("sidebar-layout.json"))
    }
    return SidebarPreferences(defaults: .standard)
  }

  @discardableResult func save(_ layout: SidebarLayout, revision expected: Int? = nil) throws -> Bool {
    guard expected == nil || expected == revision else { return false }
    let normalized = layout.normalized()
    guard normalized != self.layout else { return true }
    let data = try JSONEncoder().encode(normalized)
    if let file {
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: file, options: .atomic)
    }
    defaults?.set(data, forKey: Self.key)
    revision += 1
    self.layout = normalized
    return true
  }
}
