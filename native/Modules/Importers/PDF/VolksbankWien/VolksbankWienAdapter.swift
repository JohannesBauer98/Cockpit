import ImportKit

public struct VolksbankWienAdapter: PDFAdapter {
  public static let id = "volksbankwien"
  public static let priority = 170
  public static func matches(_ raw: String) -> Bool { isVolksbankWienDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseVolksbankWienPDF(raw, context: context)
  }
}
