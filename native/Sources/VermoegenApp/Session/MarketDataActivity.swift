import CryptoKit
import Foundation

/// Retrieval activity is local application metadata, never PP interchange data.
struct MarketDataActivity: Codable, Equatable {
  struct Retrieval: Codable, Equatable {
    var lastChecked: Date?
    var lastSucceeded: Date?
    var lastUpdated: Date?
    var failed = false

    mutating func finish(at date: Date, succeeded: Bool, changed: Bool) {
      lastChecked = date
      failed = !succeeded
      if succeeded { lastSucceeded = date }
      if changed { lastUpdated = date }
    }
  }
  var quotes = Retrieval()
  var exchangeRates = Retrieval()

  private struct Record: Codable {
    let createdAt: Date?
    let activity: MarketDataActivity
  }

  private static func file(database: URL, directory: URL) -> URL {
    let path = database.resolvingSymlinksInPath().standardizedFileURL.path
    let key = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
    return directory.appendingPathComponent("market-data-activity").appendingPathComponent(key + ".json")
  }

  static func load(database: URL, directory: URL) -> Self {
    guard let data = try? Data(contentsOf: file(database: database, directory: directory)),
      let record = try? JSONDecoder().decode(Record.self, from: data),
      record.createdAt == (try? database.resourceValues(forKeys: [.creationDateKey]).creationDate)
    else { return Self() }
    return record.activity
  }

  func save(database: URL, directory: URL) throws {
    let destination = Self.file(database: database, directory: directory)
    try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
      withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let record = Record(
      createdAt: try database.resourceValues(forKeys: [.creationDateKey]).creationDate,
      activity: self)
    try JSONEncoder().encode(record).write(to: destination, options: .atomic)
  }
}
