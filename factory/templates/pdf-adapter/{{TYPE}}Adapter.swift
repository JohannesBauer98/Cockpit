import ImportKit

public struct {{TYPE}}Adapter: PDFAdapter {
  public static let id = "{{NAME}}"
  public static let priority = 5
  public static func matches(_ text: String) -> Bool { false }
  public static func parse(_ text: String, context: ImportContext) -> ImportPreview {
    var result = ImportPreview(source: "{{NAME}}")
    result.errors = ["This statement layout is not supported yet."]
    return result
  }
}
