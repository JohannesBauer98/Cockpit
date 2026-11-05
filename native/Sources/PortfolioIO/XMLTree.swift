import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public enum PortfolioIOError: Error, LocalizedError {
    case invalid(String)
    public var errorDescription: String? { switch self { case .invalid(let message): return message } }
}

final class XMLNodeModel {
    var name: String
    var attributes: [String: String]
    var text = ""
    var children: [XMLNodeModel] = []
    // Comments and processing instructions keep their position relative to elements.
    var leadingTrivia: [String] = []
    var trailingTrivia: [String] = []
    var documentSuffix: [String] = []
    var parsedText: String?
    var parsedTextContent = ""
    weak var parent: XMLNodeModel?
    var path = ""
    init(_ name: String, attributes: [String: String] = [:]) { self.name = name; self.attributes = attributes }
    func child(_ name: String) -> XMLNodeModel? { children.first { $0.name == name } }
    func all(_ name: String) -> [XMLNodeModel] { children.filter { $0.name == name } }
    func value(_ name: String) -> String? { guard let value = child(name)?.text.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }; return value }
    var identifier: String? { value("uuid") ?? value("id") }
    @discardableResult func append(_ node: XMLNodeModel) -> XMLNodeModel { node.parent = self; children.append(node); return node }
    @discardableResult func add(_ name: String, attributes: [String: String] = [:]) -> XMLNodeModel { append(XMLNodeModel(name, attributes: attributes)) }
    func container(_ name: String) -> XMLNodeModel { child(name) ?? add(name) }
    func set(_ name: String, _ value: String?) {
        guard let value, !value.isEmpty else { children.removeAll { $0.name == name }; return }
        let node = container(name); node.text = value
    }
    func walk(_ body: (XMLNodeModel) throws -> Void) rethrows { try body(self); for child in children { try child.walk(body) } }
    func index(_ prefix: String = "") {
        path = prefix.isEmpty ? "/\(name)[1]" : prefix
        var counts: [String: Int] = [:]
        for child in children { counts[child.name, default: 0] += 1; child.index(path + "/\(child.name)[\(counts[child.name]!)]") }
    }
}

private final class TreeParser: NSObject, XMLParserDelegate {
    var root: XMLNodeModel?
    var current: XMLNodeModel?
    var failure: Error?
    var prologue: [String] = []
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String]) {
        let node = XMLNodeModel(qName ?? name, attributes: attributes)
        if let current { node.leadingTrivia = current.trailingTrivia; current.trailingTrivia = []; current.append(node) } else if root == nil { node.leadingTrivia = prologue; root = node } else { failure = PortfolioIOError.invalid("XML enthält mehrere Wurzeln"); parser.abortParsing() }
        current = node
    }
    func appendTrivia(_ value: String) {
        if let current { current.trailingTrivia.append(value); current.parsedTextContent += value }
        else if let root { root.documentSuffix.append(value) }
        else { prologue.append(value) }
    }
    func parser(_ parser: XMLParser, foundComment comment: String) { appendTrivia("<!--" + comment + "-->") }
    func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) {
        appendTrivia("<?" + target + (data.map { " " + $0 } ?? "") + "?>")
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { current?.text += string; current?.parsedTextContent += xmlEscape(string) }
    func parser(_ parser: XMLParser, foundCDATA block: Data) { let value = String(decoding: block, as: UTF8.self); current?.text += value; current?.parsedTextContent += xmlEscape(value) }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) { current?.parsedText = current?.text; current = current?.parent }
    func parser(_ parser: XMLParser, parseErrorOccurred error: Error) { failure = error }
}

func parseTree(_ xml: String, expectedRoot: String? = "client") throws -> XMLNodeModel {
    guard xml.range(of: "<!DOCTYPE|<!ENTITY", options: .regularExpression) == nil else { throw PortfolioIOError.invalid("DTD und Entitäten sind im Portfolio-XML nicht erlaubt") }
    let delegate = TreeParser(), parser = XMLParser(data: Data(xml.utf8))
    parser.delegate = delegate; parser.shouldResolveExternalEntities = false
    guard parser.parse(), let root = delegate.root, expectedRoot == nil || root.name == expectedRoot else { throw PortfolioIOError.invalid("Ungültiges XML: \(delegate.failure?.localizedDescription ?? "Wurzelelement fehlt")") }
    root.index(); return root
}

