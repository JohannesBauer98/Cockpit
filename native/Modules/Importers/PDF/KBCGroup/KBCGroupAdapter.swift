import ImportKit

public struct KBCGroupAdapter: PDFAdapter {
  public static let id = "kbcgroup"
  public static let priority = 510
  public static func matches(_ raw: String) -> Bool { isKBCGroupDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseKBCGroupPDF(raw, context: context)
  }
}
