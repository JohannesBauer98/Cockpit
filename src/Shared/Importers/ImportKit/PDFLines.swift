import Foundation

/// Canonical Unicode and line splitting shared by providers with identical layout rules.
/// Empty lines are retained because provider parsers can use their positions.
package func pdfNormalizedLines(_ raw: String, collapsingWhitespace: Bool = false) -> [String] {
  raw.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines).map { line in
    collapsingWhitespace ? line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
      : line.trimmingCharacters(in: .whitespaces)
  }
}
