import ReferenceCases
import Foundation
import PortfolioCore
import PortfolioIO

func runXMLTriviaChecks() throws -> Int {
    let root = CheckPaths.repository
    let source = try String(contentsOf: ReferenceCase.resolve("reference/synthetic.xml"), encoding: .utf8)
    let decorated = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!--before root--><?portfolio mode=\"retain\"?>" + source
        .replacingOccurrences(of: "<baseCurrency>", with: "<!--currency--><?currency audit?><baseCurrency>")
        .replacingOccurrences(of: "<prices>", with: "<prices><!--price history-->")
        .replacingOccurrences(of: "</security>", with: "<note>vor<!--inline comment-->nach<?inline keep?>Ende</note><!--security tail--></security>")
        .replacingOccurrences(of: "</client>", with: "<!--root tail--><?tail keep?></client>") + "<!--after root--><?after keep?>"
    var doc = try parsePortfolioXML(decorated)
    try require(try exportPortfolioXML(doc) == decorated, "Unchanged comment/PI XML remains byte exact")
    doc.accounts[0].name = "XML-Kommentarprüfung"
    let output = try exportPortfolioXML(doc)
    try require(output.hasPrefix("<!--before root--><?portfolio mode=\"retain\"?><client>") && output.hasSuffix("</client><!--after root--><?after keep?>"), "Document prologue/epilogue trivia survives")
    try require(output.contains("<!--currency--><?currency audit?><baseCurrency>EUR</baseCurrency>"), "Inter-element comment/PI position survives")
    try require(output.contains("<prices><!--price history--><price"), "Price reconstruction preserves anchored comment")
    try require(output.contains("<note>vor<!--inline comment-->nach<?inline keep?>Ende</note>") && output.contains("<!--security tail--></security>"), "Untouched scalar inline comment and PI survive")
    try require(try parsePortfolioXML(output).accounts[0].name == "XML-Kommentarprüfung", "Edited XML with comments remains modeled")
    let local = root.appendingPathComponent(".local/oracle"); try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
    try output.write(to: local.appendingPathComponent("native-trivia.xml"), atomically: true, encoding: .utf8)
    doc.securities[0].note = "Geänderter Mischtext"
    var rejected = false; do { _ = try exportPortfolioXML(doc) } catch { rejected = true }
    try require(rejected, "Ambiguous inline-comment scalar edit fails without losing trivia")
    var removal = try parsePortfolioXML(decorated); removal.securities[0].prices.removeFirst()
    rejected = false; do { _ = try exportPortfolioXML(removal) } catch { rejected = true }
    try require(rejected, "Removing a comment-bearing element requires explicit preservation")
    let duplicate = source.replacingOccurrences(of: "<baseCurrency>", with: "<!--duplicate--><!--duplicate--><baseCurrency>")
    var dup = try parsePortfolioXML(duplicate); dup.accounts[0].name = "Duplikate"
    let duplicateOutput = try exportPortfolioXML(dup)
    try require(duplicateOutput.components(separatedBy: "<!--duplicate-->").count == 3, "Duplicate comments retain multiplicity")
    let originalPP = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "xml/xml-trivia").file("oracle/xml-trivia"))) as! [String: Any]
    let basePP = try JSONSerialization.jsonObject(with: Data(contentsOf: ReferenceCase(id: "pdf/synthetic").file("oracle/synthetic"))) as! [String: Any]
    for field in ["balances", "holdings", "performance"] {
        let a = try JSONSerialization.data(withJSONObject: originalPP[field]!, options: .sortedKeys), b = try JSONSerialization.data(withJSONObject: basePP[field]!, options: .sortedKeys)
        try require(a == b, "Original PP trivia roundtrip preserves \(field)")
    }
    return 12
}

struct XMLTriviaCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.xml.xmltrivia"
  static func run() async throws -> Int { try runXMLTriviaChecks() }
}
