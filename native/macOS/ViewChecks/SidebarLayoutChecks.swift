@testable import CockpitApp
import AppContracts
import Foundation

@MainActor func checkSidebarLayout() throws {
  let standard = SidebarLayout.standard
  let expected = Set(AppSection.allCases.filter { $0 != .settings }.map(\.rawValue))
  try require(Set(standard.groups.flatMap(\.entries)) == expected, "The sidebar includes every destination except fixed Settings")

  var draft = standard
  draft.move(.overview, to: "portfolio", relativeTo: .accounts, after: true)
  try require(draft.groups[0].sections.prefix(3) == [.securities, .accounts, .overview],
    "A forward move in one group uses the destination index after removing the source")
  draft.addGroup(named: "  My Daily Work  ")
  guard let daily = draft.groups.last, draft.groups.count == standard.groups.count + 1 else {
    throw CheckFailure(description: "Create a custom group")
  }
  try require(daily.customName == "My Daily Work", "Group names trim surrounding whitespace")
  draft.move(.transactions, to: daily.id)
  draft.move(.accounts, to: daily.id, relativeTo: .transactions)
  draft.moveGroup(daily.id, relativeTo: "portfolio", after: false)
  try require(draft.groups[0].sections == [.accounts, .transactions],
    "A reordered group keeps its cross-group moves in insertion order")

  let moved = draft
  draft.move(.accounts, to: "analysis", relativeTo: .transactions)
  draft.move(.settings, to: daily.id)
  draft.deleteGroup(daily.id, movingEntriesTo: nil)
  try require(draft == moved, "Invalid anchors, Settings moves and unsafe group removal leave the draft unchanged")

  draft.toggleVisibility(.accounts)
  draft.toggleVisibility(.settings)
  draft.setExpanded(false, groupID: daily.id)
  try require(draft.firstVisibleSection == .transactions && draft.isVisible(.settings),
    "Hidden entries do not become the fallback; Settings cannot be hidden")
  draft.deleteGroup(daily.id, movingEntriesTo: "analysis")
  try require(draft.groups.first { $0.id == "analysis" }?.sections.suffix(2) == [.accounts, .transactions]
    && !draft.isVisible(.accounts) && !draft.collapsed.contains(daily.id),
    "Deleting a populated group reassigns its entries in order and preserves visibility")
  var allHidden = draft
  allHidden.hidden = expected
  try require(allHidden.firstVisibleSection == .settings, "The fixed entry is the fallback when every destination is hidden")

  draft.groups[0].entries = ["unknown", "overview", "overview", "settings"]
  draft.groups[1].entries.removeAll { $0 == "payments" }
  draft.hidden.insert("unknown")
  draft.collapsed.insert("removed")
  draft.width = 800
  let repaired = draft.normalized()
  try require(Set(repaired.groups.flatMap(\.entries)) == expected
    && repaired.groups.flatMap(\.entries).count == expected.count
    && repaired.groupID(for: .payments) == "analysis"
    && repaired.width == SidebarLayout.maximumWidth
    && !repaired.hidden.contains("unknown") && !repaired.collapsed.contains("removed"),
    "Stored layouts repair missing, unknown and duplicate entries and clamp widths")

  var customized = repaired
  customized.renameGroup("portfolio", to: "  Favorites  ")
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let file = directory.appendingPathComponent("sidebar.json")
  let preferences = SidebarPreferences(file: file)
  let initialRevision = preferences.revision
  let saved = try preferences.save(customized, revision: initialRevision)
  let staleSaved = try preferences.save(.standard, revision: initialRevision)
  try require(saved && !staleSaved && SidebarPreferences(file: file).layout == customized,
    "A committed layout survives reload and a stale draft cannot overwrite it")
  try Data("corrupt".utf8).write(to: file, options: .atomic)
  try require(SidebarPreferences(file: file).layout == standard, "Corrupt sidebar preferences fall back to the factory layout")
}
