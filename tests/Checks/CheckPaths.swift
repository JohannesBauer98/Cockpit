import Foundation

enum CheckPaths {
  // This file lives at the check target root and anchors all fixture paths.
  static let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
}
