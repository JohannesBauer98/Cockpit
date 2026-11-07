import ImportKit

public struct DreiBankenEDVAdapter: PDFAdapter {
  public static let id = "dreibankenedv"
  public static let priority = 770
  public static func matches(_ raw: String) -> Bool { isDreiBankenEDVDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseDreiBankenEDVPDF(raw, context: context)
  }
}
