import ImportKit

public struct FindependentAdapter: PDFAdapter {
  public static let id = "findependent"
  public static let priority = 660
  public static func matches(_ raw: String) -> Bool { isFindependentDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseFindependentPDF(raw, context: context)
  }
}
