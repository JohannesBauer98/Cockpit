import Foundation

/// Structured so callers can group historical/latest failures without parsing prose.
public struct QuoteCurrencyConflict: Error, LocalizedError, Sendable, Equatable {
  public let provider: String
  public let quoted: String
  public let expected: String

  public init(provider: String, quoted: String, expected: String) {
    self.provider = provider
    self.quoted = quoted
    self.expected = expected
  }

  public var errorDescription: String? {
    "\(provider) supplies \(quoted); the security expects \(expected)."
  }
}
