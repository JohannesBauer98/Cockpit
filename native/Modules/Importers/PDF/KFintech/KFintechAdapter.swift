import ImportKit

public struct KFintechAdapter: PDFAdapter {
  public static let id = "kfintech"
  public static let priority = 270
  public static func matches(_ raw: String) -> Bool { isKFintechDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseKFintechPDF(raw, context: context)
  }
}
