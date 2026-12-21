import AppContracts
import CryptoKit
import Darwin
import Foundation
import PortfolioPersistence

/// A linked file is authoritative. SQLite only writes in the private working
/// directory; the file provider sees coordinated, complete snapshots.
struct LinkedPortfolioFile: Sendable {
  let source: URL
  let bookmark: Data
  let workingFile: URL
  let fingerprint: String
  private let workspaceLease: WorkspaceLease

  private var folder: URL { workingFile.deletingLastPathComponent() }
  private var recoveryMarker: URL { folder.appendingPathComponent("pending") }

  static func isCloudFile(_ url: URL) -> Bool {
    url.standardizedFileURL.path.contains("/Library/Mobile Documents/")
      || FileManager.default.isUbiquitousItem(at: url)
  }

  #if os(macOS)
  static var usesAppSandbox: Bool {
    Bundle.main.object(forInfoDictionaryKey: "CockpitAppStoreBuild") as? Bool == true
  }
  #endif

  private static func root(_ dataDirectory: URL) -> URL {
    dataDirectory.appendingPathComponent("LinkedPortfolios", isDirectory: true)
  }

  static func open(
    _ selected: URL, bookmark: Data?, dataDirectory: URL,
    checkCancellation: PortfolioFileCopy.CancellationCheck = { try Task.checkCancellation() }
  ) throws -> Self {
    let source = try bookmark.map(resolve) ?? selected
    let folder = root(dataDirectory).appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let local = folder.appendingPathComponent("Portfolio.sqlite")
    do {
      let workspaceLease = try WorkspaceLease(folder: folder, create: true)
      return try access(source) {
        let link = try source.bookmarkData(options: bookmarkOptions, includingResourceValuesForKeys: nil, relativeTo: nil)
        return try coordinate(source, writing: false) { url in
          try checkStandalone(url)
          let fingerprint = try PortfolioFileCopy.copy(from: url, to: local,
            checkCancellation: checkCancellation)
          return try Self(source: source, bookmark: link, workingFile: local, fingerprint: fingerprint,
            workspaceLease: workspaceLease)
        }
      }
    } catch {
      try? FileManager.default.removeItem(at: folder)
      throw error
    }
  }

  var hasPendingChanges: Bool { FileManager.default.fileExists(atPath: recoveryMarker.path) }

  func markPending() throws {
    if !hasPendingChanges {
      try Data(source.deletingPathExtension().lastPathComponent.utf8).write(to: recoveryMarker, options: .atomic)
    }
  }

  func clearPending() throws { try FileManager.default.removeItem(at: recoveryMarker) }

  func discardIfSynced() {
    if !hasPendingChanges {
      try? FileManager.default.removeItem(at: folder)
    }
  }

  func publish(using writer: PortfolioWriter, location: PortfolioStoreLocation) async throws -> Self {
    let snapshot = folder.appendingPathComponent("publish-\(UUID()).sqlite")
    defer { try? FileManager.default.removeItem(at: snapshot) }
    // Only the SQLite snapshot shares the local save queue. A slow file
    // provider must not hold that queue while it coordinates the replacement.
    try await writer.write(to: location) { store in
      try store.backup(to: snapshot, compact: false)
    }
    let candidate = try Self.hash(snapshot, byteLimit: PortfolioFileCopy.maximumBytes)
    let resolved = try Self.resolve(bookmark)
    guard resolved.resolvingSymlinksInPath() == source.resolvingSymlinksInPath() else { throw LinkedError.conflict }
    let source = resolved
    return try Self.access(source) {
      try Self.coordinate(source, writing: true) { url in
        try Self.checkStandalone(url)
        guard try Self.hash(url, byteLimit: PortfolioFileCopy.maximumBytes) == fingerprint
        else { throw LinkedError.conflict }
        try Data(contentsOf: snapshot, options: .mappedIfSafe).write(to: url, options: .atomic)
        let updatedBookmark = (try? source.bookmarkData(options: Self.bookmarkOptions,
          includingResourceValuesForKeys: nil, relativeTo: nil)) ?? bookmark
        return Self(source: source, bookmark: updatedBookmark, workingFile: workingFile, fingerprint: candidate,
          workspaceLease: workspaceLease)
      }
    }
  }

  private static func workspaces(in directory: URL) -> [URL] {
    let root = root(directory)
    let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
    return names.filter { UUID(uuidString: $0) != nil }
      .map { root.appendingPathComponent($0, isDirectory: true) }
  }

  static func removeAbandonedWorkspaces(in directory: URL) {
    for folder in workspaces(in: directory) {
      guard let lease = try? WorkspaceLease(folder: folder, create: false) else { continue }
      withExtendedLifetime(lease) {
        if !FileManager.default.fileExists(atPath: folder.appendingPathComponent("pending").path) {
          try? FileManager.default.removeItem(at: folder)
        }
      }
    }
  }

  var recovery: RecentPortfolio? {
    hasPendingChanges ? Self.recovery(in: folder, name: source.deletingPathExtension().lastPathComponent) : nil
  }

