import Foundation
import PortfolioCore

@testable import VermoegenApp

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
    "The distribution counts zero-value categories without drawing zero-size slices")
  try require(
    distribution.segments.count == 5
      && distribution.segments.reduce(Decimal.zero, { $0 + $1.value }) == 100,
    "The distribution groups small categories and preserves the portfolio total")
  try require(
    distribution.segments.first?.colorIndex == 0
      && distribution.segments.last?.colorIndex == nil,
    "Chart category colors stay tied to tree order and Other uses a neutral color")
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
}
