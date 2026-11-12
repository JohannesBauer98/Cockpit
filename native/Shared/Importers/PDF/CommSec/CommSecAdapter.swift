import ImportKit

public struct CommSecAdapter: PDFAdapter {
  public static let id = "commsec"
  public static let priority = 310
  public static func matches(_ raw: String) -> Bool { isCommSecDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseCommSecPDF(raw, context: context)
  }
}
