import Foundation

// Adapted from Apache Commons Math 3.6.1 SingularValueDecomposition and
// FastMath.hypot, Apache License 2.0. See native/ThirdParty for LICENSE/NOTICE.
// Source: https://github.com/apache/commons-math/tree/MATH_3_6_1
// This implementation preserves the operation ordering needed to compare PP's
// cent rounding and computes the full V matrix for null-space classification.
struct CommonsSVD {
  let u: [[Double]]
  let v: [[Double]]
  let singular: [Double]
  let tolerance: Double

  private static func scaledHypot(_ x: Double, _ y: Double) -> Double {
    if x.isInfinite || y.isInfinite { return .infinity }
    if x.isNaN || y.isNaN { return .nan }
    let ex = Int((x.bitPattern >> 52) & 0x7ff) - 1023
    let ey = Int((y.bitPattern >> 52) & 0x7ff) - 1023
    if ex > ey + 27 { return abs(x) }
    if ey > ex + 27 { return abs(y) }
    let middle = (ex + ey) / 2
    let sx = scalbn(x, Int32(-middle))
    let sy = scalbn(y, Int32(-middle))
    return scalbn(sqrt(sx * sx + sy * sy), Int32(middle))
  }

  init(_ input: [[Double]]) throws {
    let m = input.count
    guard let n = input.first?.count, n > 0, m >= n,
      input.allSatisfy({ $0.count == n && $0.allSatisfy(\.isFinite) })
    else {
      throw PortfolioCalculationError.unsupported("Ungültige Matrix für die Singulärwertzerlegung.")
    }
    var a = input
    var s = [Double](repeating: 0, count: n)
    var u = [[Double]](repeating: [Double](repeating: 0, count: n), count: m)
    var v = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
    var e = [Double](repeating: 0, count: n)
    var work = [Double](repeating: 0, count: m)
    let nct = min(m - 1, n)
    let nrt = max(0, n - 2)
    for k in 0..<max(nct, nrt) {
      if Task<Never, Never>.isCancelled { throw CancellationError() }
      if k < nct {
        for i in k..<m { s[k] = Self.scaledHypot(s[k], a[i][k]) }
        if s[k] != 0 {
          if a[k][k] < 0 { s[k] = -s[k] }
          for i in k..<m { a[i][k] /= s[k] }
          a[k][k] += 1
        }
        s[k] = -s[k]
      }
      for j in (k + 1)..<n {
        if k < nct && s[k] != 0 {
          var t = 0.0
          for i in k..<m { t += a[i][k] * a[i][j] }
          t = -t / a[k][k]
          for i in k..<m { a[i][j] += t * a[i][k] }
        }
        e[j] = a[k][j]
      }
      if k < nct { for i in k..<m { u[i][k] = a[i][k] } }
      if k < nrt {
        for i in (k + 1)..<n { e[k] = Self.scaledHypot(e[k], e[i]) }
        if e[k] != 0 {
          if e[k + 1] < 0 { e[k] = -e[k] }
          for i in (k + 1)..<n { e[i] /= e[k] }
          e[k + 1] += 1
        }
        e[k] = -e[k]
        if k + 1 < m && e[k] != 0 {
          for i in (k + 1)..<m { work[i] = 0 }
          for j in (k + 1)..<n { for i in (k + 1)..<m { work[i] += e[j] * a[i][j] } }
          for j in (k + 1)..<n {
            let t = -e[j] / e[k + 1]
            for i in (k + 1)..<m { a[i][j] += t * work[i] }
          }
        }
        for i in (k + 1)..<n { v[i][k] = e[i] }
      }
    }
    var p = n
    if nct < n { s[nct] = a[nct][nct] }
    if nrt + 1 < p { e[nrt] = a[nrt][p - 1] }
    e[p - 1] = 0
    for j in nct..<n {
      for i in 0..<m { u[i][j] = 0 }
      u[j][j] = 1
    }
    if nct > 0 {
      for k in stride(from: nct - 1, through: 0, by: -1) {
        if s[k] != 0 {
          for j in (k + 1)..<n {
            var t = 0.0
            for i in k..<m { t += u[i][k] * u[i][j] }
            t = -t / u[k][k]
            for i in k..<m { u[i][j] += t * u[i][k] }
          }
          for i in k..<m { u[i][k] = -u[i][k] }
          u[k][k] = 1 + u[k][k]
          if k > 1 { for i in 0..<(k - 1) { u[i][k] = 0 } }
        } else {
          for i in 0..<m { u[i][k] = 0 }
          u[k][k] = 1
        }
      }
    }
    for k in stride(from: n - 1, through: 0, by: -1) {
      if k < nrt && e[k] != 0 {
        for j in (k + 1)..<n {
          var t = 0.0
          for i in (k + 1)..<n { t += v[i][k] * v[i][j] }
          t = -t / v[k + 1][k]
          for i in (k + 1)..<n { v[i][j] += t * v[i][k] }
        }
      }
      for i in 0..<n { v[i][k] = 0 }
      v[k][k] = 1
    }
    let eps = 0x1.0p-52
    let tiny = 0x1.0p-966
    let pp = p - 1
    var iterations = 0
    while p > 0 {
      if Task<Never, Never>.isCancelled { throw CancellationError() }
      iterations += 1
      guard iterations <= max(1000, n * 100) else {
        throw PortfolioCalculationError.unsupported("Singulärwertzerlegung konvergiert nicht.")
      }
      var k = p - 2
      while k >= 0 {
        let threshold = tiny + eps * (abs(s[k]) + abs(s[k + 1]))
        if !(abs(e[k]) > threshold) {
          e[k] = 0
          break
        }
        k -= 1
      }
      var kind: Int
      if k == p - 2 {
        kind = 4
      } else {
        var ks = p - 1
        while ks >= k {
          if ks == k { break }
          let t = (ks != p ? abs(e[ks]) : 0) + (ks != k + 1 ? abs(e[ks - 1]) : 0)
          if abs(s[ks]) <= tiny + eps * t {
            s[ks] = 0
            break
          }
          ks -= 1
        }
        if ks == k {
          kind = 3
        } else if ks == p - 1 {
          kind = 1
        } else {
          kind = 2
          k = ks
        }
      }
      k += 1
      switch kind {
      case 1:
        var f = e[p - 2]
        e[p - 2] = 0
        if p - 2 >= k {
          for j in stride(from: p - 2, through: k, by: -1) {
            var t = Self.scaledHypot(s[j], f)
            let cs = s[j] / t
            let sn = f / t
            s[j] = t
            if j != k {
              f = -sn * e[j - 1]
              e[j - 1] = cs * e[j - 1]
            }
            for i in 0..<n {
              t = cs * v[i][j] + sn * v[i][p - 1]
              v[i][p - 1] = -sn * v[i][j] + cs * v[i][p - 1]
              v[i][j] = t
            }
          }
        }
      case 2:
        var f = e[k - 1]
        e[k - 1] = 0
        for j in k..<p {
          var t = Self.scaledHypot(s[j], f)
          let cs = s[j] / t
          let sn = f / t
          s[j] = t
          f = -sn * e[j]
          e[j] = cs * e[j]
          for i in 0..<m {
            t = cs * u[i][j] + sn * u[i][k - 1]
            u[i][k - 1] = -sn * u[i][j] + cs * u[i][k - 1]
            u[i][j] = t
          }
        }
      case 3:
        let scale = max(
          max(max(max(abs(s[p - 1]), abs(s[p - 2])), abs(e[p - 2])), abs(s[k])), abs(e[k]))
        let sp = s[p - 1] / scale
        let spm1 = s[p - 2] / scale
        let epm1 = e[p - 2] / scale
        let sk = s[k] / scale
        let ek = e[k] / scale
        let b = ((spm1 + sp) * (spm1 - sp) + epm1 * epm1) / 2
        let c = (sp * epm1) * (sp * epm1)
        var shift = 0.0
        if b != 0 || c != 0 {
          shift = sqrt(b * b + c)
          if b < 0 { shift = -shift }
          shift = c / (b + shift)
        }
        var f = (sk + sp) * (sk - sp) + shift
        var g = sk * ek
        for j in k..<(p - 1) {
          var t = Self.scaledHypot(f, g)
          var cs = f / t
          var sn = g / t
          if j != k { e[j - 1] = t }
          f = cs * s[j] + sn * e[j]
          e[j] = cs * e[j] - sn * s[j]
          g = sn * s[j + 1]
          s[j + 1] = cs * s[j + 1]
          for i in 0..<n {
            t = cs * v[i][j] + sn * v[i][j + 1]
            v[i][j + 1] = -sn * v[i][j] + cs * v[i][j + 1]
            v[i][j] = t
          }
          t = Self.scaledHypot(f, g)
          cs = f / t
          sn = g / t
          s[j] = t
          f = cs * e[j] + sn * s[j + 1]
          s[j + 1] = -sn * e[j] + cs * s[j + 1]
          g = sn * e[j + 1]
          e[j + 1] = cs * e[j + 1]
          if j < m - 1 {
            for i in 0..<m {
              t = cs * u[i][j] + sn * u[i][j + 1]
              u[i][j + 1] = -sn * u[i][j] + cs * u[i][j + 1]
              u[i][j] = t
            }
          }
        }
        e[p - 2] = f
      default:
        if s[k] <= 0 {
          s[k] = s[k] < 0 ? -s[k] : 0
          for i in 0...pp { v[i][k] = -v[i][k] }
        }
        while k < pp {
          if s[k] >= s[k + 1] { break }
          s.swapAt(k, k + 1)
          if k < n - 1 { for i in 0..<n { v[i].swapAt(k, k + 1) } }
          if k < m - 1 { for i in 0..<m { u[i].swapAt(k, k + 1) } }
          k += 1
        }
        p -= 1
      }
    }
    guard s.allSatisfy(\.isFinite), u.allSatisfy({ $0.allSatisfy(\.isFinite) }),
      v.allSatisfy({ $0.allSatisfy(\.isFinite) })
    else {
      throw PortfolioCalculationError.unsupported(
        "Singulärwertzerlegung erzeugt nichtendliche Werte.")
    }
    let computedTolerance = max(Double(m) * s[0] * eps, sqrt(Double.leastNormalMagnitude))
    guard computedTolerance.isFinite else {
      throw PortfolioCalculationError.unsupported(
        "Singulärwertzerlegung überschreitet den endlichen Wertebereich.")
    }
    self.u = u
    self.v = v
    singular = s
    tolerance = computedTolerance
  }

