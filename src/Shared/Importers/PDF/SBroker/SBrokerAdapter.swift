import ImportKit

public struct SBrokerAdapter: PDFAdapter {
  public static let id = "sbroker"
  public static let priority = 1140
  public static func matches(_ raw: String) -> Bool { isSBrokerDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseSBrokerPDF(raw, context: context)
  }
}
