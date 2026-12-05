import CryptoKit
import Foundation

/// Retrieval activity is local application metadata, never PP interchange data.
package struct MarketDataActivity: Codable, Equatable {
  package struct Retrieval: Codable, Equatable {
    package var lastChecked: Date?
    package var lastSucceeded: Date?
    package var lastUpdated: Date?
    package var failed = false
    package var failedSecurityIDs: Set<String>?

    package mutating func finish(
      at date: Date, succeeded: Bool, changed: Bool, failedSecurityIDs: Set<String>? = nil
    ) {
      lastChecked = date
      failed = !succeeded
      self.failedSecurityIDs = succeeded ? nil : failedSecurityIDs
      if succeeded { lastSucceeded = date }
      if changed { lastUpdated = date }
    }

    package init(
      lastChecked: Date? = nil, lastSucceeded: Date? = nil, lastUpdated: Date? = nil,
      failed: Bool = false
    ) {
      self.lastChecked = lastChecked
      self.lastSucceeded = lastSucceeded
      self.lastUpdated = lastUpdated
      self.failed = failed
    }
  }
  package var quotes = Retrieval()
  package var exchangeRates = Retrieval()

  private struct Record: Codable {
    let createdAt: Date?
    let activity: MarketDataActivity
  }

  private static func file(database: URL, directory: URL) -> URL {
    let path = database.resolvingSymlinksInPath().standardizedFileURL.path
    let key = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
    return directory.appendingPathComponent("market-data-activity").appendingPathComponent(
      key + ".json")
  }

  package static func load(database: URL, directory: URL) -> Self {
    guard let data = try? Data(contentsOf: file(database: database, directory: directory)),
      let record = try? JSONDecoder().decode(Record.self, from: data),
      record.createdAt == (try? database.resourceValues(forKeys: [.creationDateKey]).creationDate)
    else { return Self() }
    return record.activity
  }

  package func save(database: URL, directory: URL) throws {
    let destination = Self.file(database: database, directory: directory)
    try FileManager.default.createDirectory(
      at: destination.deletingLastPathComponent(),
      withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let record = Record(
      createdAt: try database.resourceValues(forKeys: [.creationDateKey]).creationDate,
      activity: self)
    try JSONEncoder().encode(record).write(to: destination, options: .atomic)
  }

  package init(quotes: Retrieval = Retrieval(), exchangeRates: Retrieval = Retrieval()) {
    self.quotes = quotes
    self.exchangeRates = exchangeRates
  }
}
