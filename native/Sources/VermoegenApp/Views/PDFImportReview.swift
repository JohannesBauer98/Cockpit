import PortfolioIO

struct PDFImportReview {
  let selection: ImportBatchSelection
  let duplicates: Set<String>
  private(set) var includedDuplicates: Set<String> = []

  init(
    _ batch: ImportBatchPreview, including fileIds: Set<String>,
    findDuplicates: (ImportPreview) -> Set<String>
  ) {
    selection = assembleImportBatch(batch, including: fileIds)
    duplicates = findDuplicates(selection.preview)
  }

  var count: Int {
    selection.preview.transactions.count - duplicates.subtracting(includedDuplicates).count
  }

  var canImport: Bool { count > 0 && selection.preview.errors.isEmpty }

  func sourceFilenames(for transactionId: String, files: [ImportBatchFile]) -> [String] {
    let fileIds =
      selection.transactionSourceFileIds[transactionId]
      ?? Set([selection.transactionFileIds[transactionId]].compactMap { $0 })
    return files.filter { fileIds.contains($0.id) }.map(\.filename)
  }

  mutating func setDuplicate(_ id: String, included: Bool) {
    guard duplicates.contains(id),
      let row = selection.preview.transactions.first(where: { $0.id == id })
    else { return }
    let ids: Set<String>
    if let cross = row.crossEntryId {
      ids = Set(selection.preview.transactions.filter { $0.crossEntryId == cross }.map(\.id))
        .intersection(duplicates)
    } else {
      ids = [id]
    }
    if included { includedDuplicates.formUnion(ids) } else { includedDuplicates.subtract(ids) }
  }
}
