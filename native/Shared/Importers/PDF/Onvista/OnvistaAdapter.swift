import ImportKit

public struct OnvistaAdapter: PDFAdapter {
  public static let id = "onvista"
  public static let priority = 980
  public static func matches(_ raw: String) -> Bool { isOnvistaDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseOnvistaPDF(raw, context: context)
  }
}
