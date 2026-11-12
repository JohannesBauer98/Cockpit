import Foundation

package struct RecentPortfolio: Codable, Identifiable {
  package var id = UUID()
  package let url: URL
  package var name: String
  package var lastOpenedAt: Date?
  package var linkedBookmark: Data?

  package var isAvailable: Bool {
    if linkedBookmark != nil { return true }
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
      && !isDirectory.boolValue
  }

  package init(url: URL, name: String? = nil, lastOpenedAt: Date? = nil) {
    self.url = url.standardizedFileURL
    self.name = name ?? url.deletingPathExtension().lastPathComponent
    self.lastOpenedAt = lastOpenedAt
  }
}
