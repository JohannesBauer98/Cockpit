import ImportKit

public struct SuresseDirektBankAdapter: PDFAdapter {
  public static let id = "suressedirektbank"
  public static let priority = 70
  public static func matches(_ raw: String) -> Bool { isSuresseDirektBankDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseSuresseDirektBankPDF(raw, context: context)
  }
}
