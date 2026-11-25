import DesignSystem
import PortfolioCore

@testable import CockpitApp

struct CheckTaxonomyAssignmentListScenario: ViewCheckSuite {
  static let name = "allocation.assignmentlist"

  static func run() throws {
    let document = PortfolioDocument(
      baseCurrency: "EUR",
      securities: [
        Security(id: "security", name: "Example fund", currency: "EUR"),
        Security(id: "old-security", name: "Old fund", currency: "EUR", retired: true),
        Security(id: "available-security", name: "Available fund", currency: "EUR",
          isin: "DE0000000001", wkn: "ABC123", ticker: "FUND", retired: false),
      ],
      accounts: [
        Account(id: "account", name: "Cash", currency: "EUR", retired: false),
        Account(id: "old-account", name: "Old cash", currency: "EUR", retired: true),
        Account(id: "available-account", name: "Available cash", currency: "EUR"),
        Account(id: "available-old-account", name: "Available old cash", currency: "EUR", retired: true),
      ],
      portfolios: [Portfolio(id: "depot", name: "Example depot")], transactions: [])
    let assignments = [
      ClassificationAssignment(vehicleId: "old-account", weight: "2500", rank: 3),
      ClassificationAssignment(vehicleId: "security", weight: "7500"),
      ClassificationAssignment(vehicleId: "account", weight: "10000"),
      ClassificationAssignment(vehicleId: "old-security", weight: "3000"),
      ClassificationAssignment(vehicleId: "missing", weight: "5000"),
    ]
    let original = Classification(id: "category", name: "Category", assignments: assignments)
    let active = TaxonomyAssignmentList(document: document, assignments: assignments)
    let inactive = TaxonomyAssignmentList(document: document, assignments: assignments, visibility: .inactive)
    let all = TaxonomyAssignmentList(document: document, assignments: assignments, visibility: .all)
    try require(
      active.entries.map(\.assignment.vehicleId) == ["security", "account", "missing"]
        && inactive.entries.map(\.assignment.vehicleId) == ["old-account", "old-security", "missing"]
        && all.entries.map(\.assignment) == assignments,
      "One status filter applies to accounts and securities; unresolved references remain repairable")
    try require(
      active.entries.map(\.index) == [1, 2, 4] && inactive.entries.map(\.index) == [0, 3, 4],
      "Editing and deleting filtered rows uses original draft indices rather than visible offsets")
    try require(
      active.totalCount == 5 && active.inactiveCount == 2 && active.hiddenCount == 2
        && inactive.hiddenCount == 2 && all.hiddenCount == 0,
      "Counts include hidden assignments so default filtering cannot suggest their removal")
    try require(
      active.options.map(\.id) == ["available-account", "available-security"]
        && inactive.options.map(\.id) == ["available-old-account"]
        && all.options.map(\.id) == ["available-account", "available-security", "available-old-account"],
      "The chooser shares the filter, treats missing retired flags as active and excludes already assigned assets")
    try require(
      all.options.allSatisfy { $0.id != "depot" }
        && all.entries.first?.asset?.kind == .account
        && all.entries[1].asset?.kind == .security
        && all.entries.last?.asset == nil,
      "Only supported classification vehicles are offered and missing references have no fabricated status")
    try require(
      all.matchingOptions(search: "", type: .securities).map(\.id) == ["available-security"]
        && all.matchingOptions(search: "", type: .accounts).map(\.id)
          == ["available-account", "available-old-account"]
        && inactive.matchingOptions(search: "", type: .securities).isEmpty,
      "Chooser type filters intersect with status without changing existing assignments")
    for query in [" fund ", "de0000000001", "abc123", "FUND"] {
      try require(
        all.matchingOptions(search: query, type: .all).map(\.id) == ["available-security"],
        "Chooser search finds names, ISINs, WKNs and tickers independently of letter case")
    }
    try require(
      all.matchingOptions(search: "EUR", type: .accounts).count == 2
        && all.matchingOptions(search: "missing", type: .all).isEmpty
        && all.matchingOptions(search: "Cash", type: .securities).isEmpty
        && all.entries.map(\.assignment) == assignments,
      "Account currency is searchable; empty searches and type mismatches never alter assignments")
    var edited = original
    edited.assignments[active.entries[0].index].weight = "6000"
    edited.assignments.remove(at: inactive.entries[1].index)
    try require(
      edited.assignments.map(\.vehicleId) == ["old-account", "security", "account", "missing"]
        && edited.assignments[0] == assignments[0] && edited.assignments[1].weight == "6000"
        && original.assignments == assignments,
      "Editing an active row and removing an inactive row preserves hidden assignments, weights and ranks")
    let root = Classification(id: "root", name: "Root", weight: "10000", children: [
      Classification(id: "growth", name: "Growth", weight: "7000",
        assignments: [.init(vehicleId: "security", weight: "7000", rank: 4)]),
      Classification(id: "reserve", name: "Reserve", weight: "3000",
        assignments: [.init(vehicleId: "security", weight: "3000", rank: 7)]),
    ])
    let growth = TaxonomyWeights.key(category: "growth", vehicle: "security")
    let reserve = TaxonomyWeights.key(category: "reserve", vehicle: "security")
    var weights = TaxonomyWeights(drafts: [growth: "70,5", reserve: "29.50"])
    let saved = try weights.validatedTaxonomy(id: "test", name: "Classification", root: root)
    try require(
      saved.root.children.map { $0.assignments[0].weight } == ["7050", "2950"]
        && saved.root.children.map { $0.assignments[0].rank } == [4, 7]
        && root.children[0].assignments[0].weight == "7000",
      "Shared editor preserves ranks and the source draft while saving both decimal formats exactly")
    weights.drafts[reserve] = "30.01"
    try require((try? weights.validatedTaxonomy(id: "test", name: "Classification", root: root)) == nil,
      "The two editors must reject an asset assigned to more than 100% across subgroups")

    var tree = root
    tree.children[0].children = [Classification(id: "child", name: "Child", weight: "10000")]
    let growthBranch = tree.children[0]
    let reserveBranch = tree.children[1]
    let initialTree = tree
    for (source, placement) in [("root", TaxonomyCategoryPlacement.inside("reserve")),
      ("growth", .inside("growth")), ("growth", .inside("child")), ("growth", .before("child")),
      ("reserve", .after("root")), ("reserve", .inside("missing"))] {
      try require(!placement.move(source, in: &tree) && tree == initialTree,
        "Invalid moves leave the root, the branch and its descendants untouched")
    }
    try require(TaxonomyCategoryPlacement.after("reserve").move("growth", in: &tree)
      && tree.children == [reserveBranch, growthBranch], "Reordering keeps each complete category branch")
    try require(TaxonomyCategoryPlacement.inside("child").move("reserve", in: &tree)
      && tree.children.map(\.id) == ["growth"]
      && tree.children[0].children[0].children == [reserveBranch], "Categories can move into a nested destination")
    try require(TaxonomyCategoryPlacement.before("growth").move("reserve", in: &tree)
      && tree.children == [reserveBranch, growthBranch], "Dropping at an edge can lift a branch back to the top level")

    var oldRoot = Classification(id: "equity", name: "Equity", weight: "6500",
      assignments: [ClassificationAssignment(vehicleId: "security", weight: "10000", rank: 7)])
    var pending = ["equity": "65", "equity/security": "75"]
    useRootAsMainTaxonomyCategory(&oldRoot, drafts: &pending)
    let parent = oldRoot.id
    let added = addTaxonomyCategory(to: &oldRoot, under: parent)
    let reorganized = try TaxonomyWeights(drafts: pending)
      .validatedTaxonomy(id: "test", name: "Asset Classes", root: oldRoot)
    try require(reorganized.root.assignments.isEmpty
      && reorganized.root.children.map(\.id) == ["equity", added]
      && reorganized.root.children.map(\.weight) == ["10000", "0"]
      && reorganized.root.children[0].assignments == [.init(vehicleId: "security", weight: "7500", rank: 7)],
      "The assigned root becomes a main category and retains the assignment draft beside the new category")

    let empty = TaxonomyAssignmentList(document: document, assignments: [])
    try require(empty.entries.isEmpty && empty.totalCount == 0 && empty.hiddenCount == 0,
      "An empty category is distinct from a category whose assignments are hidden")
  }
}
