import ImportKit

public struct MLPBankingAdapter: PDFAdapter {
  public static let id = "mlpbanking"
  public static let priority = 610
  public static func matches(_ raw: String) -> Bool { isMLPBankingDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseMLPBankingPDF(raw, context: context)
  }
}