  static func recoveries(in dataDirectory: URL) -> [RecentPortfolio] {
    workspaces(in: dataDirectory).compactMap { folder in
      let marker = folder.appendingPathComponent("pending")
      guard let bytes = FileManager.default.contents(atPath: marker.path),
        let name = String(data: bytes, encoding: .utf8),
        let lease = try? WorkspaceLease(folder: folder, create: false)
      else { return nil }
      return withExtendedLifetime(lease) { recovery(in: folder, name: name) }
    }
  }

  private static func recovery(in folder: URL, name: String) -> RecentPortfolio? {
    let url = folder.appendingPathComponent("Portfolio.sqlite")
    guard let id = UUID(uuidString: folder.lastPathComponent),
      FileManager.default.fileExists(atPath: url.path)
    else { return nil }
    var recovery = RecentPortfolio(url: url, name: L10n.text("Recovered changes: %@", name))
    recovery.id = id
    return recovery
  }

  private static var bookmarkOptions: URL.BookmarkCreationOptions {
    #if os(macOS)
    usesAppSandbox ? .withSecurityScope : []
    #else
    .minimalBookmark
    #endif
  }

  private static func resolve(_ bookmark: Data) throws -> URL {
    var stale = false
    #if os(macOS)
    let options: URL.BookmarkResolutionOptions = usesAppSandbox ? [.withSecurityScope, .withoutUI] : []
    #else
    let options: URL.BookmarkResolutionOptions = []
    #endif
    return try URL(resolvingBookmarkData: bookmark, options: options, relativeTo: nil, bookmarkDataIsStale: &stale)
  }

  private static func access<T>(_ url: URL, _ work: () throws -> T) throws -> T {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    return try work()
  }

  private static func coordinate<T>(_ url: URL, writing: Bool, _ work: (URL) throws -> T) throws -> T {
    let coordinator = NSFileCoordinator(filePresenter: nil)
    var coordinationError: NSError?
    var result: Result<T, Error>?
    let access: (URL) -> Void = { item in result = Result { try work(item) } }
    if writing {
      coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError, byAccessor: access)
    } else {
      coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError, byAccessor: access)
    }
    if let result { return try result.get() }
    if let coordinationError { throw coordinationError }
    throw LinkedError.unavailable
  }

  private static func checkStandalone(_ url: URL) throws {
    if NSFileVersion.unresolvedConflictVersionsOfItem(at: url)?.isEmpty == false { throw LinkedError.conflict }
    for suffix in ["-journal", "-wal", "-shm"] {
      if FileManager.default.fileExists(atPath: url.path + suffix) { throw LinkedError.notStandalone }
    }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    let header = try file.read(upToCount: 20) ?? Data()
    guard header.count == 20, header.starts(with: "SQLite format 3\0".utf8),
      header[18] == 1, header[19] == 1 else { throw LinkedError.notStandalone }
  }

  private static func hash(_ url: URL, byteLimit: Int64? = nil) throws -> String {
    if let byteLimit,
      let sourceSize = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
      Int64(sourceSize) > byteLimit
    {
      throw PortfolioFileCopyError.tooLarge
    }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    var digest = SHA256()
    var hashedBytes: Int64 = 0
    while true {
      try Task.checkCancellation()
      let readCount: Int
      if let byteLimit {
        let remaining = byteLimit - hashedBytes
        guard remaining >= 0 else { throw PortfolioFileCopyError.tooLarge }
        readCount = Int(min(Int64(1_024 * 1_024), remaining + 1))
      } else {
        readCount = 1_024 * 1_024
      }
      guard let chunk = try file.read(upToCount: readCount), !chunk.isEmpty else { break }
      if let byteLimit, Int64(chunk.count) > byteLimit - hashedBytes {
        throw PortfolioFileCopyError.tooLarge
      }
      digest.update(data: chunk)
      hashedBytes += Int64(chunk.count)
    }
    return digest.finalize().map { String(format: "%02x", $0) }.joined()
  }

  // The lock belongs to this process, so it releases even if iOS terminates
  // the app without closing the portfolio. Another window cannot prune it.
  private final class WorkspaceLease: Sendable {
    let descriptor: Int32

    init(folder: URL, create: Bool) throws {
      let path = folder.appendingPathComponent("lease").path
      let fd = Darwin.open(path, create ? O_WRONLY | O_CREAT | O_EXCL : O_RDONLY, 0o600)
      guard fd >= 0 else { throw LinkedError.unavailable }
      guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
        Darwin.close(fd)
        throw LinkedError.unavailable
      }
      descriptor = fd
    }

    deinit { Darwin.close(descriptor) }
  }

  enum LinkedError: LocalizedError {
    case conflict, notStandalone, unavailable

    var errorDescription: String? {
      switch self {
      case .conflict: L10n.text("The linked file has a newer or conflicting version.")
      case .notStandalone: L10n.text("Choose a standalone Cockpit file. Close it in other apps before linking it.")
      case .unavailable: L10n.text("The linked file is unavailable.")
      }
    }
  }
}
