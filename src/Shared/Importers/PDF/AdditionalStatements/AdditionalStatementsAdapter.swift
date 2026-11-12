import ImportKit

public struct AdditionalStatementsAdapter: PDFAdapter {
  public static let id = "additionalstatements"
  public static let priority = 970
  public static func matches(_ raw: String) -> Bool { AdditionalStatementBank.identify(raw) != nil }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    guard let bank = AdditionalStatementBank.identify(raw) else {
      var preview = ImportPreview(source: id)
      preview.errors = ["The document does not match this PDF adapter."]
      return preview
    }
    return parseAdditionalStatementPDF(raw, bank: bank, context: context)
  }
}