  var rank: Int { singular.filter { $0 > tolerance }.count }

  func solve(_ target: [Double]) throws -> [Double] {
    let m = u.count
    let n = singular.count
    guard target.count == m && target.allSatisfy(\.isFinite) else {
      throw PortfolioCalculationError.unsupported(
        "Ungültiger Zielvektor für die Singulärwertzerlegung.")
    }
    // Commons constructs V * (inverse(S) * U-transpose) first and then
    // multiplies by the target; retain that order near half-cent boundaries.
    var result = [Double](repeating: 0, count: n)
    for i in 0..<n {
      if Task<Never, Never>.isCancelled { throw CancellationError() }
      var total = 0.0
      for j in 0..<m {
        var inverse = 0.0
        for k in 0..<n {
          let factor = singular[k] > tolerance ? 1 / singular[k] : 0
          inverse += v[i][k] * (u[j][k] * factor)
        }
        total += inverse * target[j]
      }
      result[i] = total
    }
    guard result.allSatisfy(\.isFinite) else {
      throw PortfolioCalculationError.unsupported(
        "Gleichungssystem erzeugt eine nichtendliche Lösung.")
    }
    return result
  }
}

public struct LeastSquaresSolution: Sendable, Equatable {
  public var values: [Double]
  public var rank: Int
  public var ambiguous: [Bool]
}

/// Solves a finite real system in the least-squares/minimum-norm sense using
/// the same padded Commons Math SVD as PP's rebalancing model.
public func solvePortfolioLeastSquares(_ coefficients: [[Double]], target: [Double]) throws
  -> LeastSquaresSolution
{
  guard let columns = coefficients.first?.count, columns > 0, columns <= 128,
    coefficients.count == target.count, coefficients.count <= 512
  else {
    throw PortfolioCalculationError.unsupported("Ungültige Größe des Gleichungssystems.")
  }
  let rows = max(coefficients.count, columns)
  var padded = coefficients
  var rhs = target
  while padded.count < rows {
    padded.append([Double](repeating: 0, count: columns))
    rhs.append(0)
  }
  let svd = try CommonsSVD(padded)
  let values = try svd.solve(rhs)
  let tolerance = max(
    Double(max(coefficients.count, columns)) * svd.singular[0] * 0x1.0p-50,
    sqrt(Double.leastNormalMagnitude))
  let ambiguous = (0..<columns).map { i in
    (svd.rank..<columns).contains { abs(svd.v[i][$0]) >= tolerance }
  }
  return LeastSquaresSolution(values: values, rank: svd.rank, ambiguous: ambiguous)
}
