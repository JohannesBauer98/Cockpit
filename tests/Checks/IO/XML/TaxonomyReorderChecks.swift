import Foundation
import PortfolioCore
import PortfolioIO

struct TaxonomyReorderCheckSuite: CheckSuite {
  static let module: CheckModule = .io
  static let name = "io.xml.taxonomyreorder"

  static func run() async throws -> Int {
    var sample = PortfolioDocument(baseCurrency: "EUR", securities: [],
      accounts: [Account(id: "cash", name: "Cash", currency: "EUR")], portfolios: [], transactions: [])
    let equity = Classification(id: "equity", name: "Equity", weight: "6000", children: [
      Classification(id: "funds", name: "Funds", weight: "10000"),
    ], assignments: [ClassificationAssignment(vehicleId: "cash", weight: "5000", rank: 7)])
    let bonds = Classification(id: "bonds", name: "Bonds", weight: "4000")
    sample.taxonomies = [Taxonomy(id: "test", name: "Asset classes",
      root: Classification(id: "root", name: "Assets", weight: "10000", children: [equity, bonds]))]
    let originalXML = try XMLDocument(xmlString: exportPortfolioXML(sample))
    let rootPath = "/client/taxonomies/taxonomy/root"
    let equityPath = "\(rootPath)/children/classification[id='equity']"
    let fundsPath = "\(equityPath)/children/classification[id='funds']"
    let node = try originalXML.nodes(forXPath: equityPath).first as? XMLElement
    node?.addChild(XMLElement(name: "extensionField", stringValue: "keep"))
    (try originalXML.nodes(forXPath: "\(fundsPath)/rank").first)?.stringValue = "11"
    var document = try parsePortfolioXML(originalXML.xmlString)

    document.taxonomies[0].root.children.swapAt(0, 1)
    let reordered = try exportPortfolioXML(document)
    let tree = try XMLDocument(xmlString: reordered)
    func values(_ tree: XMLDocument, _ path: String) throws -> [String] {
      try tree.nodes(forXPath: path).compactMap(\.stringValue)
    }
    try require(try values(tree, "\(rootPath)/children/classification/id") == ["bonds", "equity"]
      && values(tree, "\(rootPath)/children/classification/rank") == ["0", "1"],
      "XML order and Portfolio Performance ranks both reflect the new sibling order")
    try require(try values(tree, "\(fundsPath)/rank") == ["11"],
      "Changing the root order preserves ranks in unaffected sibling groups")

    document = try parsePortfolioXML(reordered)
    let moved = document.taxonomies[0].root.children.removeLast()
    document.taxonomies[0].root.children[0].children.append(moved)
    let nested = try exportPortfolioXML(document)
    let nestedTree = try XMLDocument(xmlString: nested)
    let nestedPath = "\(rootPath)/children/classification[id='bonds']/children/classification[id='equity']"
    try require(try parsePortfolioXML(nested).taxonomies == document.taxonomies,
      "The nested tree and its assignment roundtrip with the same identity and weight")
    try require(try values(nestedTree, "\(nestedPath)/parent/@reference") == ["../../.."]
      && values(nestedTree, "\(nestedPath)/rank") == ["0"]
      && values(nestedTree, "\(nestedPath)/extensionField") == ["keep"]
      && values(nestedTree, "\(nestedPath)/assignments/assignment/rank") == ["7"],
      "A reparented category gets the new parent reference and keeps its metadata and assignment rank")

    // The editor can put the previous root under a fresh portfolio root.
    var oldRoot = try parsePortfolioXML(originalXML.xmlString)
    let previousRoot = oldRoot.taxonomies[0].root
    oldRoot.taxonomies[0].root = Classification(id: "new-root", name: "Entire Portfolio", weight: "10000",
      children: [previousRoot])
    let wrappedXML = try exportPortfolioXML(oldRoot)
    let wrapped = try XMLDocument(xmlString: wrappedXML)
    let wrappedRoot = "\(rootPath)/children/classification[id='root']"
    try require(try parsePortfolioXML(wrappedXML).taxonomies == oldRoot.taxonomies
      && values(wrapped, "\(wrappedRoot)/parent/@reference") == ["../../.."]
      && values(wrapped, "\(wrappedRoot)/children/classification[id='equity']/extensionField") == ["keep"],
      "Adding a new taxonomy root preserves the previous root, its references and descendant metadata")
    return 5
  }
}
