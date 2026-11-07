import ImportKit

public struct SantanderConsumerBankAdapter: PDFAdapter {
  public static let id = "santanderconsumerbank"
  public static let priority = 600
  public static func matches(_ raw: String) -> Bool { isSantanderConsumerBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseSantanderConsumerBankPDF(raw, context: context)
  }
}
