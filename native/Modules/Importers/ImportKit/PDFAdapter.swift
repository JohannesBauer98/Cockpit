public protocol PDFAdapter: Sendable {
  static var id: String { get }
  static var priority: Int { get }
  static func matches(_ text: String) -> Bool
  static func parse(_ text: String, context: ImportContext) -> ImportPreview
}
