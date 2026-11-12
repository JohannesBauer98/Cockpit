import ImportKit

public struct GenoBrokerAdapter: PDFAdapter {
  public static let id = "genobroker"
  public static let priority = 360
  public static func matches(_ raw: String) -> Bool { isGenoBrokerDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseGenoBrokerPDF(raw, context: context)
  }
}
