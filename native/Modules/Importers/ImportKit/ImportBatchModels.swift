// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

/// A PDF's extracted text, or a per-file reading failure. File IDs remain stable while the
/// user changes the selection; filenames are display labels and need not be unique.
public struct PDFImportInput: Identifiable, Sendable {
  public var id: String
  public var filename: String
  public var text: String?
  public var error: String?

  public init(
    id: String = UUID().uuidString, filename: String, text: String? = nil, error: String? = nil
  ) {
    self.id = id
    self.filename = filename
    self.text = text
    self.error = error
  }
}

public struct ImportBatchFile: Identifiable, Codable, Sendable {
  public var id: String
  public var filename: String
  public var preview: ImportPreview

  public init(id: String, filename: String, preview: ImportPreview) {
    self.id = id
    self.filename = filename
    self.preview = preview
  }
}

public struct ImportBatchPreview: Codable, Sendable {
  public var files: [ImportBatchFile]
  /// Includes new securities from every successful file. A selected file may reference a
  /// security first introduced by another, subsequently excluded file.
  public var securities: [Security]
  public var existingSecurityIds: Set<String>

  public init(files: [ImportBatchFile], securities: [Security], existingSecurityIds: Set<String>) {
    self.files = files
    self.securities = securities
    self.existingSecurityIds = existingSecurityIds
  }
}

public struct ImportBatchSelection: Sendable {
  public var preview: ImportPreview
  public var transactionFileIds: [String: String]
  public var transactionSourceFileIds: [String: Set<String>]
  public var selectedFileIds: Set<String>
  public init(preview: ImportPreview, transactionFileIds: [String: String],
              transactionSourceFileIds: [String: Set<String>], selectedFileIds: Set<String>) {
    self.preview = preview
    self.transactionFileIds = transactionFileIds
    self.transactionSourceFileIds = transactionSourceFileIds
    self.selectedFileIds = selectedFileIds
  }

}

