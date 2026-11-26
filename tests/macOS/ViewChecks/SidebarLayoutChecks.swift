@testable import CockpitApp
import AppContracts
import FeatureRealEstate
import Foundation

@MainActor func checkSidebarLayout() throws {
  let standard = SidebarLayout.standard
  let expected = Set(AppSection.allCases.filter { $0 != .settings }.map(\.rawValue))
  try require(Set(standard.groups.flatMap(\.entries)) == expected, "The sidebar includes every destination except fixed Settings")

  var draft = standard
  draft.move(.section(.overview), to: "portfolio", relativeTo: .section(.accounts), after: true)
  try require(draft.groups[0].destinations.prefix(3) == [.section(.securities), .section(.accounts), .section(.overview)],
    "A forward move in one group uses the destination index after removing the source")
  draft.addGroup(named: "  My Daily Work  ")
  guard let daily = draft.groups.last, draft.groups.count == standard.groups.count + 1 else {
    throw CheckFailure(description: "Create a custom group")
  }
  try require(daily.customName == "My Daily Work", "Group names trim surrounding whitespace")
  draft.move(.section(.transactions), to: daily.id)
  draft.move(.section(.accounts), to: daily.id, relativeTo: .section(.transactions))
  draft.moveGroup(daily.id, relativeTo: "portfolio", after: false)
  try require(draft.groups[0].destinations == [.section(.accounts), .section(.transactions)],
    "A reordered group keeps its cross-group moves in insertion order")

  let moved = draft
  draft.move(.section(.accounts), to: "analysis", relativeTo: .section(.transactions))
  draft.move(.settings, to: daily.id)
  draft.deleteGroup(daily.id, movingEntriesTo: nil)
  try require(draft == moved, "Invalid anchors, Settings moves and unsafe group removal leave the draft unchanged")

  draft.toggleVisibility(.section(.accounts))
  draft.toggleVisibility(.settings)
  draft.setExpanded(false, groupID: daily.id)
  try require(draft.firstVisibleDestination == .section(.transactions) && draft.isVisible(.settings),
    "Hidden entries do not become the fallback; Settings cannot be hidden")
  draft.deleteGroup(daily.id, movingEntriesTo: "analysis")
  try require(draft.groups.first { $0.id == "analysis" }?.destinations.suffix(2) == [.section(.accounts), .section(.transactions)]
    && !draft.isVisible(.section(.accounts)) && !draft.collapsed.contains(daily.id),
    "Deleting a populated group reassigns its entries in order and preserves visibility")
  var allHidden = draft
  allHidden.hidden = expected
  try require(allHidden.firstVisibleDestination == .settings, "The fixed entry is the fallback when every destination is hidden")

  draft.groups[0].entries = ["unknown", "overview", "overview", "settings"]
  draft.groups[1].entries.removeAll { $0 == "payments" }
  draft.hidden.insert("unknown")
  draft.collapsed.insert("removed")
  draft.width = 800
  let repaired = draft.normalized()
  try require(Set(repaired.groups.flatMap(\.entries)) == expected
    && repaired.groups.flatMap(\.entries).count == expected.count
    && repaired.groupID(for: .section(.payments)) == "analysis"
    && repaired.width == SidebarLayout.maximumWidth
    && !repaired.hidden.contains("unknown") && !repaired.collapsed.contains("removed"),
    "Stored layouts repair missing, unknown and duplicate entries and clamp widths")

  var customized = repaired
  customized.renameGroup("portfolio", to: "  Favorites  ")
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let file = directory.appendingPathComponent("sidebar.json")
  let preferences = SidebarPreferences(file: file)
  let initialRevision = preferences.revision()
  let saved = try preferences.save(customized, revision: initialRevision)
  let staleSaved = try preferences.save(.standard, revision: initialRevision)
  try require(saved && !staleSaved && SidebarPreferences(file: file).layout() == customized,
    "A committed layout survives reload and a stale draft cannot overwrite it")

  let combined = preferences.layout(for: .combined)
  try require(combined.groups.flatMap(\.destinations) == [
    .workspace(.combined), .workspace(.portfolio), .workspace(.realEstate),
  ], "The combined sidebar includes the landing page and both workspace links")
  let defaultEstate = SidebarLayout.defaultLayout(for: .realEstate)
  let estateDestinations: [SidebarDestination] = [.workspace(.combined)] + RealEstateSection.allCases.map(SidebarDestination.estate)
  try require(Set(defaultEstate.groups.flatMap(\.destinations)) == Set(estateDestinations),
    "The property sidebar starts with every property section and the combined overview")
  var estate = preferences.layout(for: .realEstate)
  estate.move(.estate(.construction), to: "estate")
  estate.toggleVisibility(.estate(.rental))
  estate.groups[0].entries.append("accounts")
  let savedEstate = try preferences.save(estate, for: .realEstate, revision: 0)
  let reloaded = SidebarPreferences(file: file)
  try require(savedEstate && reloaded.layout() == customized && reloaded.layout(for: .combined) == combined
    && reloaded.layout(for: .realEstate).groupID(for: .estate(.construction)) == "estate"
    && reloaded.layout(for: .realEstate).groupID(for: .section(.accounts)) == nil
    && !reloaded.layout(for: .realEstate).isVisible(.estate(.rental)),
    "Workspace-specific changes persist without overwriting the saved portfolio sidebar or admitting unrelated entries")
  try require(SidebarDestination(id: "estate.construction") == .estate(.construction)
    && SidebarDestination(id: "workspace.combined") == .workspace(.combined),
    "Workspace and property destinations round-trip through the same IDs used by Search")
  try Data("corrupt".utf8).write(to: file, options: .atomic)
  try require(SidebarPreferences(file: file).layout() == standard, "Corrupt sidebar preferences fall back to the factory layout")
}