final class XMLGraph {
    let root: XMLNodeModel
    var paths: [String: XMLNodeModel] = [:]
    var ids: [String: XMLNodeModel] = [:]
    init(_ root: XMLNodeModel) { self.root = root; root.walk { node in paths[node.path] = node; if let id = node.attributes["id"] { ids[id] = node } } }
    func resolve(_ node: XMLNodeModel?) throws -> XMLNodeModel? {
        guard var target = node else { return nil }; var seen = Set<ObjectIdentifier>()
        while let reference = target.attributes["reference"] {
            guard seen.insert(ObjectIdentifier(target)).inserted else { throw PortfolioIOError.invalid("Zyklische XML-Referenz") }
            if let byID = ids[reference] { target = byID; continue }
            var cursor: XMLNodeModel? = reference.hasPrefix("/") ? root : target
            for segment in reference.split(separator: "/").map(String.init) {
                if segment == "." { continue }
                if segment == ".." { cursor = cursor?.parent; continue }
                let parts = segment.split(separator: "[", maxSplits: 1).map(String.init), tag = parts[0]
                let index = parts.count == 2 ? Int(parts[1].replacingOccurrences(of: "]", with: "")) : 1
                guard let index, index > 0 else { throw PortfolioIOError.invalid("Ungültige XML-Referenz: \(reference)") }
                if reference.hasPrefix("/"), cursor === root, tag == root.name { continue }
                let matches = cursor?.all(tag) ?? []; cursor = matches.indices.contains(index - 1) ? matches[index - 1] : nil
            }
            guard let cursor else { throw PortfolioIOError.invalid("Unaufgelöste XML-Referenz: \(reference)") }; target = cursor
        }
        return target
    }
    func referencedID(_ node: XMLNodeModel?) throws -> String? { try resolve(node)?.identifier }
}

func required(_ value: String?, _ label: String) throws -> String {
    guard let value, !value.isEmpty else { throw PortfolioIOError.invalid("\(label) fehlt") }; return value
}
func scaled(_ text: String?, exponent: Int16) throws -> String {
    let input = text ?? "0"
    guard input.range(of: "^[+-]?[0-9]+(?:\\.[0-9]+)?$", options: .regularExpression) != nil, var number = Decimal(string: input, locale: Locale(identifier: "en_US_POSIX")) else { throw PortfolioIOError.invalid("Ungültige Dezimalzahl: \(input)") }
    var result = Decimal()
    guard NSDecimalMultiplyByPowerOf10(&result, &number, exponent, .plain) == .noError else { throw PortfolioIOError.invalid("Dezimalzahl außerhalb des exakten Wertebereichs") }
    return NSDecimalNumber(decimal: result).stringValue
}
func scaledInteger(_ text: String, exponent: Int16) throws -> String {
    let value = try scaled(text, exponent: exponent)
    guard !value.contains(".") else { throw PortfolioIOError.invalid("Zahl nicht im PP-Maßstab darstellbar: \(text)") }; return value
}
func xmlEscape(_ string: String, attribute: Bool = false) -> String {
    let result = string.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    return attribute ? result.replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "\n", with: "&#10;").replacingOccurrences(of: "\r", with: "&#13;") : result
}
func serializeXML(_ node: XMLNodeModel) throws -> String {
    let attrs = node.attributes.sorted { $0.key < $1.key }.map { " \($0.key)=\"\(xmlEscape($0.value, attribute: true))\"" }.joined()
    let content = node.text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !node.children.isEmpty && !content.isEmpty { throw PortfolioIOError.invalid("Gemischter XML-Inhalt kann nicht verlustfrei geändert werden: \(node.name)") }
    let prefix = node.leadingTrivia.joined(), suffix = node.documentSuffix.joined()
    if node.children.isEmpty && !node.trailingTrivia.isEmpty {
        guard node.parsedText == node.text else { throw PortfolioIOError.invalid("Textänderung mit eingebettetem XML-Kommentar oder Verarbeitungsanweisung ist nicht verlustfrei zuordenbar: \(node.name)") }
        return prefix + "<\(node.name)\(attrs)>" + node.parsedTextContent + "</\(node.name)>" + suffix
    }
    if node.children.isEmpty && node.text.isEmpty && node.trailingTrivia.isEmpty { return prefix + "<\(node.name)\(attrs)/>" + suffix }
    return prefix + "<\(node.name)\(attrs)>" + (node.children.isEmpty ? xmlEscape(node.text) : try node.children.map(serializeXML).joined()) + node.trailingTrivia.joined() + "</\(node.name)>" + suffix
}

func xmlTriviaInventory(_ root: XMLNodeModel) -> [String: Int] {
    var result: [String: Int] = [:]
    root.walk { node in for value in node.leadingTrivia + node.trailingTrivia + node.documentSuffix { result[value, default: 0] += 1 } }
    return result
}
