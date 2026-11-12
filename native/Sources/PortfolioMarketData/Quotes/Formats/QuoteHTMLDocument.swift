import Foundation

#if os(macOS)
typealias QuoteHTMLDocument = XMLDocument
typealias QuoteHTMLNode = XMLNode

func quoteHTMLDocument(_ text: String) throws -> QuoteHTMLDocument {
  try XMLDocument(xmlString: text, options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever])
}

func quoteHTMLAttribute(_ node: QuoteHTMLNode, _ name: String) -> String? {
  (node as? XMLElement)?.attribute(forName: name)?.stringValue
}
#elseif os(iOS)
@preconcurrency import libxml2

/// Foundation's DOM and XPath are macOS-only. The iOS adapter exposes the
/// same handful of read operations using the SDK's libxml2 HTML parser.
final class QuoteHTMLDocument {
  private let pointer: xmlDocPtr

  init(_ text: String) throws {
    let bytes = text.utf8CString
    let options = Int32(HTML_PARSE_NONET.rawValue | HTML_PARSE_NOERROR.rawValue | HTML_PARSE_NOWARNING.rawValue)
    guard let doc = bytes.withUnsafeBufferPointer({
      htmlReadMemory($0.baseAddress, Int32($0.count - 1), nil, "UTF-8", options)
    }) else { throw MarketDataError.invalid("Die HTML-Kursdatei ist ungültig.") }
    pointer = doc
  }

  deinit { xmlFreeDoc(pointer) }

  func nodes(forXPath path: String, from node: xmlNodePtr? = nil) throws -> [QuoteHTMLNode] {
    guard let context = xmlXPathNewContext(pointer) else { throw invalidXPath }
    defer { xmlXPathFreeContext(context) }
    if let node, xmlXPathSetContextNode(node, context) != 0 { throw invalidXPath }
    let bytes = path.utf8CString.map { UInt8(bitPattern: $0) }
    guard let result = bytes.withUnsafeBufferPointer({ xmlXPathEvalExpression($0.baseAddress, context) })
    else { throw invalidXPath }
    defer { xmlXPathFreeObject(result) }
    guard let set = result.pointee.nodesetval, let nodes = set.pointee.nodeTab else { return [] }
    guard set.pointee.nodeNr <= 200_000 else {
      throw MarketDataError.invalid("Die HTML-Kursdatei enthält zu viele Tabellen oder Zeilen.")
    }
    return (0..<Int(set.pointee.nodeNr)).compactMap { index in
      nodes[index].map { QuoteHTMLNode(document: self, pointer: $0) }
    }
  }

  private var invalidXPath: MarketDataError {
    .invalid("Die HTML-Kursdatei konnte nicht gelesen werden.")
  }
}

struct QuoteHTMLNode {
  let document: QuoteHTMLDocument
  let pointer: xmlNodePtr

  var stringValue: String? { copyString(xmlNodeGetContent(pointer)) }

  func nodes(forXPath path: String) throws -> [QuoteHTMLNode] {
    try document.nodes(forXPath: path, from: pointer)
  }

  func attribute(_ name: String) -> String? {
    let bytes = name.utf8CString.map { UInt8(bitPattern: $0) }
    return copyString(bytes.withUnsafeBufferPointer { xmlGetProp(pointer, $0.baseAddress) })
  }

  private func copyString(_ value: UnsafeMutablePointer<xmlChar>?) -> String? {
    guard let value else { return nil }
    defer { xmlFree(value) }
    return String(validatingCString: UnsafeRawPointer(value).assumingMemoryBound(to: CChar.self))
  }
}

func quoteHTMLDocument(_ text: String) throws -> QuoteHTMLDocument { try QuoteHTMLDocument(text) }

func quoteHTMLAttribute(_ node: QuoteHTMLNode, _ name: String) -> String? { node.attribute(name) }
#endif
