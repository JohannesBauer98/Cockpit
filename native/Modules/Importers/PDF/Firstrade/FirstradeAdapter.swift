import ImportKit

public struct FirstradeAdapter: PDFAdapter {
  public static let id = "firstrade"
  public static let priority = 260
  public static func matches(_ raw: String) -> Bool { isFirstradeDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseFirstradePDF(raw, context: context)
  }
}
