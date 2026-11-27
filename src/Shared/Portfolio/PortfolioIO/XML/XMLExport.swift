import PDFAdapters
import ImportKit
import Foundation
import PortfolioCore

private final class ExportGraph {
    let graph: XMLGraph
    let originalTrivia: [String: Int]
    var references: [ObjectIdentifier: XMLNodeModel] = [:]
    var securities: [String: XMLNodeModel] = [:]
    var accounts: [String: XMLNodeModel] = [:]
    var portfolios: [String: XMLNodeModel] = [:]
    var transactions: [String: XMLNodeModel] = [:]
    init(_ xml: String) throws {
        graph = XMLGraph(try parseTree(xml))
        originalTrivia = xmlTriviaInventory(graph.root)
        try graph.root.walk { n in if n.attributes["reference"] != nil { references[ObjectIdentifier(n)] = try graph.resolve(n) } }
        func definitions(_ container: String, _ tag: String) throws -> [String: XMLNodeModel] {
            var output: [String: XMLNodeModel] = [:]
            for entry in graph.root.container(container).all(tag) {
                let target = references[ObjectIdentifier(entry)] ?? entry
                let id = try required(target.identifier, "Objekt-ID")
                guard output[id] == nil else { throw PortfolioIOError.invalid("Doppelte Objekt-ID: \(id)") }
                output[id] = target; try promote(entry, target)
            }
            return output
        }
        securities = try definitions("securities", "security"); accounts = try definitions("accounts", "account"); portfolios = try definitions("portfolios", "portfolio")
        for (kind, owners) in [("account", accounts), ("portfolio", portfolios)] {
            for owner in owners.values {
                for entry in owner.container("transactions").all("\(kind)-transaction") {
                    let target = references[ObjectIdentifier(entry)] ?? entry
                    let id = try required(target.identifier, "Buchungs-ID")
                    guard transactions[id] == nil else { throw PortfolioIOError.invalid("Doppelte Buchungs-ID: \(id)") }
                    transactions[id] = target; try promote(entry, target)
                }
            }
        }
    }
    func promote(_ placeholder: XMLNodeModel, _ target: XMLNodeModel) throws {
        if placeholder === target { return }
        guard let old = target.parent, let parent = placeholder.parent, let oldIndex = old.children.firstIndex(where: { $0 === target }), let index = parent.children.firstIndex(where: { $0 === placeholder }) else { throw PortfolioIOError.invalid("Ungültige XML-Objektstruktur") }
        let stub = XMLNodeModel(target.name, attributes: ["reference": "pending"]); stub.parent = old; references[ObjectIdentifier(stub)] = target; old.children[oldIndex] = stub
        target.name = placeholder.name; target.parent = parent; parent.children[index] = target
    }
    @discardableResult func link(_ owner: XMLNodeModel, _ name: String, _ target: XMLNodeModel, attributes: [String: String] = [:]) -> XMLNodeModel {
        var attrs = attributes; attrs["reference"] = "pending"
        let node = owner.add(name, attributes: attrs); references[ObjectIdentifier(node)] = target; return node
    }
    func setLink(_ owner: XMLNodeModel, _ name: String, _ id: String?, _ map: [String: XMLNodeModel], attributes: [String: String] = [:]) throws {
        owner.children.removeAll { $0.name == name }
        if let id { guard let target = map[id] else { throw PortfolioIOError.invalid("Referenz \(name) fehlt: \(id)") }; link(owner, name, target, attributes: attributes) }
    }
    func reconcile(_ container: String, _ tag: String, _ wanted: [String], _ map: inout [String: XMLNodeModel]) throws {
        guard Set(wanted).count == wanted.count, wanted.allSatisfy({ !$0.isEmpty }) else { throw PortfolioIOError.invalid("Doppelte oder fehlende IDs: \(container)") }
        let parent = graph.root.container(container), keep = Set(wanted)
        for (id, node) in map where !keep.contains(id) { parent.children.removeAll { $0 === node }; map[id] = nil }
        for id in wanted where map[id] == nil { let node = parent.add(tag); node.set("uuid", id); map[id] = node }
    }
    // Detach one member of a shared LatestSecurityPrice graph before editing it.
    func editableLatest(_ owner: XMLNodeModel) throws -> XMLNodeModel {
        guard let entry = owner.child("latest") else { return owner.add("latest") }
        let target = references[ObjectIdentifier(entry)] ?? entry
        var other: XMLNodeModel?
        graph.root.walk { node in if node !== entry && references[ObjectIdentifier(node)] === target { other = node } }
        if entry === target, let other { try promote(other, target) }
        if entry === target && other == nil { return target }
        func clone(_ original: XMLNodeModel) -> XMLNodeModel {
            let node = XMLNodeModel(original.name, attributes: original.attributes); node.attributes["id"] = nil
            node.text = original.text; node.leadingTrivia = original.leadingTrivia; node.trailingTrivia = original.trailingTrivia; node.parsedText = original.parsedText; node.parsedTextContent = original.parsedTextContent
            if let destination = references[ObjectIdentifier(original)] { references[ObjectIdentifier(node)] = destination }
            for child in original.children { node.append(clone(child)) }
            return node
        }
        let detached = clone(target); detached.attributes["reference"] = nil
        owner.children.removeAll { $0.name == "latest" }; owner.append(detached)
        return detached
    }
    func emit() throws -> String {
        var active = Set<ObjectIdentifier>(); graph.root.walk { active.insert(ObjectIdentifier($0)) }
        var emitted: [ObjectIdentifier: XMLNodeModel] = [:], outRefs: [(XMLNodeModel, XMLNodeModel)] = []
        func copy(_ input: XMLNodeModel, _ alias: String? = nil, _ attrs: [String: String] = [:]) throws -> XMLNodeModel {
            let target = references[ObjectIdentifier(input)] ?? input, key = ObjectIdentifier(target)
            guard active.contains(key) else { throw PortfolioIOError.invalid("Referenz auf gelöschtes Objekt: \(input.name)") }
            if emitted[key] != nil {
                var attributes = attrs; attributes["reference"] = "pending"
                if let cls = input.attributes["class"] { attributes["class"] = cls }
                let node = XMLNodeModel(alias ?? input.name, attributes: attributes); outRefs.append((node, target)); return node
            }
            var attributes = target.attributes.merging(attrs) { _, new in new }; attributes["reference"] = nil
            let node = XMLNodeModel(alias ?? input.name, attributes: attributes); node.text = target.text; node.leadingTrivia = target.leadingTrivia; node.trailingTrivia = target.trailingTrivia; node.documentSuffix = target.documentSuffix; node.parsedText = target.parsedText; node.parsedTextContent = target.parsedTextContent; emitted[key] = node
            for child in target.children { var attributes: [String: String] = [:]; if child.attributes["reference"] != nil { attributes = child.attributes; attributes["reference"] = nil }; node.append(try copy(child, child.name, attributes)) }
            return node
        }
        let output = try copy(graph.root); output.index()
        func ancestors(_ n: XMLNodeModel) -> [XMLNodeModel] { var result = [n]; var cursor = n.parent; while let item = cursor { result.insert(item, at: 0); cursor = item.parent }; return result }
        for (node, target) in outRefs {
            guard let to = emitted[ObjectIdentifier(target)] else { throw PortfolioIOError.invalid("Nicht geschriebenes XML-Ziel") }
            let a = ancestors(node), b = ancestors(to); var index = 0
            while index < min(a.count, b.count), a[index] === b[index] { index += 1 }
            let parts = Array(repeating: "..", count: a.count - index) + b.dropFirst(index).map { $0.path.split(separator: "/").last.map(String.init) ?? "" }
            node.attributes["reference"] = parts.isEmpty ? "." : parts.joined(separator: "/")
        }
        guard xmlTriviaInventory(output) == originalTrivia else { throw PortfolioIOError.invalid("Diese Strukturänderung würde XML-Kommentare oder Verarbeitungsanweisungen entfernen; Export abgebrochen") }
        return try serializeXML(output)
    }
}

