import ImportKit

public struct RaiffeisenAdapter: PDFAdapter {
  public static let id = "raiffeisen"
  public static let priority = 340
  public static func matches(_ raw: String) -> Bool { isRaiffeisenDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseRaiffeisenPDF(raw, context: context)
  }
}
