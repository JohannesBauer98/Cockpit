import ImportKit

public struct RenaultBankDirektAdapter: PDFAdapter {
  public static let id = "renaultbankdirekt"
  public static let priority = 860
  public static func matches(_ raw: String) -> Bool { isRenaultBankDirektDocument(raw) }
  public static func parse(_ raw: String, context: ImportContext) -> ImportPreview {
    parseRenaultBankDirektPDF(raw, context: context)
  }
}