/// Run profile edits through the same alias and XML-trivia checks as the final export.
/// Unchanged profiles still validate dashboard references without emitting the whole graph.
func preflightChartProfileXML(_ document: PortfolioDocument, original: PortfolioDocument, source: String) throws {
    let graph = try ExportGraph(source)
    try exportChartProfiles(graph.graph.root, document: document, original: original)
    if document.chartProfiles != original.chartProfiles { _ = try graph.emit() }
}

package struct PlanScheduleXMLExportError: LocalizedError {
    package let planName: String
    package var errorDescription: String? {
        "PP XML cannot preserve the open and booked months of \(planName). Save a Cockpit backup instead."
    }
}

/// Updates the original graph and writes references in XStream reading order.
public func exportPortfolioXML(_ document: PortfolioDocument) throws -> String {
    guard document.realEstate?.isEmpty != false else {
        throw PortfolioIOError.invalid("PP XML cannot preserve real estate data. Save a Cockpit backup instead.")
    }
    for plan in document.plans where try !canExportPlanSchedule(plan, in: document) {
        throw PlanScheduleXMLExportError(planName: plan.name)
    }
    return try exportPortfolioXML(document, includingGroups: true, allowingSharedAccountPortfolioIDs: false)
}

/// Check a native mutation without treating a deliberately SQLite-only group as exportable.
public func validatePortfolioXMLMutation(_ document: PortfolioDocument) throws {
    let hasNativeOnlyGroups = document.portfolioGroups?.contains {
        portfolioGroupHasSharedOwnerID($0, in: document)
    } == true
    if hasNativeOnlyGroups {
        if document.rawXml == nil {
            try exportPortfolioGroups(try parseTree("<client/>"), document: document,
                original: PortfolioDocument(), checkingNativeSave: true)
        } else {
            try validatePortfolioGroupReferences(document)
        }
    }
    _ = try exportPortfolioXML(
        document, includingGroups: !hasNativeOnlyGroups, allowingSharedAccountPortfolioIDs: true)
}

