import ImportKit

public struct ContractNotesAdapter: PDFAdapter {
  public static let id = "contractnotes"
  public static let priority = 950
  public static func matches(_ raw: String) -> Bool { ContractNoteBank.identify(raw) != nil }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    guard let bank = ContractNoteBank.identify(raw) else {
      var preview = ImportPreview(source: id)
      preview.errors = ["The document does not match this PDF adapter."]
      return preview
    }
    return parseContractNotePDF(raw, bank: bank, context: context)
  }
}
