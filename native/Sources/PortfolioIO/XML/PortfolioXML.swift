import ImportKit
import Foundation
import PortfolioCore

/// Reads Portfolio Performance 0.90.0 XML (format version 70), including XStream references.
public func parsePortfolioXML(_ xml: String) throws -> PortfolioDocument {
    try parsePortfolioXML(xml, allowingSharedAccountPortfolioIDs: false)
}

// Native validation alone can parse an intermediate XML graph with distinct
// account/depot objects sharing a UUID. Interchange keeps the strict guard.
func parsePortfolioXML(_ xml: String, allowingSharedAccountPortfolioIDs: Bool) throws -> PortfolioDocument {
    let graph = XMLGraph(try parseTree(xml)), client = graph.root
    guard client.value("version") == "70" else { throw PortfolioIOError.invalid("Nur PP-XML-Version 70 wird unterstützt") }
    let base = client.value("baseCurrency") ?? "EUR"
    func nodes(_ container: String, _ tag: String) throws -> [XMLNodeModel] { try (client.child(container)?.all(tag) ?? []).compactMap { try graph.resolve($0) } }
    func id(_ n: XMLNodeModel) throws -> String { try required(n.identifier, "Objekt-ID") }
    func price(_ n: XMLNodeModel) throws -> Price { Price(date: try required(n.attributes["t"], "Kursdatum"), value: try scaled(n.attributes["v"], exponent: -8)) }
    let securityNodes = try nodes("securities", "security"), accountNodes = try nodes("accounts", "account"), portfolioNodes = try nodes("portfolios", "portfolio")
    let securityIDs = try securityNodes.map(id), accountIDs = try accountNodes.map(id), portfolioIDs = try portfolioNodes.map(id)
    let accountSet = Set(accountIDs), portfolioSet = Set(portfolioIDs), securitySet = Set(securityIDs)
    guard accountSet.count == accountIDs.count, portfolioSet.count == portfolioIDs.count,
          securitySet.count == securityIDs.count, securitySet.isDisjoint(with: accountSet),
          securitySet.isDisjoint(with: portfolioSet),
          allowingSharedAccountPortfolioIDs || accountSet.isDisjoint(with: portfolioSet) else {
        throw PortfolioIOError.invalid("Doppelte Objekt-ID im Portfolio-XML")
    }
    var result = PortfolioDocument(version: 70, baseCurrency: base, rawXml: xml)
    result.transactionMetadataVersion = 1
    result.securityAttributeDefinitions = try parseSecurityAttributeDefinitions(client)
    result.securities = try securityNodes.map { n in
        let properties = Dictionary(n.all("property").filter { $0.attributes["type"] == "FEED" }.compactMap { node in node.attributes["name"].map { ($0, node.text) } }, uniquingKeysWith: { _, latest in latest })
        let events = try n.child("events")?.children.filter { ["event", "dividendEvent"].contains($0.name) }.map { event in
            SecurityEvent(date: event.value("date") ?? "", type: event.value("type") ?? (event.name == "dividendEvent" ? "DIVIDEND_PAYMENT" : "NOTE"), details: event.value("details"), source: event.value("source"), paymentDate: event.value("paymentDate"), amount: try event.child("amount").map { try scaled($0.attributes["amount"], exponent: -2) }, currency: event.child("amount")?.attributes["currency"], sourcePath: event.path)
        }
        let latest = try graph.resolve(n.child("latest"))
        return Security(id: try id(n), name: n.value("name") ?? "", currency: n.value("currencyCode") ?? base, isin: n.value("isin"), wkn: n.value("wkn"), ticker: n.value("tickerSymbol"), calendar: n.value("calendar"), feed: n.value("feed"), feedUrl: n.value("feedURL"), note: n.value("note"), retired: n.value("isRetired") == "true", latestFeed: n.value("latestFeed"), latestFeedURL: n.value("latestFeedURL"), feedProperties: properties.isEmpty ? nil : properties, prices: try (n.child("prices")?.all("price") ?? []).map(price), latest: try latest.map(price), events: events?.isEmpty == true ? nil : events, sourcePath: n.path, typedAttributes: try parseSecurityAttributeValues(n, definitions: result.securityAttributeDefinitions), latestDetails: try parseLatestDetails(latest))
    }
    result.accounts = try accountNodes.map { n in Account(id: try id(n), name: n.value("name") ?? "", currency: n.value("currencyCode") ?? base, note: n.value("note"), retired: n.value("isRetired") == "true", sourcePath: n.path) }
    result.portfolios = try portfolioNodes.map { n in Portfolio(id: try id(n), name: n.value("name") ?? "", referenceAccountId: try graph.referencedID(n.child("referenceAccount")), note: n.value("note"), retired: n.value("isRetired") == "true", sourcePath: n.path) }
    var seen = Set<String>()
    for (ownerType, owners) in [("account", accountNodes), ("portfolio", portfolioNodes)] {
        for owner in owners {
            for entry in owner.child("transactions")?.all("\(ownerType)-transaction") ?? [] {
                guard let n = try graph.resolve(entry) else { continue }; let identifier = try id(n)
                guard seen.insert(identifier).inserted else { throw PortfolioIOError.invalid("Doppelte Buchungs-ID im Portfolio-XML: \(identifier)") }
                let units = try (n.child("units")?.all("unit") ?? []).map { u in
                    let a = u.child("amount"), f = u.child("forex")
                    return TransactionUnit(type: u.attributes["type"] ?? "", amount: try scaled(a?.attributes["amount"], exponent: -2), currency: a?.attributes["currency"] ?? n.value("currencyCode") ?? base, forexAmount: try f.map { try scaled($0.attributes["amount"], exponent: -2) }, forexCurrency: f?.attributes["currency"], exchangeRate: u.value("exchangeRate"))
                }
                result.transactions.append(Transaction(id: identifier, ownerType: ownerType, ownerId: try id(owner), type: n.value("type") ?? "", date: n.value("date") ?? "", amount: try scaled(n.value("amount"), exponent: -2), currency: n.value("currencyCode") ?? base, shares: try scaled(n.value("shares"), exponent: -8), securityId: try graph.referencedID(n.child("security")), note: n.value("note"), crossEntryId: try graph.resolve(n.child("crossEntry"))?.path, units: units, sourcePath: n.path, exDate: ownerType == "account" ? n.value("exDate") : nil))
            }
        }
    }
    func classification(_ n: XMLNodeModel) throws -> Classification {
        Classification(id: n.value("id") ?? n.path, name: n.value("name") ?? "", color: n.value("color"), weight: n.value("weight"), children: try (n.child("children")?.all("classification") ?? []).map(classification), assignments: try (n.child("assignments")?.all("assignment") ?? []).map { a in ClassificationAssignment(vehicleId: try required(graph.referencedID(a.child("investmentVehicle")), "Klassifikationsobjekt"), weight: a.value("weight") ?? "0", rank: a.value("rank").flatMap(Int.init)) })
    }
    result.taxonomies = try (client.child("taxonomies")?.all("taxonomy") ?? []).compactMap { n in guard let root = n.child("root") else { return nil }; return Taxonomy(id: n.value("id") ?? n.path, name: n.value("name") ?? "", root: try classification(root)) }
    result.watchlists = try (client.child("watchlists")?.all("watchlist") ?? []).map { n in Watchlist(id: n.value("uuid") ?? n.path, name: n.value("name") ?? "", securityIds: try (n.child("securities")?.all("security") ?? []).compactMap { try graph.referencedID($0) }) }
    func config(_ n: XMLNodeModel?) -> [String: String] {
        var values: [String: String] = [:]
        for entry in n?.all("entry") ?? [] { let pair = entry.all("string"); if pair.count == 2 { values[pair[0].text] = pair[1].text } }
        return values
    }
    let properties = config(client.child("properties")); result.properties = properties.isEmpty ? nil : properties
    result.plans = try (client.child("plans")?.all("investment-plan") ?? []).map { n in InvestmentPlan(id: n.path, name: n.value("name") ?? "", note: n.value("note"), securityId: try graph.referencedID(n.child("security")), portfolioId: try graph.referencedID(n.child("portfolio")), accountId: try graph.referencedID(n.child("account")), autoGenerate: n.value("autoGenerate") == "true", start: n.value("start") ?? "", interval: Int(n.value("interval") ?? "1") ?? 1, amount: try scaled(n.value("amount"), exponent: -2), fees: try scaled(n.value("fees"), exponent: -2), taxes: try scaled(n.value("taxes"), exponent: -2), type: n.value("type"), transactionIds: try (n.child("transactions")?.children ?? []).compactMap { try graph.referencedID($0) }, sourcePath: n.path) }
    result.dashboards = (client.child("dashboards")?.all("dashboard") ?? []).map { n in
        Dashboard(id: n.value("id") ?? n.path, name: n.attributes["name"] ?? "", configuration: config(n.child("configuration")), columns: (n.child("columns")?.all("column") ?? []).map { c in DashboardColumn(weight: Int(c.value("weight") ?? "1") ?? 1, widgets: (c.child("widgets")?.all("widget") ?? []).map { w in DashboardWidget(type: w.attributes["type"] ?? "", label: w.value("label"), configuration: config(w.child("configuration")), sourcePath: w.path) }, sourcePath: c.path) }, sourcePath: n.path)
    }
    parsePortfolioGroups(client, document: &result)
    parseChartProfiles(client, document: &result)
    return result
}
