import ImportKit

public struct LiechtensteinischeLBAdapter: PDFAdapter {
  public static let id = "liechtensteinischelb"
  public static let priority = 530
  public static func matches(_ raw: String) -> Bool { isLiechtensteinischeLBDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseLiechtensteinischeLBPDF(raw, context: context)
  }
}
