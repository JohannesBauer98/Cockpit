import ImportKit

public struct WealthsimpleAdapter: PDFAdapter {
  public static let id = "wealthsimple"
  public static let priority = 200
  public static func matches(_ raw: String) -> Bool { isWealthsimpleDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseWealthsimplePDF(raw, context: context)
  }
}
