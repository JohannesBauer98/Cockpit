import ImportKit

public struct DirectaSimAdapter: PDFAdapter {
  public static let id = "directasim"
  public static let priority = 840
  public static func matches(_ raw: String) -> Bool { isDirectaSimDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseDirectaSimPDF(raw, context: context)
  }
}