private func exportPortfolioXML(
    _ document: PortfolioDocument, includingGroups: Bool, allowingSharedAccountPortfolioIDs: Bool
) throws -> String {
    guard document.version == 70 else { throw PortfolioIOError.invalid("Nur PP-XML-Version 70 kann exportiert werden") }
    let source = document.rawXml ?? "<client><version>70</version><baseCurrency>EUR</baseCurrency><securities/><accounts/><portfolios/><watchlists/><plans/><taxonomies/><dashboards/></client>"
    let original = try parsePortfolioXML(source)
    let document = hydrateLegacyMetadata(document, original: original)
    if document.rawXml != nil, original.dashboards == document.dashboards,
       normalized(original, includingGroups: includingGroups) == normalized(document, includingGroups: includingGroups) { return source }
    let g = try ExportGraph(source), root = g.graph.root
    try g.reconcile("securities", "security", document.securities.map(\.id), &g.securities)
    try g.reconcile("accounts", "account", document.accounts.map(\.id), &g.accounts)
    try g.reconcile("portfolios", "portfolio", document.portfolios.map(\.id), &g.portfolios)
    if includingGroups { try exportPortfolioGroups(root, document: document, original: original) }
    try exportChartProfiles(root, document: document, original: original)
    root.set("baseCurrency", document.baseCurrency)
    if let properties = document.properties {
        let parent = root.container("properties")
        let entries = Dictionary(parent.all("entry").compactMap { node -> (String, XMLNodeModel)? in let pair = node.all("string"); return pair.count == 2 ? (pair[0].text, node) : nil }, uniquingKeysWith: { _, latest in latest })
        parent.children.removeAll { node in let pair = node.all("string"); return node.name == "entry" && pair.count == 2 && properties[pair[0].text] == nil }
        for key in properties.keys.sorted() {
            if let entry = entries[key] { entry.all("string")[1].text = properties[key]! }
            else { let entry = parent.add("entry"); entry.add("string").text = key; entry.add("string").text = properties[key]! }
        }
    }
    for security in document.securities {
        let n = g.securities[security.id]!
        for (key, value) in [("name", security.name), ("currencyCode", security.currency), ("isin", security.isin), ("wkn", security.wkn), ("tickerSymbol", security.ticker), ("calendar", security.calendar), ("feed", security.feed), ("feedURL", security.feedUrl), ("note", security.note), ("isRetired", security.retired.map(String.init))] { n.set(key, value) }
        n.set("latestFeed", security.latestFeed); n.set("latestFeedURL", security.latestFeedURL)
        let feedProperties = security.feedProperties ?? [:], oldProperties = Dictionary(n.all("property").filter { $0.attributes["type"] == "FEED" }.compactMap { node in node.attributes["name"].map { ($0, node) } }, uniquingKeysWith: { first, _ in first })
        n.children.removeAll { $0.name == "property" && $0.attributes["type"] == "FEED" && feedProperties[$0.attributes["name"] ?? ""] == nil }
        for (key, value) in feedProperties { let property = oldProperties[key] ?? n.add("property", attributes: ["type": "FEED", "name": key]); property.text = value }
        let prices = n.container("prices"), old = Dictionary(prices.all("price").compactMap { p in p.attributes["t"].map { ($0, p) } }, uniquingKeysWith: { first, _ in first })
        prices.children.removeAll { $0.name == "price" }
        guard Set(security.prices.map(\.date)).count == security.prices.count else { throw PortfolioIOError.invalid("Doppelte Kursdaten") }
        for price in security.prices { let p = old[price.date] ?? XMLNodeModel("price"); p.attributes["t"] = price.date; p.attributes["v"] = try scaledInteger(price.value, exponent: 8); prices.append(p) }
        let previousSecurity = original.securities.first { $0.id == security.id }
        if security.latest != previousSecurity?.latest || security.latestDetails != previousSecurity?.latestDetails {
            if let latest = security.latest {
                let node = try g.editableLatest(n); node.attributes["t"] = latest.date; node.attributes["v"] = try scaledInteger(latest.value, exponent: 8)
                try writeLatestDetails(security.latestDetails, node: node)
            } else {
                // Promote a shared target to a surviving reference before deleting this quote.
                _ = try g.editableLatest(n)
                n.children.removeAll { $0.name == "latest" }
            }
        }
        if security.events != original.securities.first(where: { $0.id == security.id })?.events {
            let events = n.container("events"); events.children.removeAll { ["event", "dividendEvent"].contains($0.name) }
            for event in security.events ?? [] {
                let e = event.sourcePath.flatMap { g.graph.paths[$0] } ?? XMLNodeModel(event.type == "DIVIDEND_PAYMENT" ? "dividendEvent" : "event")
                e.set("date", event.date.isEmpty ? nil : event.date); e.set("type", event.type); e.set("details", event.details); e.set("source", event.source); e.set("paymentDate", event.paymentDate?.isEmpty == true ? nil : event.paymentDate)
                if let amount = event.amount { guard let currency = event.currency else { throw PortfolioIOError.invalid("Ereignisbetrag ohne Währung") }; let a = e.container("amount"); a.attributes["amount"] = try scaledInteger(amount, exponent: 2); a.attributes["currency"] = currency } else { e.children.removeAll { $0.name == "amount" } }
                events.append(e)
            }
        }
    }
    for account in document.accounts { let n = g.accounts[account.id]!; n.set("name", account.name); n.set("currencyCode", account.currency); n.set("note", account.note); n.set("isRetired", account.retired.map(String.init)); _ = n.container("transactions") }
    for portfolio in document.portfolios { let n = g.portfolios[portfolio.id]!; n.set("name", portfolio.name); n.set("note", portfolio.note); n.set("isRetired", portfolio.retired.map(String.init)); _ = n.container("transactions"); try g.setLink(n, "referenceAccount", portfolio.referenceAccountId, g.accounts) }
    guard Set(document.transactions.map(\.id)).count == document.transactions.count else { throw PortfolioIOError.invalid("Doppelte Buchungs-ID") }
    let oldTx = Dictionary(uniqueKeysWithValues: original.transactions.map { ($0.id, $0) }), wanted = Set(document.transactions.map(\.id))
    for (id, node) in g.transactions where !wanted.contains(id) { node.parent?.children.removeAll { $0 === node }; g.transactions[id] = nil }
    for tx in document.transactions {
        guard let owner = (tx.ownerType == "account" ? g.accounts : tx.ownerType == "portfolio" ? g.portfolios : [:])[tx.ownerId] else { throw PortfolioIOError.invalid("Buchungsinhaber fehlt") }
        if let prior = oldTx[tx.id], prior.ownerId != tx.ownerId || prior.ownerType != tx.ownerType { throw PortfolioIOError.invalid("Bestehende Buchungen können nicht in andere Konten/Depots verschoben werden") }
        if g.transactions[tx.id] == nil { let n = owner.container("transactions").add("\(tx.ownerType)-transaction"); n.set("uuid", tx.id); g.transactions[tx.id] = n }
        let n = g.transactions[tx.id]!
        n.set("type", tx.type); n.set("date", tx.date); n.set("currencyCode", tx.currency); n.set("note", tx.note)
        if tx.ownerType == "account" { n.set("exDate", tx.exDate) }
        else if tx.exDate != nil { throw PortfolioIOError.invalid("Ex-Datum ist nur für Kontobuchungen definiert") }
        n.set("amount", try scaledInteger(tx.amount, exponent: 2)); n.set("shares", try scaledInteger(tx.shares, exponent: 8)); try g.setLink(n, "security", tx.securityId, g.securities)
        if oldTx[tx.id]?.units != tx.units {
            n.children.removeAll { $0.name == "units" }
            if !tx.units.isEmpty { let parent = n.add("units"); for unit in tx.units {
                let u = parent.add("unit", attributes: ["type": unit.type]); u.add("amount", attributes: ["currency": unit.currency, "amount": try scaledInteger(unit.amount, exponent: 2)])
                if let foreign = unit.forexAmount { guard let currency = unit.forexCurrency, let rate = unit.exchangeRate else { throw PortfolioIOError.invalid("Unvollständige Fremdwährungseinheit") }; u.add("forex", attributes: ["currency": currency, "amount": try scaledInteger(foreign, exponent: 2)]); u.set("exchangeRate", rate) }
            } }
        }
    }
    let grouped = Dictionary(grouping: document.transactions.filter { $0.crossEntryId != nil }, by: { $0.crossEntryId! })
    for (group, txs) in grouped {
        guard txs.count == 2 else { throw PortfolioIOError.invalid("Gegenbuchung fehlt: \(group)") }
        let members = txs.filter { oldTx[$0.id] != nil }
        if !members.isEmpty { guard members.count == 2, members.allSatisfy({ oldTx[$0.id]?.crossEntryId == group }) else { throw PortfolioIOError.invalid("Bestehende Gegenbuchungen können nicht neu zugeordnet werden") }; continue }
        let a = txs[0], b = txs[1]
        guard a.date == b.date else { throw PortfolioIOError.invalid("Gegenbuchungsdatum ist inkonsistent") }
        let cls: String, definitions: [(String, XMLNodeModel)]
        if a.ownerType != b.ownerType, a.type == b.type, ["BUY", "SELL"].contains(a.type) {
            let pt = a.ownerType == "portfolio" ? a : b, at = a.ownerType == "account" ? a : b
            guard pt.currency == at.currency, try scaled(pt.amount, exponent: 0) == scaled(at.amount, exponent: 0), pt.securityId == at.securityId, try scaled(at.shares, exponent: 0) == "0", at.units.isEmpty else { throw PortfolioIOError.invalid("Inkonsistente Kauf-/Verkaufsgegenbuchung") }
            cls = "buysell"; definitions = [("portfolio", g.portfolios[pt.ownerId]!), ("portfolioTransaction", g.transactions[pt.id]!), ("account", g.accounts[at.ownerId]!), ("accountTransaction", g.transactions[at.id]!)]
        } else if a.ownerType == b.ownerType, Set([a.type, b.type]) == Set(["TRANSFER_IN", "TRANSFER_OUT"]) {
            let from = a.type == "TRANSFER_OUT" ? a : b, to = a.type == "TRANSFER_IN" ? a : b
            guard from.ownerId != to.ownerId else { throw PortfolioIOError.invalid("Übertrag benötigt verschiedene Konten/Depots") }
            if a.ownerType == "portfolio" { guard from.securityId == to.securityId, try scaled(from.shares, exponent: 0) == scaled(to.shares, exponent: 0), from.currency == to.currency, try scaled(from.amount, exponent: 0) == scaled(to.amount, exponent: 0) else { throw PortfolioIOError.invalid("Inkonsistenter Depotübertrag") } }
            let owners = a.ownerType == "account" ? g.accounts : g.portfolios, prefix = a.ownerType
            cls = prefix + "-transfer"; definitions = [(prefix + "From", owners[from.ownerId]!), ("transactionFrom", g.transactions[from.id]!), (prefix + "To", owners[to.ownerId]!), ("transactionTo", g.transactions[to.id]!)]
        } else { throw PortfolioIOError.invalid("Nicht unterstützte Gegenbuchungsart") }
        let cross = g.transactions[a.id]!.add("crossEntry", attributes: ["class": cls])
        for (name, node) in definitions { g.link(cross, name, node) }; g.link(g.transactions[b.id]!, "crossEntry", cross, attributes: ["class": cls])
    }
    try exportSecurityAttributes(document, original: original, root: root, securities: g.securities)
    try exportAncillary(document, original: original, graph: g)
    let xml = try g.emit()
    let actual = try parsePortfolioXML(xml, allowingSharedAccountPortfolioIDs: allowingSharedAccountPortfolioIDs)
    guard normalized(actual, includingGroups: includingGroups) == normalized(document, includingGroups: includingGroups) else { throw PortfolioIOError.invalid("Diese Änderung kann noch nicht verlustfrei als PP-XML exportiert werden") }
    return xml
}

