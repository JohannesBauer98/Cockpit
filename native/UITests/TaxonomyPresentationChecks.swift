import Foundation
import PortfolioCore

@testable import CockpitApp

@MainActor func checkTaxonomyPresentation() throws {
  func report(_ values: [String?], total: String? = "100") throws -> TaxonomyAllocation {
    var rows: [[String: Any]] = [
      [
        "categoryId": "root", "name": "Root", "depth": 0,
        "actualValue": total as Any? ?? NSNull(), "actualPercent": 100, "targetPercent": 100,
      ]
    ]
    rows += values.enumerated().map { index, value in
      [
        "categoryId": "category-\(index)", "name": "Category \(index)", "depth": 1,
        "actualValue": value as Any? ?? NSNull(), "actualPercent": 20, "targetPercent": 30,
      ]
    }
    let data = try JSONSerialization.data(withJSONObject: [
      "currency": "EUR", "totalValue": total as Any? ?? NSNull(), "items": rows, "warnings": [],
    ])
    return try JSONDecoder().decode(TaxonomyAllocation.self, from: data)
  }
  let balanced = try report(["70", "10", "10", "7", "2", "1", "0"])
  let distribution = TaxonomyDistribution(balanced)
  try require(
    distribution.canChart && distribution.categoryCount == 7,
    "The distribution counts zero-value categories for the shared legends")
  try require(
    distribution.segments.count == 7
      && distribution.segments.reduce(Decimal.zero, { $0 + $1.value }) == 100,
    "The distribution retains every category in tree order and preserves the portfolio total")
  try require(
    distribution.segments.first?.colorIndex == 0
      && distribution.segments.last?.colorIndex == 6,
    "Chart category colors stay tied to tree order, including zero-value categories")
  let overlapping = Classification(
    id: "root", name: "Root",
    children: [
      Classification(
        id: "child", name: "Child",
        assignments: [
          ClassificationAssignment(vehicleId: "asset", weight: "6000")
        ])
    ], assignments: [ClassificationAssignment(vehicleId: "asset", weight: "6000")])
  try require(
    TaxonomyDistribution.hasOverlappingAssignments(overlapping),
    "Overlapping assignments are detected across parents and nested categories")
  try require(
    !TaxonomyDistribution(balanced, hasOverlappingAssignments: true).canChart,
    "Unassigned capital cannot hide an overlapping assignment behind a seemingly valid total")
  var split = overlapping
  split.assignments[0].weight = "4000"
  try require(
    !TaxonomyDistribution.hasOverlappingAssignments(split),
    "Splitting an asset across categories remains supported when its weights total 100 percent")
  let partial = TaxonomyDistribution(try report(["60", "20"]))
  try require(
    partial.segments.last?.value == 20 && partial.segments.reduce(0, { $0 + $1.value }) == 100,
    "Unassigned or directly assigned capital remains visible in the partition")
  let direct = TaxonomyDistribution(try report([]))
  try require(
    direct.canChart && direct.segments.first?.value == 100,
    "A classification with only root assignments does not show an empty ring")
  let invalidValues: [[String?]] = [["110"], ["110", "-10"], ["60", nil]]
  for values in invalidValues {
    let invalid = TaxonomyDistribution(try report(values))
    try require(
      !invalid.canChart,
      "Overlapping, negative or unknown category values cannot produce a misleading donut")
  }
  let zero = TaxonomyDistribution(try report(["0"], total: "0"))
  let missing = TaxonomyDistribution(try report(["10"], total: nil))
  try require(
    !zero.canChart && !missing.canChart,
    "Zero and missing totals cannot create chart divisions")
  try require(
    TaxonomyDistribution.percentagePointDifference(balanced.items[1]) == -10,
    "Deviation compares actual and target percentages without changing currency adjustments")
  var unknown = balanced.items[1]
  unknown.targetPercent = nil
  try require(
    TaxonomyDistribution.percentagePointDifference(unknown) == nil,
    "An unknown target stays unknown rather than being interpreted as zero")
  unknown.targetPercent = .infinity
  try require(
    TaxonomyDistribution.percentagePointDifference(unknown) == nil,
    "Invalid percentages cannot reach formatted deviation values")
  try require(
    TaxonomyDistribution.colorIndex(balanced.items[0], in: balanced.items) == nil
      && TaxonomyDistribution.colorIndex(balanced.items[2], in: balanced.items) == 1,
    "The root is neutral and comparison rows share the chart category colors")
  try require(
    L10n.text("Current Distribution") == "Aktuelle Verteilung"
      && L10n.text("%@ pp", "−10,00") == "−10,00 PP", "New allocation copy is localized")

  var taxonomy = Taxonomy(
    id: "tax", name: "Targets",
    root: Classification(
      id: "root", name: "Root",
      children: [
        Classification(
          id: "category-0", name: "Equity", weight: "7000",
          children: [Classification(id: "nested", name: "Nested", weight: "10000")]),
        Classification(id: "category-1", name: "Cash", weight: "2000"),
        Classification(id: "category-2", name: "Zero", weight: "0"),
      ]))
  let target = TaxonomyDistribution(target: taxonomy)
  try require(
    target.canChart && target.total == 100 && target.assignedTargetWeight == 90
      && target.segments.map(\.value) == [70, 20, 0, 10]
      && target.warning?.contains("10,00") == true,
    "A 90% target shows the exact saved top-level weights, zero-weight categories and a gray 10% remainder without normalization"
  )
  try require(
    target.segments.prefix(3).map(\.colorIndex) == distribution.segments.prefix(3).map(\.colorIndex)
      && target.segments.last?.colorIndex == nil,
    "Actual and target colors agree and the unallocated target has a neutral color")
  taxonomy.root.children[1].weight = "3000"
  let full = TaxonomyDistribution(target: taxonomy)
  try require(
    full.canChart && full.assignedTargetWeight == 100 && full.segments.count == 3
      && full.warning == nil,
    "A complete target has no artificial remainder or warning")
  taxonomy.root.children[1].weight = "4000"
  let excessive = TaxonomyDistribution(target: taxonomy)
  try require(
    !excessive.canChart && excessive.assignedTargetWeight == 110
      && excessive.warning?.contains("100 %,") == true,
    "Excessive targets are explained instead of silently rescaled")
  for weight in [nil, "invalid", "-100"] as [String?] {
    taxonomy.root.children[1].weight = weight
    let invalid = TaxonomyDistribution(target: taxonomy)
    try require(
      !invalid.canChart && invalid.warning != nil,
      "Missing or invalid target weights have an explicit unavailable state")
  }
  taxonomy.root.children = []
  let empty = TaxonomyDistribution(target: taxonomy)
  try require(
    empty.canChart && empty.assignedTargetWeight == 0 && empty.segments.map(\.value) == [100],
    "An empty classification has a fully unallocated target")
  try require(
    L10n.text("Desired Distribution") == "Gewünschte Verteilung",
    "The desired distribution is localized")
}
