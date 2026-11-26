import AppContracts
import Combine
import FeatureRealEstate
import Foundation

enum SidebarWorkspace: String, CaseIterable {
  case portfolio, combined, realEstate

  var title: String {
    switch self {
    case .portfolio: L10n.text("Securities & accounts")
    case .combined: L10n.text("Combined overview")
    case .realEstate: L10n.text("Real estate")
    }
  }

  var icon: String {
    switch self {
    case .portfolio: "chart.line.uptrend.xyaxis"
    case .combined: "square.grid.2x2"
    case .realEstate: "house"
    }
  }
}

enum SidebarDestination: Hashable, Identifiable {
  case section(AppSection)
  case estate(RealEstateSection)
  case workspace(SidebarWorkspace)

  static let settings = SidebarDestination.section(.settings)

  init?(id: String) {
    if let section = AppSection(rawValue: id) { self = .section(section) }
    else if id.hasPrefix("estate."), let section = RealEstateSection(rawValue: String(id.dropFirst("estate.".count))) {
      self = .estate(section)
    } else if id.hasPrefix("workspace."), let workspace = SidebarWorkspace(rawValue: String(id.dropFirst("workspace.".count))) {
      self = .workspace(workspace)
    } else { return nil }
  }

  var id: String {
    switch self {
    case .section(let section): section.rawValue
    case .estate(let section): "estate." + section.rawValue
    case .workspace(let workspace): "workspace." + workspace.rawValue
    }
  }

  var title: String {
    switch self {
    case .section(let section): section.title
    case .estate(let section): section == .units ? L10n.text("Units") : section.title
    case .workspace(let workspace): workspace.title
    }
  }