private func exportAncillary(_ document: PortfolioDocument, original: PortfolioDocument, graph g: ExportGraph) throws {
    // Update only modeled fields so existing lists retain unknown metadata.
    let watchParent = g.graph.root.container("watchlists")
    let oldWatches = Dictionary(uniqueKeysWithValues: original.watchlists.compactMap { w in g.graph.paths[w.id].map { (w.id, $0) } })
    let wantedWatches = Set(document.watchlists.map(\.id))
    watchParent.children.removeAll { node in node.name == "watchlist" && !oldWatches.contains { wantedWatches.contains($0.key) && $0.value === node } }
    for watch in document.watchlists {
        let n = oldWatches[watch.id] ?? watchParent.add("watchlist"); n.set("name", watch.name)
        let securities = n.container("securities"); securities.children.removeAll { $0.name == "security" }
        for id in watch.securityIds { guard let target = g.securities[id] else { throw PortfolioIOError.invalid("Watchlist-Wertpapier fehlt") }; g.link(securities, "security", target) }
    }
    let planParent = g.graph.root.container("plans"), oldPlans = Dictionary(uniqueKeysWithValues: original.plans.compactMap { p in g.graph.paths[p.sourcePath ?? p.id].map { (p.id, $0) } }), wantedPlans = Set(document.plans.map(\.id))
    planParent.children.removeAll { n in n.name == "investment-plan" && !oldPlans.contains { wantedPlans.contains($0.key) && $0.value === n } }
    for plan in document.plans {
        let n = oldPlans[plan.id] ?? planParent.add("investment-plan"); n.set("name", plan.name); n.set("note", plan.note); n.set("autoGenerate", String(plan.autoGenerate)); n.set("start", plan.start); n.set("interval", String(plan.interval)); n.set("type", plan.type)
        n.set("amount", try scaledInteger(plan.amount, exponent: 2)); n.set("fees", try scaledInteger(plan.fees, exponent: 2)); n.set("taxes", try scaledInteger(plan.taxes, exponent: 2))
        try g.setLink(n, "security", plan.securityId, g.securities); try g.setLink(n, "account", plan.accountId, g.accounts); try g.setLink(n, "portfolio", plan.portfolioId, g.portfolios)
        let list = n.container("transactions"); list.children.removeAll { ["account-transaction", "portfolio-transaction"].contains($0.name) }
        for id in plan.transactionIds { guard let target = g.transactions[id], let tx = document.transactions.first(where: { $0.id == id }) else { throw PortfolioIOError.invalid("Sparplanbuchung fehlt") }; g.link(list, tx.ownerType + "-transaction", target) }
    }
    func config(_ owner: XMLNodeModel, _ values: [String: String]) {
        let parent = owner.container("configuration"); var existing: [String: XMLNodeModel] = [:]
        for entry in parent.all("entry") { let pair = entry.all("string"); if pair.count == 2 { existing[pair[0].text] = entry } }
        parent.children.removeAll { n in existing.contains { values[$0.key] == nil && $0.value === n } }
        for (key, value) in values { let entry: XMLNodeModel; if let old = existing[key] { entry = old } else { entry = parent.add("entry"); entry.add("string").text = key; entry.add("string") }; entry.all("string")[1].text = value }
    }
    let dashParent = g.graph.root.container("dashboards"), oldDash = Dictionary(uniqueKeysWithValues: original.dashboards.compactMap { d in g.graph.paths[d.sourcePath ?? ""].map { (d.id, $0) } }), wantedDash = Set(document.dashboards.map(\.id))
    dashParent.children.removeAll { n in n.name == "dashboard" && !oldDash.contains { wantedDash.contains($0.key) && $0.value === n } }
    for dashboard in document.dashboards {
        let n = oldDash[dashboard.id] ?? dashParent.add("dashboard"); if oldDash[dashboard.id] == nil { n.set("id", dashboard.id) }; n.attributes["name"] = dashboard.name; config(n, dashboard.configuration)
        let imported = original.dashboards.first { $0.id == dashboard.id }
        let columnPaths = Set(imported?.columns.compactMap(\.sourcePath) ?? [])
        let widgetPaths = Set(imported?.columns.flatMap { $0.widgets.compactMap(\.sourcePath) } ?? [])
        var used = Set<String>()
        func node(_ path: String?, tag: String, allowed: Set<String>) throws -> XMLNodeModel {
            guard let path else { return XMLNodeModel(tag) }
            guard allowed.contains(path), used.insert(path).inserted,
                  let existing = g.graph.paths[path], existing.name == tag else {
                throw PortfolioIOError.invalid("Dashboard enthält einen doppelten oder fremden XML-Quellpfad: \(tag)")
            }
            return existing
        }
        // Detach every imported widget first: a move can target a column processed earlier.
        for path in widgetPaths {
            if let widget = g.graph.paths[path] { widget.parent?.children.removeAll { $0 === widget }; widget.parent = nil }
        }
        let cols = n.container("columns"); cols.children.removeAll { $0.name == "column" }
        for column in dashboard.columns {
            let c = try node(column.sourcePath, tag: "column", allowed: columnPaths)
            c.parent?.children.removeAll { $0 === c }; c.set("weight", String(column.weight))
            let widgets = c.container("widgets")
            for widget in column.widgets {
                let w = try node(widget.sourcePath, tag: "widget", allowed: widgetPaths)
                w.attributes["type"] = widget.type; w.set("label", widget.label); config(w, widget.configuration)
                widgets.append(w)
            }
            cols.append(c)
        }
    }
    let taxonomyParent = g.graph.root.container("taxonomies")
    var taxonomies: [String: XMLNodeModel] = [:], classes: [String: XMLNodeModel] = [:]
    var originalChildOrder: [String: [String]] = [:]
    func rememberClassification(_ node: XMLNodeModel) {
        let id = node.value("id") ?? node.path
        classes[id] = node
        let children = node.child("children")?.all("classification") ?? []
        originalChildOrder[id] = children.map { $0.value("id") ?? $0.path }
        for child in children { rememberClassification(child) }
    }
    for n in taxonomyParent.all("taxonomy") {
        if let id = n.value("id") { taxonomies[id] = n }
        if let root = n.child("root") { rememberClassification(root) }
    }
    let wanted = Set(document.taxonomies.map(\.id)); taxonomyParent.children.removeAll { $0.name == "taxonomy" && !wanted.contains($0.value("id") ?? "") }; var used = Set<String>()
    func classification(_ model: Classification, parent: XMLNodeModel, root: Bool,
                        rank: Int, rewriteRank: Bool = false) throws -> XMLNodeModel {
        guard used.insert(model.id).inserted else { throw PortfolioIOError.invalid("Doppelte Klassifikations-ID") }
        let n = classes[model.id] ?? XMLNodeModel(root ? "root" : "classification"); n.parent?.children.removeAll { $0 === n }; n.name = root ? "root" : "classification"; n.parent = parent
        n.set("id", model.id); n.set("name", model.name); n.set("color", model.color); n.set("weight", model.weight)
        if !root && (rewriteRank || n.child("rank") == nil) { n.set("rank", String(rank)) }
        n.children.removeAll { $0.name == "parent" }; if !root, let classificationParent = parent.parent { g.link(n, "parent", classificationParent) }
        let children = n.container("children")
        children.children.removeAll { $0.name == "classification" }
        // Portfolio Performance sorts siblings by rank, independently of XML order.
        let orderChanged = originalChildOrder[model.id] != model.children.map(\.id)
        for (index, child) in model.children.enumerated() {
            children.append(try classification(child, parent: children, root: false, rank: index, rewriteRank: orderChanged))
        }
        let assignments = n.container("assignments"); var oldAssignments: [String: XMLNodeModel] = [:]
        for a in assignments.all("assignment") { if let link = a.child("investmentVehicle"), let target = g.references[ObjectIdentifier(link)], let id = target.identifier { oldAssignments[id] = a } }
        assignments.children.removeAll { $0.name == "assignment" }
        for item in model.assignments { guard let vehicle = g.securities[item.vehicleId] ?? g.accounts[item.vehicleId] else { throw PortfolioIOError.invalid("Klassifikationsobjekt fehlt") }; let a = oldAssignments[item.vehicleId] ?? XMLNodeModel("assignment"); a.children.removeAll { $0.name == "investmentVehicle" }; g.link(a, "investmentVehicle", vehicle, attributes: ["class": g.securities[item.vehicleId] == nil ? "account" : "security"]); a.set("weight", item.weight); a.set("rank", item.rank.map(String.init)); assignments.append(a) }
        return n
    }
    for taxonomy in document.taxonomies { let n = taxonomies[taxonomy.id] ?? taxonomyParent.add("taxonomy"); n.set("id", taxonomy.id); n.set("name", taxonomy.name); _ = n.container("dimensions"); n.children.removeAll { $0.name == "root" }; n.append(try classification(taxonomy.root, parent: n, root: true, rank: 0)) }
}

