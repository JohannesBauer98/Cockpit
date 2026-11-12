import ImportKit

public struct BundesschatzAdapter: PDFAdapter {
  public static let id = "bundesschatz"
  public static let priority = 1040
  public static func matches(_ raw: String) -> Bool { isBundesschatzDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseBundesschatzPDF(raw, context: context)
  }
}
