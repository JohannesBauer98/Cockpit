import Foundation
import PortfolioPersistence

struct RecentPortfolio: Codable, Identifiable {
  var id = UUID()
  let url: URL
  var name: String
  var lastOpenedAt: Date?

  var isAvailable: Bool {
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
      && !isDirectory.boolValue
  }

  init(url: URL, name: String? = nil, lastOpenedAt: Date? = nil) {
    self.url = url.standardizedFileURL
    self.name = name ?? url.deletingPathExtension().lastPathComponent
    self.lastOpenedAt = lastOpenedAt
  }
}

struct PortfolioCatalog {
  private static let key = "recentPortfolios"
  private let defaults: UserDefaults?
  private let file: URL
  private let standardFile: URL

  init(directory: URL, defaults: UserDefaults?) {
    self.defaults = defaults
    file = directory.appendingPathComponent("recent-portfolios.json")
    standardFile = directory.appendingPathComponent("portfolio.sqlite")
  }

  func load() -> [RecentPortfolio] {
    let stored = defaults?.data(forKey: Self.key) ?? (defaults == nil ? try? Data(contentsOf: file) : nil)
    if let stored { return (try? JSONDecoder().decode([RecentPortfolio].self, from: stored)) ?? [] }

    var entries: [RecentPortfolio] = []
    if let path = defaults?.string(forKey: "lastDatabasePath"), !path.isEmpty {
      entries.append(RecentPortfolio(url: URL(fileURLWithPath: path)))
    }
    let standard = RecentPortfolio(url: standardFile)
    if standard.isAvailable && !entries.contains(where: {
      PortfolioStore.refersToSameFile($0.url, standard.url)
    }) {
      entries.append(standard)
    }
    if defaults != nil { try? save(entries) }
    return entries
  }

  func save(_ entries: [RecentPortfolio]) throws {
    let data = try JSONEncoder().encode(entries)
    if let defaults {
      defaults.set(data, forKey: Self.key)
    } else {
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
      try data.write(to: file, options: .atomic)
    }
  }
}
