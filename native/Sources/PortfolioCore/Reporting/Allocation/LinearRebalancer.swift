import Foundation

/// One PP rebalancing equation; `targetCents` is in minor currency units.
public struct LinearRebalancingConstraint: Sendable, Equatable {
  public var weights: [String: Double]
  public var targetCents: Int64
  public init(weights: [String: Double], targetCents: Int64) {
    self.weights = weights
    self.targetCents = targetCents
  }
}
public struct LinearRebalancingValue: Sendable, Equatable {
  public var cents: Int64
  public var ambiguous: Bool
  public var exact: Bool
}
private struct LinearResult {
  var values: [String: Int64]
  var ambiguous: Set<String>
  var inexact: Set<String>
}
func ppRoundCents(_ value: Double) throws -> Int64 {
  guard value.isFinite, value >= -9_007_199_254_740_991, value <= 9_007_199_254_740_991 else {
    throw PortfolioCalculationError.unsupported(
      "Umschichtung überschreitet die unterstützte Präzision.")
  }
  // Avoid adding 0.5 to large integral Doubles: that addition itself can
  // round to a neighboring integer, unlike Java Math.round.
  let base = floor(value)
  let rounded = value - base >= 0.5 ? base + 1 : base
  guard let answer = Int64(exactly: rounded) else {
    throw PortfolioCalculationError.unsupported("Umschichtungsbetrag ist nicht darstellbar.")
  }
  return answer
}
private func solveLinearConstraints(_ constraints: [LinearRebalancingConstraint]) throws
  -> LinearResult
{
  let equations = constraints.filter { !$0.weights.isEmpty }
  let ids = Set(equations.flatMap { $0.weights.keys }).sorted()
  if ids.isEmpty { return LinearResult(values: [:], ambiguous: [], inexact: []) }
  guard ids.count <= 128, equations.count <= 512,
    equations.allSatisfy({ equation in
      equation.weights.values.allSatisfy { $0.isFinite && abs($0) <= 1_000_000 }
        && equation.targetCents >= -9_007_199_254_740_991
        && equation.targetCents <= 9_007_199_254_740_991
    })
  else {
    throw PortfolioCalculationError.unsupported(
      "Umschichtungsgleichungen sind ungültig oder zu groß.")
  }
  let matrix = equations.map { equation in ids.map { equation.weights[$0] ?? 0 } }
  let rows = max(matrix.count, ids.count)
  var padded = matrix
  var rhs = equations.map { Double($0.targetCents) }
  while padded.count < rows {
    padded.append([Double](repeating: 0, count: ids.count))
    rhs.append(0)
  }
  let svd = try CommonsSVD(padded)
  let solution = try svd.solve(rhs)
  let tol = max(
    Double(max(matrix.count, ids.count)) * svd.singular[0] * 0x1.0p-50,
    sqrt(Double.leastNormalMagnitude))
  let matrixMax = max(Double.leastNormalMagnitude, matrix.flatMap { $0 }.map(abs).max() ?? 0)
  let solutionMax = max(Double.leastNormalMagnitude, solution.map(abs).max() ?? 0)
  var inexact: Set<String> = []
  for (i, equation) in equations.enumerated() {
    var actual = 0.0
    for j in ids.indices { actual += matrix[i][j] * solution[j] }
    if abs(actual - rhs[i]) >= tol * matrixMax * solutionMax {
      inexact.formUnion(equation.weights.keys)
    }
  }
  var ambiguous: Set<String> = []
  for i in ids.indices where (svd.rank..<ids.count).contains(where: { abs(svd.v[i][$0]) >= tol }) {
    ambiguous.insert(ids[i])
  }
  var values: [String: Int64] = [:]
  for i in ids.indices { values[ids[i]] = try ppRoundCents(solution[i]) }
  return LinearResult(values: values, ambiguous: ambiguous, inexact: inexact)
}

/// PP fixed-sum least-squares solver. PP chooses an arbitrary inexact variable
/// from a Java HashSet; this implementation chooses its lexicographically first
/// ID, so underdetermined/inexact cent allocations may differ while the fixed
/// total and reported exactness/ambiguity remain explicit.
public func solvePortfolioRebalancing(
  _ constraints: [LinearRebalancingConstraint], totalCents: Int64
) throws -> [String: LinearRebalancingValue] {
  guard totalCents >= -9_007_199_254_740_991, totalCents <= 9_007_199_254_740_991 else {
    throw PortfolioCalculationError.unsupported(
      "Umschichtungsbetrag überschreitet die unterstützte Präzision.")
  }
  var result = try solveLinearConstraints(constraints)
  if let removed = result.inexact.sorted().first {
    var remainder = totalCents
    for (id, amount) in result.values where !result.inexact.contains(id) {
      let (value, overflow) = remainder.subtractingReportingOverflow(amount)
      guard !overflow else {
        throw PortfolioCalculationError.unsupported("Umschichtungsbetrag ist zu groß.")
      }
      remainder = value
    }
    var reduced: [LinearRebalancingConstraint] = []
    for equation in constraints where !Set(equation.weights.keys).isDisjoint(with: result.inexact) {
      let factor = equation.weights[removed] ?? 0
      var weights = equation.weights
      weights.removeValue(forKey: removed)
      if factor > 0x1.0p-53 {
        for id in result.inexact where id != removed { weights[id, default: 0] -= factor }
      }
      let subtract = try ppRoundCents(Double(remainder) * factor)
      let (target, overflow) = equation.targetCents.subtractingReportingOverflow(subtract)
      guard !overflow else {
        throw PortfolioCalculationError.unsupported("Umschichtungsbetrag ist zu groß.")
      }
      reduced.append(LinearRebalancingConstraint(weights: weights, targetCents: target))
    }
    let replacement = try solveLinearConstraints(reduced)
    var used: Int64 = 0
    for (id, amount) in replacement.values {
      result.values[id] = amount
      let (sum, overflow) = used.addingReportingOverflow(amount)
      guard !overflow else {
        throw PortfolioCalculationError.unsupported("Umschichtungsbetrag ist zu groß.")
      }
      used = sum
    }
    let (amount, overflow) = remainder.subtractingReportingOverflow(used)
    guard !overflow else {
      throw PortfolioCalculationError.unsupported("Umschichtungsbetrag ist zu groß.")
    }
    result.values[removed] = amount
  }
  return result.values.mapValues { _ in
    LinearRebalancingValue(cents: 0, ambiguous: false, exact: false)
  }
  .merging(
    result.values.map { id, amount in
      (
        id,
        LinearRebalancingValue(
          cents: amount, ambiguous: result.ambiguous.contains(id),
          exact: !result.inexact.contains(id))
      )
    }, uniquingKeysWith: { _, replacement in replacement })
}
