import AppContracts
import CryptoKit
import Darwin
import Foundation

package enum PortfolioFileCopy {
  package typealias CancellationCheck = @Sendable () throws -> Void

  /// Physical portfolio copies must stay bounded independently of provider metadata.
  package static let maximumBytes: Int64 = 512 * 1_024 * 1_024
  private static let chunkBytes = 1_024 * 1_024

  @discardableResult package static func copy(
    from source: URL, to destination: URL,
    checkCancellation: CancellationCheck = { try Task.checkCancellation() }
  ) throws -> String {
    try copy(from: source, to: destination, byteLimit: maximumBytes,
      checkCancellation: checkCancellation)
  }

  #if DEBUG
  @discardableResult static func copyForTesting(
    from source: URL, to destination: URL, byteLimit: Int64,
    checkCancellation: CancellationCheck = { try Task.checkCancellation() }
  ) throws -> String {
    try copy(from: source, to: destination, byteLimit: byteLimit,
      checkCancellation: checkCancellation)
  }
  #endif

  private static func copy(
    from source: URL, to destination: URL, byteLimit: Int64,
    checkCancellation: CancellationCheck
  ) throws -> String {
    try checkCancellation()
    if let sourceSize = try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize,
      Int64(sourceSize) > byteLimit
    {
      throw PortfolioFileCopyError.tooLarge
    }

    let files = FileManager.default
    try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let input = try FileHandle(forReadingFrom: source)
    defer { try? input.close() }

    let descriptor = Darwin.open(destination.path, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
    guard descriptor >= 0 else {
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
    let output = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    var keepsDestination = false
    defer {
      try? output.close()
      if !keepsDestination { try? files.removeItem(at: destination) }
    }

    var copiedBytes: Int64 = 0
    var digest = SHA256()
    while true {
      try checkCancellation()
      let remaining = byteLimit - copiedBytes
      guard remaining >= 0 else { throw PortfolioFileCopyError.tooLarge }
      let readCount = Int(min(Int64(chunkBytes), remaining + 1))
      guard let chunk = try input.read(upToCount: readCount), !chunk.isEmpty else { break }
      guard Int64(chunk.count) <= remaining else { throw PortfolioFileCopyError.tooLarge }
      try output.write(contentsOf: chunk)
      digest.update(data: chunk)
      copiedBytes += Int64(chunk.count)
    }
    try checkCancellation()
    try output.synchronize()

    let attributes = try files.attributesOfItem(atPath: destination.path)
    guard let destinationSize = attributes[.size] as? NSNumber,
      destinationSize.int64Value == copiedBytes, destinationSize.int64Value <= byteLimit
    else { throw PortfolioFileCopyError.invalidCopy }
    try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
    keepsDestination = true
    return digest.finalize().map { String(format: "%02x", $0) }.joined()
  }
}

enum PortfolioFileCopyError: LocalizedError {
  case tooLarge, invalidCopy

  var errorDescription: String? {
    switch self {
    case .tooLarge: L10n.text("The file is too large.")
    case .invalidCopy: L10n.text("The database is unavailable.")
    }
  }
}

final class PortfolioFileCopyCancellation: @unchecked Sendable {
  private let lock = NSLock()
  private var cancelled = false

  func cancel() {
    lock.lock()
    cancelled = true
    lock.unlock()
  }

  func check() throws {
    lock.lock()
    let isCancelled = cancelled
    lock.unlock()
    if isCancelled { throw CancellationError() }
  }
}
