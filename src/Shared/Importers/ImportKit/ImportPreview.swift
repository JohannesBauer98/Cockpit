import Foundation
import PortfolioCore

public struct ImportContext: Sendable {
    public var accountId: String
    public var portfolioId: String?
    public var baseCurrency: String
    public var existingSecurities: [Security]
    public var accountCurrency: String?
    public var currencyAccountIds: [String: String]
    public var pdfTransferAccount: Account?

    public init(accountId: String, portfolioId: String? = nil, baseCurrency: String = "EUR",
                existingSecurities: [Security] = [], accountCurrency: String? = nil,
                currencyAccountIds: [String: String] = [:], pdfTransferAccount: Account? = nil) {
        self.accountId = accountId
        self.portfolioId = portfolioId
        self.baseCurrency = baseCurrency
        self.existingSecurities = existingSecurities
        self.accountCurrency = accountCurrency
        self.currencyAccountIds = currencyAccountIds
        self.pdfTransferAccount = pdfTransferAccount
    }
}
public struct ImportSkippedItem: Codable, Sendable {
    public var reason: String
    public var date: String
    public var amount: String
    public var currency: String
    public var shares: String
    public var isin: String?
    public var sourceFileId: String?
    public var sourceFilename: String?
    public init(reason: String, date: String, amount: String, currency: String, shares: String, isin: String? = nil) {
        self.reason = reason; self.date = date; self.amount = amount; self.currency = currency; self.shares = shares; self.isin = isin
    }
}

public struct ImportPreview: Codable, Sendable {
    public var securities: [Security] = []
    public var transactions: [Transaction] = []
    public var warnings: [String] = []
    public var errors: [String] = []
    public var source: String
    public var skippedItems: [ImportSkippedItem]?
    /// Preview-only groups for separate ledger bookings that must be selected together.
    public var atomicBookingGroups: [[String]]?
    public var commerzbank: CommerzbankImportMetadata?
    public var comdirect: BankTaxReconciliationMetadata?
    public var targobank: TargobankImportMetadata?
    public var arkeaTaxBases: [String: String]?
    public init(source: String) { self.source = source }

    public func linkedBookingIds(including ids: Set<String>) -> Set<String> {
        var linked = ids
        let pairs = Dictionary(grouping: transactions.compactMap { tx in tx.crossEntryId.map { ($0, tx.id) } }, by: { $0.0 })
            .values.map { $0.map { $0.1 } }
        let groups = pairs + (atomicBookingGroups ?? [])
        var previousCount: Int
        repeat {
            previousCount = linked.count
            for group in groups where !linked.isDisjoint(with: group) { linked.formUnion(group) }
        } while linked.count != previousCount
        return linked
    }
}

