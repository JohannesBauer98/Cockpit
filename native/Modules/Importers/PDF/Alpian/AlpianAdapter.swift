import ImportKit

public struct AlpianAdapter: PDFAdapter {
  public static let id = "alpian"
  public static let priority = 940
  public static func matches(_ raw: String) -> Bool { isAlpianDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseAlpianPDF(raw, context: context)
  }
}