  var icon: String {
    switch self {
    case .section(let section): section.icon
    case .estate(let section): section.icon
    case .workspace(let workspace): workspace.icon
    }
  }
}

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
      case "workspaces": return L10n.text("Workspaces")
      case "estate": return L10n.text("Real estate")
      case "construction-finance": return L10n.text("Financing and analysis")
      default: return L10n.text("New Group")
      }
    }

    var destinations: [SidebarDestination] { entries.compactMap(SidebarDestination.init(id:)) }
  }

  static let minimumWidth = 220.0
  static let maximumWidth = 360.0
  static let standard = SidebarLayout(groups: [
    Group(id: "portfolio", entries: ["overview", "securities", "accounts", "groups", "watchlists"]),
    Group(id: "analysis", entries: ["performance", "allocation", "trades", "payments", "dashboards"]),
    Group(id: "transactions", entries: ["transactions", "plans", "transfer"]),
    Group(id: "administration", entries: ["currencies"]),
  ])

  static func defaultLayout(for workspace: SidebarWorkspace) -> SidebarLayout {
    switch workspace {
    case .portfolio: .standard
    case .combined:
      SidebarLayout(groups: [
        Group(id: "workspaces", entries: ["workspace.combined", "workspace.portfolio", "workspace.realEstate"])
      ])
    case .realEstate:
      SidebarLayout(groups: [
        Group(id: "estate", entries: ["workspace.combined", "estate.inventory"]),
        Group(id: "administration", entries: ["estate.units", "estate.rental", "estate.journal", "estate.documents"]),
        Group(id: "construction-finance", entries: ["estate.financing", "estate.construction", "estate.values",
          "estate.cashFlow", "estate.planning"]),
      ])
    }
  }

  static func destinations(for workspace: SidebarWorkspace) -> [SidebarDestination] {
    switch workspace {
    case .portfolio: AppSection.allCases.map(SidebarDestination.section)
    case .combined: [.workspace(.combined), .workspace(.portfolio), .workspace(.realEstate), .settings]
    case .realEstate: [.workspace(.combined)] + RealEstateSection.allCases.map(SidebarDestination.estate) + [.settings]
    }
  }

  private(set) var version = 1
  var groups: [Group]
  var hidden: Set<String> = []
  var collapsed: Set<String> = []
  var width = 240.0

  var firstVisibleDestination: SidebarDestination {
    groups.lazy.flatMap(\.destinations).first(where: isVisible) ?? .settings
  }

  func isVisible(_ destination: SidebarDestination) -> Bool {
    destination == .settings || !hidden.contains(destination.id)
  }

  func groupID(for destination: SidebarDestination) -> String? {
    groups.first { $0.entries.contains(destination.id) }?.id
  }

  mutating func toggleVisibility(_ destination: SidebarDestination) {
    guard destination != .settings else { return }
    if !hidden.insert(destination.id).inserted { hidden.remove(destination.id) }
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
    _ destination: SidebarDestination, to groupID: String, relativeTo anchor: SidebarDestination? = nil, after: Bool = false
  ) {
    guard destination != .settings, destination != anchor,
      let source = groups.firstIndex(where: { $0.entries.contains(destination.id) }),
      let target = groups.firstIndex(where: { $0.id == groupID }),
      anchor.map({ groups[target].entries.contains($0.id) }) ?? true
    else { return }
    groups[source].entries.removeAll { $0 == destination.id }
    let entries = groups[target].entries
    let insertion = anchor.flatMap { entries.firstIndex(of: $0.id) }
      .map { $0 + (after ? 1 : 0) } ?? entries.count
    groups[target].entries.insert(destination.id, at: insertion)
  }

  func normalized(for workspace: SidebarWorkspace = .portfolio) -> SidebarLayout {
    let standard = Self.defaultLayout(for: workspace)
    guard version == standard.version else { return standard }
    var result = self
    var groupIDs = Set<String>()
    var assigned = Set<String>()
    let valid = Set(Self.destinations(for: workspace).filter { $0 != .settings }.map(\.id))
    result.groups = groups.filter { !$0.id.isEmpty && groupIDs.insert($0.id).inserted }
    for index in result.groups.indices {
      result.groups[index].entries = result.groups[index].entries.filter {
        valid.contains($0) && assigned.insert($0).inserted
      }
    }
    for group in standard.groups {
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

  @Published private var layouts: [SidebarWorkspace: SidebarLayout] = [:]
  private var revisions: [SidebarWorkspace: Int] = [:]
  private let defaults: UserDefaults?
  private let file: URL?

  init(defaults: UserDefaults? = nil, file: URL? = nil, initial: SidebarLayout = .standard) {
    self.defaults = defaults
    self.file = file
    for workspace in SidebarWorkspace.allCases {
      let data = defaults?.data(forKey: Self.storageKey(for: workspace))
        ?? Self.storageFile(file, for: workspace).flatMap { try? Data(contentsOf: $0) }
      let saved = data.flatMap { try? JSONDecoder().decode(SidebarLayout.self, from: $0) }
      let fallback = workspace == .portfolio ? initial : SidebarLayout.defaultLayout(for: workspace)
      layouts[workspace] = (saved ?? fallback).normalized(for: workspace)
    }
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

  func layout(for workspace: SidebarWorkspace = .portfolio) -> SidebarLayout {
    layouts[workspace] ?? SidebarLayout.defaultLayout(for: workspace)
  }

  func revision(for workspace: SidebarWorkspace = .portfolio) -> Int {
    revisions[workspace, default: 0]
  }

  @discardableResult func save(
    _ layout: SidebarLayout, for workspace: SidebarWorkspace = .portfolio, revision expected: Int? = nil
  ) throws -> Bool {
    guard expected == nil || expected == revision(for: workspace) else { return false }
    let normalized = layout.normalized(for: workspace)
    guard normalized != self.layout(for: workspace) else { return true }
    let data = try JSONEncoder().encode(normalized)
    if let file = Self.storageFile(file, for: workspace) {
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: file, options: .atomic)
    }
    defaults?.set(data, forKey: Self.storageKey(for: workspace))
    revisions[workspace, default: 0] += 1
    layouts[workspace] = normalized
    return true
  }

  private static func storageKey(for workspace: SidebarWorkspace) -> String {
    workspace == .portfolio ? key : key + "." + workspace.rawValue
  }

  private static func storageFile(_ base: URL?, for workspace: SidebarWorkspace) -> URL? {
    guard workspace != .portfolio, let base else { return base }
    let name = base.deletingPathExtension().lastPathComponent + "-" + workspace.rawValue
    return base.deletingLastPathComponent().appendingPathComponent(name).appendingPathExtension(base.pathExtension)
  }
}
