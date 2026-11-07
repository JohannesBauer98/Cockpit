import ImportKit

public struct PictetAdapter: PDFAdapter {
  public static let id = "pictet"
  public static let priority = 680
  public static func matches(_ raw: String) -> Bool { isPictetDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parsePictetPDF(raw, context: context)
  }
}