private func normalized(_ original: PortfolioDocument, includingGroups: Bool) -> PortfolioDocument {
    var d = original; d.transactionMetadataVersion = nil; d.portfolioGroupsMetadataVersion = nil
    d.portfolioGroups = includingGroups ? d.portfolioGroups?.map { original in
        guard original.hasValidWeights else { return original }
        var group = original
        let accounts = Dictionary(group.accountIds.map { ($0, group.accountWeight($0)) }, uniquingKeysWith: { first, _ in first })
            .filter { $0.value != 10_000 }
        let portfolios = Dictionary(group.portfolioIds.map { ($0, group.portfolioWeight($0)) }, uniquingKeysWith: { first, _ in first })
            .filter { $0.value != 10_000 }
        group.weights = nil
        group.accountWeights = accounts.isEmpty ? nil : accounts
        group.portfolioWeights = portfolios.isEmpty ? nil : portfolios
        return group
    } : nil
    d.rawXml = nil; d.warnings = []; d.exchangeRates = nil; if d.portfolioGroups?.isEmpty == true { d.portfolioGroups = nil }; if d.properties?.isEmpty == true { d.properties = nil }
    d.chartProfilesMetadataVersion = nil
    d.realEstate = nil
    if d.chartProfiles?.isEmpty == true { d.chartProfiles = nil }
    d.chartProfiles = d.chartProfiles?.map { var profile = $0; profile.sourcePath = nil; return profile }
    d.securityAttributeDefinitions = d.securityAttributeDefinitions?.isEmpty == true ? nil : d.securityAttributeDefinitions?.map { var value = $0; value.sourcePath = nil; return value }.sorted { $0.id < $1.id }
    for i in d.securities.indices {
        if d.securities[i].latest == nil { d.securities[i].latestDetails = nil }
        else if d.securities[i].latestDetails == nil { d.securities[i].latestDetails = LatestQuoteDetails() }
        d.securities[i].typedAttributes = d.securities[i].typedAttributes?.isEmpty == true ? nil : d.securities[i].typedAttributes?.mapValues { var value = $0; value.sourcePath = nil; return value }
    }
    let groups = Dictionary(grouping: d.transactions.filter { $0.crossEntryId != nil }, by: { $0.crossEntryId! }).mapValues { $0.map(\.id).sorted().joined(separator: "|") }
    d.securities = d.securities.map { var x = $0; x.sourcePath = nil; x.retired = x.retired ?? false; if x.feedProperties?.isEmpty == true { x.feedProperties = nil }; x.events = x.events?.isEmpty == true ? nil : x.events?.map { var e = $0; e.sourcePath = nil; if e.paymentDate?.isEmpty == true { e.paymentDate = nil }; return e }; return x }.sorted { $0.id < $1.id }
    d.accounts = d.accounts.map { var x = $0; x.sourcePath = nil; x.retired = x.retired ?? false; return x }.sorted { $0.id < $1.id }
    d.portfolios = d.portfolios.map { var x = $0; x.sourcePath = nil; x.retired = x.retired ?? false; return x }.sorted { $0.id < $1.id }
    d.transactions = d.transactions.map { var x = $0; x.sourcePath = nil; x.crossEntryId = x.crossEntryId.flatMap { groups[$0] }; return x }.sorted { $0.id < $1.id }
    d.watchlists = d.watchlists.map { var x = $0; x.id = ""; return x }
    d.plans = d.plans.map {
        var plan = $0
        plan.id = ""
        plan.sourcePath = nil
        // PP XML derives the schedule from linked transactions. The public export checks compatibility first.
        plan.manuallyBookedMonths = nil
        return plan
    }
    d.dashboards = d.dashboards.map { var x = $0; x.sourcePath = nil; x.columns = x.columns.map { var c = $0; c.sourcePath = nil; c.widgets = c.widgets.map { var w = $0; w.sourcePath = nil; return w }; return c }; return x }
    return d
}
