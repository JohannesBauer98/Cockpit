import CryptoKit
import Foundation
import PortfolioCore

/// Short-lived, bounded cache of complete downloads. Credentials are only retained as a digest.
/// A later start date can reuse a wider history; a request for older prices must fetch again.
public actor QuoteResponseCache {
  public static let shared = QuoteResponseCache()
  private struct Entry {
    var from: String
    var result: QuoteResult
    var expires: Date
    var access: UInt64
  }
  private var entries: [String: Entry] = [:]
  private var access: UInt64 = 0
  private let lifetime: TimeInterval
  private let capacity: Int

  public init(lifetime: TimeInterval = 300, capacity: Int = 50) {
    self.lifetime = max(0, lifetime)
    self.capacity = max(1, capacity)
  }

  public nonisolated static func key(for security: Security, credential: String) -> String {
    let values: [String: Any] = [
      "feed": security.feed ?? "",
      "ticker": security.ticker?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? "",
      "currency": security.currency, "url": security.feedUrl ?? "",
      "properties": security.feedProperties ?? [:], "credential": credential,
    ]
    let data = try! JSONSerialization.data(withJSONObject: values, options: [.sortedKeys])
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  public func lookup(key: String, from: String, now: Date = Date()) -> QuoteResult? {
    guard var entry = entries[key] else { return nil }
    guard entry.expires > now else {
      entries.removeValue(forKey: key)
      return nil
    }
    guard entry.from <= from else { return nil }
    access &+= 1
    entry.access = access
    entries[key] = entry
    return entry.result
  }

  public func store(_ result: QuoteResult, key: String, from: String, now: Date = Date()) {
    guard !result.prices.isEmpty, lifetime > 0 else { return }
    entries = entries.filter { $0.value.expires > now }
    if let existing = entries[key], existing.from < from { return }
    if entries[key] == nil, entries.count >= capacity,
      let oldest = entries.min(by: { $0.value.access < $1.value.access })?.key
    {
      entries.removeValue(forKey: oldest)
    }
    access &+= 1
    entries[key] = Entry(
      from: from, result: result, expires: now.addingTimeInterval(lifetime), access: access)
  }
}
