import ImportKit

public struct FILFondbankAdapter: PDFAdapter {
  public static let id = "filfondbank"
  public static let priority = 480
  public static func matches(_ raw: String) -> Bool { isFILFondbankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseFILFondbankPDF(raw, context: context)
  }
}
