import ImportKit

public struct EbaseAdapter: PDFAdapter {
  public static let id = "ebase"
  public static let priority = 400
  public static func matches(_ raw: String) -> Bool { isEbaseDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseEbasePDF(raw, context: context)
  }
}
