import Foundation
import PortfolioCore

// Format derived from PP 0.90.0 ClientFilterMenu/ConfigurationSet (EPL-1.0).
private let groupSetKey = "client-filter-definitions"
private func groupEntries(_ root: XMLNodeModel) -> [XMLNodeModel] {
    root.child("settings")?.child("configurationSets")?.all("entry").filter { $0.value("string") == groupSetKey } ?? []
}
private func groupNodes(_ root: XMLNodeModel) -> [XMLNodeModel] {
    groupEntries(root).flatMap { $0.child("config-set")?.child("configurations")?.all("config") ?? [] }
}
func parsePortfolioGroups(_ root: XMLNodeModel, document: inout PortfolioDocument) {
    let nodes = groupNodes(root), accounts = Set(document.accounts.map(\.id)), portfolios = Set(document.portfolios.map(\.id))
    var groups: [PortfolioGroup] = []
    for node in nodes {
        let id = node.value("uuid") ?? "", tokens = (node.value("data") ?? "").components(separatedBy: ",")
        guard !id.isEmpty, let name = node.value("name"), nodes.filter({ $0.value("name") == name }).count == 1, nodes.filter({ $0.value("uuid") == id }).count == 1,
              !tokens.isEmpty, Set(tokens).count == tokens.count,
              tokens.allSatisfy({ accounts.contains($0) || portfolios.contains($0) }),
              groupEntries(root).count == 1 else {
            document.warnings.append("PP-Gruppe \(node.value("name") ?? id) enthält gewichtete, unbekannte oder mehrdeutige Mitglieder und bleibt unverändert im Original-XML; sie ist nicht bearbeitbar.")
            continue
        }
        groups.append(PortfolioGroup(id: id, name: name, portfolioIds: tokens.filter { portfolios.contains($0) }, accountIds: tokens.filter { accounts.contains($0) }))
    }
    document.portfolioGroups = groups
}

func exportPortfolioGroups(_ root: XMLNodeModel, document: PortfolioDocument, original: PortfolioDocument) throws {
    guard let wanted = document.portfolioGroups else { return }
    let previous = original.portfolioGroups ?? []
    let accounts = Set(document.accounts.map(\.id)), portfolios = Set(document.portfolios.map(\.id))
    let nodes = groupNodes(root), previousIds = Set(previous.map(\.id)), wantedIds = Set(wanted.map(\.id))
    let protectedIds = Set(nodes.compactMap { $0.value("uuid") }).subtracting(previousIds)
    guard wantedIds.count == wanted.count else { throw PortfolioIOError.invalid("Doppelte Gruppen-ID") }
    for group in wanted {
        let members = group.portfolioIds + group.accountIds
        guard !group.id.isEmpty, !protectedIds.contains(group.id), !group.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !members.isEmpty, Set(members).count == members.count,
              Set(group.portfolioIds).isSubset(of: portfolios), Set(group.accountIds).isSubset(of: accounts),
              members.allSatisfy({ !$0.contains(",") && !$0.contains(":") }) else {
            throw PortfolioIOError.invalid("Gruppe \(group.name): ungültige oder geschützte ID beziehungsweise Mitglieder")
        }
    }
    let removedOwners = Set((original.accounts.map(\.id) + original.portfolios.map(\.id))).subtracting(accounts.union(portfolios))
    for node in nodes where protectedIds.contains(node.value("uuid") ?? "") {
        let members = (node.value("data") ?? "").components(separatedBy: ",").map { String($0.split(separator: ":").first ?? "") }
        guard removedOwners.isDisjoint(with: members) else { throw PortfolioIOError.invalid("Ein gelöschtes Konto oder Depot wird von einer geschützten PP-Gruppe verwendet") }
    }
    guard wanted != previous else { return }
    guard groupEntries(root).count <= 1 else { throw PortfolioIOError.invalid("Mehrere PP-Gruppenkonfigurationen sind nicht bearbeitbar") }
    let removed = previousIds.subtracting(wantedIds)
    let ignored = Set(nodes.filter { removed.contains($0.value("uuid") ?? "") }.map(ObjectIdentifier.init))
    func referenced(_ node: XMLNodeModel, _ id: String) -> Bool {
        if ignored.contains(ObjectIdentifier(node)) { return false }
        return node.text.contains(id) || node.attributes.values.contains(where: { $0.contains(id) }) || node.children.contains { referenced($0, id) }
    }
    for id in removed where referenced(root, id) { throw PortfolioIOError.invalid("Gruppe \(id) wird noch von einer PP-Konfiguration referenziert; Löschen abgebrochen") }
    let entries = root.container("settings").container("configurationSets")
    let entry = groupEntries(root).first ?? entries.add("entry")
    if entry.child("string") == nil { entry.add("string").text = groupSetKey }
    let configurations = entry.container("config-set").container("configurations")
    configurations.children.removeAll { $0.name == "config" && removed.contains($0.value("uuid") ?? "") }
    for group in wanted {
        let node = nodes.first { $0.value("uuid") == group.id } ?? configurations.add("config")
        // Existing untouched groups keep original member order and all metadata.
        if previous.first(where: { $0.id == group.id }) == group { continue }
        node.set("uuid", group.id); node.set("name", group.name); node.set("data", (group.portfolioIds + group.accountIds).joined(separator: ","))
    }
}

/// Uses the export adapter's reference checks without serializing XML or changing the document.
public func validatePortfolioGroupRemoval(_ groupId: String, from document: PortfolioDocument) throws {
    guard let xml = document.rawXml else { return }
    let original = try parsePortfolioXML(xml)
    var proposed = hydrateLegacyMetadata(document, original: original)
    proposed.portfolioGroups?.removeAll { $0.id == groupId }
    try exportPortfolioGroups(parseTree(xml), document: proposed, original: original)
}

/// Validate typed and protected group references before committing any edited snapshot.
public func validatePortfolioGroupReferences(_ document: PortfolioDocument) throws {
    guard let xml = document.rawXml else { return }
    let original = try parsePortfolioXML(xml)
    let proposed = hydrateLegacyMetadata(document, original: original)
    try exportPortfolioGroups(parseTree(xml), document: proposed, original: original)
}
