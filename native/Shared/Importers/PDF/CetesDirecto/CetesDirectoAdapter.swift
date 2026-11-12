import ImportKit

public struct CetesDirectoAdapter: PDFAdapter {
  public static let id = "cetesdirecto"
  public static let priority = 790
  public static func matches(_ raw: String) -> Bool { isCetesDirectoDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseCetesDirectoPDF(raw, context: context)
  }
}
