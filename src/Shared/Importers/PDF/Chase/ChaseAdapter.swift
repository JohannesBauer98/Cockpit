import ImportKit

public struct ChaseAdapter: PDFAdapter {
  public static let id = "chase"
  public static let priority = 120
  public static func matches(_ raw: String) -> Bool { isChaseDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseChasePDF(raw, context: context)
  }
}
