import ImportKit

public struct GermanBanksAdapter: PDFAdapter {
  public static let id = "germanbanks"
  public static let priority = 1150
  public static func matches(_ raw: String) -> Bool { additionalPDFBank(raw) != nil }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    guard let bank = additionalPDFBank(raw) else {
      var preview = ImportPreview(source: id)
      preview.errors = ["The document does not match this PDF adapter."]
      return preview
    }
    return parseAdditionalBankPDF(raw, bank: bank, context: context)
  }
}