package func regexMatches(_ text: String, _ pattern: String, options: NSRegularExpression.Options = []) -> [[String]] {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
    let source = text as NSString
    return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map { match in (0..<match.numberOfRanges).map { index in let range = match.range(at: index); return range.location == NSNotFound ? "" : source.substring(with: range) } }
}
package func regexFirst(_ text: String, _ pattern: String, options: NSRegularExpression.Options = []) -> [String]? { regexMatches(text, pattern, options: options).first }
package func importCurrency(_ value: String) throws -> String { let code = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(); guard regexFirst(code, "^[A-Z]{3}$") != nil else { throw PortfolioIOError.invalid("Ungültige Währung: \(value)") }; return code }
package func importNumber(_ value: String, locale: String = "auto", precision: Int = 8) throws -> String {
    var input = value.replacingOccurrences(of: "[\\s'\u{00a0}]", with: "", options: .regularExpression)
    if input.hasPrefix("("), input.hasSuffix(")") { input = "-" + input.dropFirst().dropLast() }
    let locale = locale == "auto" ? (input.contains(",") ? "de" : "en") : locale
    let pattern = locale == "de" ? "^[+-]?(?:[0-9]+|[0-9]{1,3}(?:\\.[0-9]{3})+)(?:,[0-9]+)?$" : "^[+-]?(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)(?:\\.[0-9]+)?$"
    guard regexFirst(input, pattern) != nil else { throw PortfolioIOError.invalid("Ungültige Zahl: \(value)") }
    input = locale == "de" ? input.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") : input.replacingOccurrences(of: ",", with: "")
    let canonical = try scaled(input, exponent: 0)
    guard (canonical.split(separator: ".").dropFirst().first?.count ?? 0) <= precision else { throw PortfolioIOError.invalid("Zu viele Nachkommastellen: \(value)") }
    return canonical
}
package func importDate(_ value: String) throws -> String {
    var input = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if let m = regexFirst(input, "^([0-9]{2})\\.([0-9]{2})\\.([0-9]{4})") { input = "\(m[3])-\(m[2])-\(m[1])" + input.dropFirst(m[0].count) }
    else if let m = regexFirst(input, "^([0-9]{4})([0-9]{2})([0-9]{2})") { input = "\(m[1])-\(m[2])-\(m[3])" + input.dropFirst(m[0].count) }
    input = input.replacingOccurrences(of: ";", with: "T").replacingOccurrences(of: ", ", with: "T")
    if input.count > 10, input[input.index(input.startIndex, offsetBy: 10)] == " " { input.replaceSubrange(input.index(input.startIndex, offsetBy: 10)...input.index(input.startIndex, offsetBy: 10), with: "T") }
    if let m = regexFirst(input, "T([0-9]{2})([0-9]{2})([0-9]{2})$") { input = String(input.prefix(10)) + "T\(m[1]):\(m[2]):\(m[3])" }
    if input.count == 10 { input += "T00:00:00" } else if input.count == 16 { input += ":00" }
    let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT: 0); formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"; formatter.isLenient = false
    guard let date = formatter.date(from: input), formatter.string(from: date) == input else { throw PortfolioIOError.invalid("Ungültiges Datum: \(value)") }
    return input
}
package func decimalValue(_ s: String) -> Decimal { Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")) ?? .nan }
package func decimalString(_ d: Decimal) -> String { NSDecimalNumber(decimal: d).stringValue }
package func rounded(_ d: Decimal, scale: Int = 2, mode: Decimal.RoundingMode = .plain) -> Decimal { var x = d, result = Decimal(); NSDecimalRound(&result, &x, scale, mode); return result }
package func absolute(_ s: String) -> String { decimalString(abs(decimalValue(s))) }
private func importTickerPrefix(_ value: String?) -> String? {
    value?.split(separator: ".", maxSplits: 1).first.map(String.init)
}

package struct ImportSecurityIndex: Sendable {
    private var byISIN: [String: [Security]] = [:]
    private var byTicker: [String: [Security]] = [:]
    private var byWKN: [String: [Security]] = [:]
    private var byName: [String: [Security]] = [:]

    package init(_ securities: [Security]) {
        for security in securities { register(security) }
    }

    package mutating func register(_ security: Security) {
        if let isin = security.isin, !isin.isEmpty { byISIN[isin, default: []].append(security) }
        if let ticker = importTickerPrefix(security.ticker), !ticker.isEmpty { byTicker[ticker, default: []].append(security) }
        if let wkn = security.wkn, !wkn.isEmpty { byWKN[wkn, default: []].append(security) }
        if !security.name.isEmpty { byName[security.name, default: []].append(security) }
    }

    fileprivate func resolve(name: String?, isin: String?, wkn: String?, ticker: String?, currency: String) throws -> Security? {
        var ambiguous = false
        for matches in [isin.flatMap { byISIN[$0] }, importTickerPrefix(ticker).flatMap { byTicker[$0] }, wkn.flatMap { byWKN[$0] }] {
            guard let matches else { continue }
            let active = matches.filter { $0.retired != true }, candidates = active.isEmpty ? matches : active
            if candidates.count == 1 { return candidates[0] }
            if candidates.count > 1 { ambiguous = true }
        }
        if ambiguous { throw PortfolioIOError.invalid("Wertpapierkennung ist mehreren vorhandenen Wertpapieren zugeordnet") }
        if let name, !name.isEmpty, let matches = byName[name], matches.count == 1, let found = matches.first {
            func differs(_ a: String?, _ b: String?) -> Bool {
                if let a, let b { return a.caseInsensitiveCompare(b) != .orderedSame }
                return false
            }
            if !differs(isin, found.isin) && !differs(wkn, found.wkn)
                && !differs(importTickerPrefix(ticker), importTickerPrefix(found.ticker))
                && found.currency == currency { return found }
        }
        return nil
    }
}

package func importSecurity(_ result: inout ImportPreview, _ context: ImportContext, name: String?, isin: String? = nil, wkn: String? = nil, ticker: String? = nil, currency: String) throws -> Security {
    var index = ImportSecurityIndex(context.existingSecurities + result.securities)
    return try importSecurity(&result, context, name: name, isin: isin, wkn: wkn, ticker: ticker, currency: currency, index: &index)
}

package func importSecurity(_ result: inout ImportPreview, _ context: ImportContext, name: String?, isin: String? = nil, wkn: String? = nil, ticker: String? = nil, currency: String, index: inout ImportSecurityIndex) throws -> Security {
    let isin = isin.flatMap { $0.isEmpty ? nil : $0.uppercased() }, ticker = ticker.flatMap { $0.isEmpty ? nil : $0 }
    if let isin, regexFirst(isin, "^[A-Z]{2}[A-Z0-9]{9}[0-9]$") == nil { throw PortfolioIOError.invalid("Ungültiges ISIN-Format") }
    if let wkn, regexFirst(wkn, "^[A-Z0-9]{6}$") == nil { throw PortfolioIOError.invalid("Ungültiges WKN-Format") }
    // PP SecurityCache tries each identifying attribute, even after an ISIN miss.
    // A unique active security takes precedence over retired duplicates.
    if let security = try index.resolve(name: name, isin: isin, wkn: wkn, ticker: ticker, currency: currency) { return security }
    guard !(name ?? "").isEmpty || isin != nil || wkn != nil || ticker != nil else { throw PortfolioIOError.invalid("Wertpapierkennung fehlt") }
    let security = Security(id: UUID().uuidString.lowercased(), name: (name?.isEmpty == false ? name : nil) ?? ticker ?? isin ?? wkn!, currency: try importCurrency(currency), isin: isin, wkn: wkn, ticker: ticker, feed: "MANUAL")
    result.securities.append(security); return security
}
package func appendImportTransaction(_ result: inout ImportPreview, _ context: ImportContext, type: String, date: String, amount: String, currency: String, shares: String = "0", securityID: String? = nil, resolvedSecurity: Security? = nil, resolvedSecurityIsAuthoritative: Bool = false, units: [TransactionUnit] = [], note: String? = nil) throws {
    let isDelivery = ["DELIVERY_INBOUND", "DELIVERY_OUTBOUND"].contains(type)
    guard isDelivery || !context.accountId.isEmpty else { throw PortfolioIOError.invalid("Zielkonto fehlt") }
    _ = try importNumber(amount, locale: "en", precision: 2)
    _ = try importNumber(shares, locale: "en", precision: 8)
    guard decimalValue(amount) >= 0 && decimalValue(shares) >= 0 else { throw PortfolioIOError.invalid("Betrag und Stückzahl müssen positiv sein") }
    for unit in units {
        _ = try importNumber(unit.amount, locale: "en", precision: 2)
        if let forex = unit.forexAmount { _ = try importNumber(forex, locale: "en", precision: 2) }
        if let rate = unit.exchangeRate {
            _ = try importNumber(rate, locale: "en", precision: 12)
            guard decimalValue(rate) > 0 else { throw PortfolioIOError.invalid("Wechselkurs muss positiv sein") }
        }
    }
    if !isDelivery, let target = context.accountCurrency, target != currency { throw PortfolioIOError.invalid("Kontowährung \(target) stimmt nicht mit \(currency) überein") }
    let isPortfolio = ["BUY", "SELL", "DELIVERY_INBOUND", "DELIVERY_OUTBOUND"].contains(type)
    if isPortfolio || type == "DIVIDENDS" {
        let security: Security?
        if resolvedSecurityIsAuthoritative {
            guard resolvedSecurity?.id == securityID else { throw PortfolioIOError.invalid("Wertpapierzuordnung ist inkonsistent") }
            security = resolvedSecurity
        } else {
            security = resolvedSecurity.flatMap { $0.id == securityID ? $0 : nil }
                ?? (context.existingSecurities + result.securities).first(where: { $0.id == securityID })
        }
        if let security, security.currency != currency {
            guard units.contains(where: { $0.type == "GROSS_VALUE" && $0.forexCurrency == security.currency && $0.forexAmount != nil && $0.exchangeRate != nil }) else { throw PortfolioIOError.invalid("Abweichende Wertpapierwährung benötigt einen belegten Bruttobetrag und Wechselkurs") }
        }
    }
    if isPortfolio && (context.portfolioId?.isEmpty != false || securityID == nil || decimalValue(shares) <= 0) { throw PortfolioIOError.invalid("Depotbuchung benötigt Depot, Wertpapier und positive Stückzahl") }
    var tx = Transaction(id: UUID().uuidString.lowercased(), ownerType: isPortfolio ? "portfolio" : "account", ownerId: isPortfolio ? context.portfolioId! : context.accountId, type: type, date: date, amount: amount, currency: currency, shares: shares, securityId: securityID, note: note, units: units)
    if ["BUY", "SELL"].contains(type) { tx.crossEntryId = UUID().uuidString.lowercased(); var account = tx; account.id = UUID().uuidString.lowercased(); account.ownerType = "account"; account.ownerId = context.accountId; account.shares = "0"; account.units = []; result.transactions += [tx, account] } else { result.transactions.append(tx) }
}
