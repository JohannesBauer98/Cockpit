import Foundation

/// A logical reference case. Physical filenames and historical aliases belong to its manifest.
public struct ReferenceCase: Sendable {
  private struct Specification: Decodable, Sendable {
    let id: String
    let files: [String: String]
  }
  private struct Catalog: Decodable, Sendable {
    struct Asset: Decodable, Sendable { let `case`: String; let key: String }
    let legacy: [String: Asset]
  }
  private static let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  private static let cases = repository.appendingPathComponent("src/reference/cases")
  private static let catalog: Catalog = decode(cases.appendingPathComponent("catalog.json"))
  private let specification: Specification
  public let directory: URL

  public init(id: String) {
    let candidate = Self.cases.appendingPathComponent(id).standardizedFileURL
    precondition(id.split(separator: "/").count == 2 && !id.contains(".."), "Invalid reference case ID")
    directory = candidate
    specification = Self.decode(candidate.appendingPathComponent("case.json"))
    precondition(specification.id == id, "Reference case identity differs from its manifest")
  }

  public func file(_ key: String) -> URL {
    guard let file = specification.files[key] else {
      preconditionFailure("Unknown reference artifact: \(specification.id)/\(key)")
    }
    let url = directory.appendingPathComponent(file).standardizedFileURL
    precondition(url.path.hasPrefix(directory.path + "/"), "Reference artifact escapes its case")
    return url
  }

  /// Resolves upstream fixture labels and historical evidence paths through case manifests.
  /// New checks should use init(id:) and logical artifact keys directly.
  public static func resolve(_ logicalPath: String) -> URL {
    if logicalPath.hasPrefix("/") { return URL(fileURLWithPath: logicalPath) }
    let label = logicalPath.hasPrefix("src/reference/") ? String(logicalPath.dropFirst(4)) : logicalPath
    let path = label.hasPrefix("reference/") ? String(label.dropFirst(10)) : label
    if path == "synthetic.xml" || path == "fixtures/synthetic.xml" { return repository.appendingPathComponent("src/reference/fixtures/synthetic.xml") }
    if !FileManager.default.fileExists(atPath: cases.path) { return repository.appendingPathComponent("src/reference/" + path) }
    if let asset = catalog.legacy[path] {
      return ReferenceCase(id: asset.case).file(asset.key)
    }
    // A corpus directory can be resolved only when every child retains one shared location.
    let prefix = path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/"
    let folders = Set(catalog.legacy.compactMap { label, asset -> URL? in
      guard label.hasPrefix(prefix) else { return nil }
      var url = ReferenceCase(id: asset.case).file(asset.key)
      for _ in label.dropFirst(prefix.count).split(separator: "/") { url.deleteLastPathComponent() }
      return url
    })
    guard folders.count == 1, let folder = folders.first else {
      preconditionFailure("Unknown or dispersed reference directory: \(path)")
    }
    return folder
  }

  private static func decode<T: Decodable>(_ url: URL) -> T {
    do { return try JSONDecoder().decode(T.self, from: Data(contentsOf: url)) }
    catch { preconditionFailure("Invalid reference manifest at \(url.path): \(error)") }
  }
}
