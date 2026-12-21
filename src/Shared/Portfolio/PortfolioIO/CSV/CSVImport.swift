import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Financial row semantics ported from PP 0.90.0 CSVPortfolio/CSVAccountTransactionExtractor.
import Foundation
import PortfolioCore

public struct CSVMapping: Sendable {
    public var columns: [String: String]
    public var delimiter: Character?
    public var decimalSeparator: Character?
    public var transferTargets: CSVTransferTargets?
    public var accountTarget: Account?
    public var portfolioTarget: Portfolio?
    public var namedTargets: CSVNamedTargets?
    public init(columns: [String: String] = [:], delimiter: Character? = nil, decimalSeparator: Character? = nil, transferTargets: CSVTransferTargets? = nil, accountTarget: Account? = nil, portfolioTarget: Portfolio? = nil, namedTargets: CSVNamedTargets? = nil) { self.columns = columns; self.delimiter = delimiter; self.decimalSeparator = decimalSeparator; self.transferTargets = transferTargets; self.accountTarget = accountTarget; self.portfolioTarget = portfolioTarget; self.namedTargets = namedTargets }
}
private struct CSVReadLimits {
    let maximumUTF8Bytes: Int?
    let maximumRows: Int?
    let maximumColumns: Int?
    let maximumCellUTF8Bytes: Int?

    static let unrestricted = CSVReadLimits(
        maximumUTF8Bytes: nil, maximumRows: nil, maximumColumns: nil, maximumCellUTF8Bytes: nil)
    static let transactionImport = CSVReadLimits(
        maximumUTF8Bytes: 64 * 1_024 * 1_024,
        maximumRows: 10_001,
        maximumColumns: 256,
        maximumCellUTF8Bytes: 64 * 1_024)
}

private struct CSVRowReader {
    private let input: Substring
    private let delimiter: Character
    private let limits: CSVReadLimits
    private var index: Substring.Index
    private var row: [String] = []
    private var cell = ""
    private var cellUTF8Bytes = 0
    private var quoted = false
    private var afterQuote = false
    private var finished = false
    private var returnedRows = 0
    private var scannedCharacters = 0

    init(_ text: String, delimiter: Character, limits: CSVReadLimits) throws {
        if let maximum = limits.maximumUTF8Bytes, text.utf8.count > maximum {
            throw PortfolioIOError.invalid("CSV-Datei ist größer als 64 MiB")
        }
        let content = text.first == "\u{feff}" ? text.dropFirst() : text[...]
        input = content
        self.delimiter = delimiter
        self.limits = limits
        index = content.startIndex
    }

    mutating func next() throws -> [String]? {
        guard !finished else { return nil }
        while index < input.endIndex {
            let character = input[index]
            input.formIndex(after: &index)
            scannedCharacters += 1
            if scannedCharacters.isMultiple(of: 4_096), Task.isCancelled { throw CancellationError() }
            if quoted {
                if character == "\"" {
                    if index < input.endIndex, input[index] == "\"" {
                        try append("\"")
                        input.formIndex(after: &index)
                    } else {
                        quoted = false
                        afterQuote = true
                    }
                } else {
                    try append(character)
                }
                continue
            }
            if character == "\"" {
                guard cell.isEmpty && !afterQuote else {
                    throw PortfolioIOError.invalid("Unerwartetes CSV-Anführungszeichen")
                }
                quoted = true
                continue
            }
            if character == delimiter {
                try finishCell()
                afterQuote = false
                continue
            }
            if character == "\n" || character == "\r" || character == "\r\n" {
                if character == "\r", index < input.endIndex, input[index] == "\n" {
                    input.formIndex(after: &index)
                }
                try finishCell()
                afterQuote = false
                if let completed = try finishRow() { return completed }
                continue
            }
            guard !afterQuote || character.isWhitespace else {
                throw PortfolioIOError.invalid("Zeichen nach geschlossenem CSV-Feld")
            }
            if !afterQuote { try append(character) }
        }
        finished = true
        guard !quoted else { throw PortfolioIOError.invalid("Nicht geschlossenes CSV-Feld") }
        try finishCell()
        return try finishRow()
    }

    private mutating func append(_ character: Character) throws {
        cellUTF8Bytes += character.utf8.count
        if let maximum = limits.maximumCellUTF8Bytes, cellUTF8Bytes > maximum {
            throw PortfolioIOError.invalid("CSV-Feld ist größer als 64 KiB")
        }
        cell.append(character)
    }

    private mutating func finishCell() throws {
        if let maximum = limits.maximumColumns, row.count >= maximum {
            throw PortfolioIOError.invalid("CSV enthält mehr als 256 Spalten")
        }
        row.append(cell)
        cell = ""
        cellUTF8Bytes = 0
    }

    private mutating func finishRow() throws -> [String]? {
        let completed = row
        row = []
        guard completed.contains(where: { !$0.isEmpty }) else { return nil }
        returnedRows += 1
        if let maximum = limits.maximumRows, returnedRows > maximum {
            throw PortfolioIOError.invalid("CSV enthält mehr als 10.000 Buchungszeilen")
        }
        return completed
    }
}

public func readCSV(_ text: String, delimiter: Character) throws -> [[String]] {
    var reader = try CSVRowReader(text, delimiter: delimiter, limits: .unrestricted)
    var rows: [[String]] = []
    while let row = try reader.next() { rows.append(row) }
    return rows
}
public func parseCSV(_ text: String, context: ImportContext, mapping: CSVMapping = CSVMapping()) -> ImportPreview {
    var result = ImportPreview(source: "CSV")
    do {
        let first = text.prefix { $0 != "\n" && $0 != "\r" && $0 != "\r\n" }
        let delimiter = mapping.delimiter ?? (first.contains(";") ? ";" : first.contains("\t") ? "\t" : ",")
        var inspection = try CSVRowReader(text, delimiter: delimiter, limits: .transactionImport)
        guard let headerRow = try inspection.next() else { throw PortfolioIOError.invalid("CSV enthält keine Buchungen") }
        let headers = headerRow.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard Set(headers).count == headers.count else { throw PortfolioIOError.invalid("Doppelte Spaltenüberschrift") }
        var columns = ["date": "Datum", "type": "Typ", "owner": "Konto/Depot", "security": "Wertpapier", "isin": "ISIN", "ticker": "Ticker", "amount": "Betrag", "currency": "Währung", "shares": "Stück", "note": "Notiz", "fee": "Gebühren", "tax": "Steuern", "gross": "Bruttobetrag", "currencyGross": "Bruttowährung", "exchangeRate": "Wechselkurs", "account": "Konto", "account2nd": "Gegenkonto", "portfolio": "Depot", "portfolio2nd": "Gegendepot"].merging(mapping.columns) { _, new in new }
        let fxLabels = [("gross", ["Bruttobetrag"]), ("currencyGross", ["Bruttowährung", "Währung Bruttobetrag"]), ("exchangeRate", ["Wechselkurs"])]
        let targetLabels = [("account", ["Konto", "Cash Account"]), ("account2nd", ["Gegenkonto", "Offset Account"]), ("portfolio", ["Depot", "Securities Account"]), ("portfolio2nd", ["Gegendepot", "Offset securities account"])]
        for (field, labels) in fxLabels + targetLabels where (mapping.columns[field] == nil || mapping.columns[field] == labels.first) && !headers.contains(columns[field]!) {
            let available = labels.filter { headers.contains($0) }
            if available.count == 1 { columns[field] = available[0] }
        }
        for field in ["date", "type", "amount"] { guard headers.contains(columns[field]!) else { throw PortfolioIOError.invalid("Pflichtspalte fehlt: \(columns[field]!)") } }
        func get(_ row: [String], _ key: String) -> String { guard let column = columns[key], let index = headers.firstIndex(of: column), row.indices.contains(index) else { return "" }; return row[index] }
        var dataRowCount = 0
        var ownerName: String?
        while let row = try inspection.next() {
            dataRowCount += 1
            if mapping.namedTargets == nil {
                let owner = get(row, "owner")
                if let ownerName, !owner.isEmpty, owner != ownerName {
                    throw PortfolioIOError.invalid("CSV enthält mehrere Konten/Depots. Vor dem Import nach Ziel trennen, um doppelte Gegenbuchungen zu vermeiden.")
                }
                if ownerName == nil, !owner.isEmpty { ownerName = owner }
            }
        }
        guard dataRowCount > 0 else { throw PortfolioIOError.invalid("CSV enthält keine Buchungen") }
        if mapping.namedTargets == nil, ownerName != nil { result.warnings.append("Kontoname wird dem ausgewählten Zielkonto/Depot zugeordnet.") }
        let aliases = ["KAUF": "BUY", "VERKAUF": "SELL", "EINZAHLUNG": "DEPOSIT", "AUSZAHLUNG": "REMOVAL", "ENTNAHME": "REMOVAL", "DIVIDENDE": "DIVIDENDS", "DIVIDENDEN": "DIVIDENDS", "ZINSEN": "INTEREST", "GEBÜHREN": "FEES", "STEUERN": "TAXES", "STEUERERSTATTUNG": "TAX_REFUND", "EINLIEFERUNG": "DELIVERY_INBOUND", "AUSLIEFERUNG": "DELIVERY_OUTBOUND"]
        let supported: Set<String> = ["BUY", "SELL", "DEPOSIT", "REMOVAL", "DIVIDENDS", "INTEREST", "INTEREST_CHARGE", "FEES", "FEES_REFUND", "TAXES", "TAX_REFUND", "DELIVERY_INBOUND", "DELIVERY_OUTBOUND", "TRANSFER_IN", "TRANSFER_OUT"]
        var rows = try CSVRowReader(text, delimiter: delimiter, limits: .transactionImport)
        _ = try rows.next()
        var securityIndex = ImportSecurityIndex(context.existingSecurities)
        var index = 0
        while let row = try rows.next() {
            defer { index += 1 }
            let securityCount = result.securities.count
            let transactionCount = result.transactions.count
            let warningCount = result.warnings.count
            do {
                guard row.count == headers.count else { throw PortfolioIOError.invalid("Falsche Spaltenanzahl") }
                let rawType = get(row, "type").trimmingCharacters(in: .whitespaces).uppercased(), type = aliases[rawType] ?? rawType
                guard supported.contains(type) else { throw PortfolioIOError.invalid("Nicht unterstützter Buchungstyp: \(rawType)") }
                let routing = try mapping.namedTargets?.route(type: type, context: context,
                    account: get(row, "account"), offsetAccount: get(row, "account2nd"),
                    portfolio: get(row, "portfolio"), offsetPortfolio: get(row, "portfolio2nd"))
                let context = routing?.context ?? context
                let transferTargets = routing == nil ? mapping.transferTargets : routing?.transfer
                let accountTarget = routing == nil ? mapping.accountTarget : routing?.account
                let portfolioTarget = routing == nil ? mapping.portfolioTarget : routing?.portfolio
                let code = try importCurrency(get(row, "currency").isEmpty ? context.baseCurrency : get(row, "currency")), locale = mapping.decimalSeparator == "," ? "de" : mapping.decimalSeparator == "." ? "en" : "auto"
                let amount = try absolute(importNumber(get(row, "amount"), locale: locale, precision: 2)), shares = try absolute(importNumber(get(row, "shares").isEmpty ? "0" : get(row, "shares"), locale: locale)), date = try importDate(get(row, "date"))
                var units: [TransactionUnit] = []
                for (field, type) in [("fee", "FEE"), ("tax", "TAX")] where !get(row, field).isEmpty { let amount = try absolute(importNumber(get(row, field), locale: locale, precision: 2)); if amount != "0" { units.append(TransactionUnit(type: type, amount: amount, currency: code)) } }
                for (field, labels) in fxLabels {
                    for label in labels {
                    if let index = headers.firstIndex(of: label), columns[field] != label,
                       !row[index].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        throw PortfolioIOError.invalid("Gefüllte bekannte FX-Spalte ist nicht zugeordnet: \(label)")
                    }
                    }
                }
                for (field, labels) in targetLabels {
                    for label in labels {
                        if let index = headers.firstIndex(of: label), columns[field] != label,
                           !row[index].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            throw PortfolioIOError.invalid("Gefüllte bekannte Zielspalte ist nicht zugeordnet: \(label)")
                        }
                    }
                }
                if ["TRANSFER_IN", "TRANSFER_OUT"].contains(type) {
                    if case let .accounts(primary, _) = transferTargets,
                       let selected = accountTarget, selected.id != primary.id {
                        throw PortfolioIOError.invalid("Ausgewähltes Konto widerspricht dem primären Übertragskonto")
                    }
                    if case let .portfolios(primary, _) = transferTargets,
                       let selected = portfolioTarget, selected.id != primary.id {
                        throw PortfolioIOError.invalid("Ausgewähltes Depot widerspricht dem primären Übertragsdepot")
                    }
                    try appendCSVTransfer(&result, context: context, securityIndex: &securityIndex, targets: transferTargets, type: type, date: date, amount: amount, currency: code, shares: shares,
                        name: get(row, "security"), isin: get(row, "isin"), ticker: get(row, "ticker"), note: get(row, "note"), hasCostFields: !get(row, "fee").isEmpty || !get(row, "tax").isEmpty,
                        gross: get(row, "gross"), grossCurrency: get(row, "currencyGross"), exchangeRate: get(row, "exchangeRate"), locale: locale, ownerName: get(row, "owner"),
                        primaryAccountName: get(row, "account"), secondaryAccountName: get(row, "account2nd"), primaryPortfolioName: get(row, "portfolio"), secondaryPortfolioName: get(row, "portfolio2nd"))
                    for security in result.securities[securityCount...] { securityIndex.register(security) }
                    continue
                }
                let isPortfolio = ["BUY", "SELL", "DELIVERY_INBOUND", "DELIVERY_OUTBOUND"].contains(type)
                let selectedAccount: Account? = accountTarget ?? {
                    if case let .accounts(primary, _) = transferTargets { return primary }
                    return nil
                }()
                let selectedPortfolio: Portfolio? = portfolioTarget ?? {
                    if case let .portfolios(primary, _) = transferTargets { return primary }
                    return nil
                }()
                if let account = selectedAccount, account.id != context.accountId || account.id.isEmpty {
                    throw PortfolioIOError.invalid("Ausgewähltes Konto stimmt nicht mit dem Importziel überein")
                }
                if let portfolio = selectedPortfolio, portfolio.id != context.portfolioId || portfolio.id.isEmpty {
                    throw PortfolioIOError.invalid("Ausgewähltes Depot stimmt nicht mit dem Importziel überein")
                }
                func validateTarget(_ value: String, expected: String?, field: String) throws {
                    let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    guard let expected, name == expected else { throw PortfolioIOError.invalid("CSV-\(field) stimmt nicht mit dem ausgewählten Ziel überein") }
                }
                if case let .accounts(primary, secondary) = transferTargets,
                   primary.id != secondary.id, primary.name == secondary.name,
                   !get(row, "account").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    throw PortfolioIOError.invalid("CSV-Kontoname ist bei gleichnamigen ausgewählten Konten mehrdeutig")
                }
                if case let .portfolios(primary, secondary) = transferTargets,
                   primary.id != secondary.id, primary.name == secondary.name,
                   !get(row, "portfolio").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    throw PortfolioIOError.invalid("CSV-Depotname ist bei gleichnamigen ausgewählten Depots mehrdeutig")
                }
                try validateTarget(get(row, "account"), expected: selectedAccount?.name, field: "Konto")
                try validateTarget(get(row, "portfolio"), expected: selectedPortfolio?.name, field: "Depot")
                if !get(row, "account2nd").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !get(row, "portfolio2nd").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    throw PortfolioIOError.invalid("Gegenkonto oder Gegendepot ist für diese Buchung nicht zugeordnet")
                }
                if let selectedName = isPortfolio ? selectedPortfolio?.name : selectedAccount?.name {
                    try validateTarget(get(row, "owner"), expected: selectedName, field: "Zielname")
                }
                let hasFXFields = ["gross", "currencyGross", "exchangeRate"].contains { !get(row, $0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                if hasFXFields {
                    let rawCurrency = get(row, "currency").isEmpty ? context.baseCurrency : get(row, "currency").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard csvFXCurrencies.contains(rawCurrency) else { throw PortfolioIOError.invalid("CSV-FX benötigt einen gültigen PP-Buchungswährungscode in Großschreibung") }
                }
                if !isPortfolio {
                    let retained: Set<String> = type == "DIVIDENDS" ? ["TAX", "FEE"] : type == "INTEREST" ? ["TAX"] : []
                    let ignored = units.filter { !retained.contains($0.type) }
                    if !ignored.isEmpty { result.warnings.append("Zeile \(index + 2): PP übernimmt bei \(type) die gefüllten Kostenfelder \(ignored.map(\.type).joined(separator: ", ")) nicht; sie sind nicht als Einheiten enthalten.") }
                    units = units.filter { retained.contains($0.type) }.sorted { $0.type == "TAX" && $1.type != "TAX" }
                }
                let gross = get(row, "gross"), grossCurrency = get(row, "currencyGross"), exchangeRate = get(row, "exchangeRate")
                let rateOnly = gross.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && grossCurrency.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !exchangeRate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                var fx = rateOnly ? nil : try csvExplicitFXUnit(type: type, currency: code, amount: amount, units: units,
                    gross: gross, grossCurrency: grossCurrency, exchangeRate: exchangeRate, locale: locale)
                let name = get(row, "security"), isin = get(row, "isin"), ticker = get(row, "ticker")
                let retainsSecurity = isPortfolio || ["DIVIDENDS", "TAXES", "TAX_REFUND", "FEES", "FEES_REFUND"].contains(type)
                let hasSecurity = !name.isEmpty || !isin.isEmpty || !ticker.isEmpty
                if !retainsSecurity && hasSecurity { result.warnings.append("Zeile \(index + 2): PP verknüpft bei \(type) kein Wertpapier; Kennungen werden nicht übernommen.") }
                let security = !retainsSecurity || !hasSecurity ? nil : try importSecurity(&result, context, name: name, isin: isin, ticker: ticker, currency: isPortfolio ? (fx?.forexCurrency ?? code) : code, index: &securityIndex)
                if rateOnly {
                    fx = try csvRateOnlyUnit(type: type, currency: code, amount: amount, units: units,
                        securityCurrency: security?.currency, exchangeRate: exchangeRate, locale: locale)
                }
                if let fx {
                    if isPortfolio && !rateOnly { units.insert(fx, at: 0) } else { units.append(fx) }
                    guard security?.currency == fx.forexCurrency else { throw PortfolioIOError.invalid("CSV-FX: Wertpapierwährung muss zur Bruttowährung passen; bei Kontobuchungen muss das Fremdwährungswertpapier bereits vorhanden sein") }
                } else if hasFXFields, security?.currency != code {
                    throw PortfolioIOError.invalid("CSV: vorhandenes Wertpapier widerspricht der angegebenen Bruttowährung")
                }
                try appendImportTransaction(&result, context, type: type, date: date, amount: amount, currency: code, shares: isPortfolio || type == "DIVIDENDS" ? shares : "0", securityID: security?.id, resolvedSecurity: security, resolvedSecurityIsAuthoritative: true, units: units, note: get(row, "note").isEmpty ? nil : get(row, "note"))
                for security in result.securities[securityCount...] { securityIndex.register(security) }
            } catch {
                result.securities.removeLast(result.securities.count - securityCount)
                result.transactions.removeLast(result.transactions.count - transactionCount)
                result.warnings.removeLast(result.warnings.count - warningCount)
                result.errors.append("Zeile \(index + 2): \(error.localizedDescription)")
            }
        }
    } catch is CancellationError {
        result = ImportPreview(source: "CSV")
        result.errors.append("CSV-Import wurde abgebrochen")
    } catch { result.errors.append(error.localizedDescription) }
    return result
}

public func exportCSV(_ document: PortfolioDocument) -> String {
    func quoted(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
    func spreadsheetText(_ text: String) -> String {
        let formulaMarkers = CharacterSet(charactersIn: "=+-@")
        guard let first = text.unicodeScalars.first else { return text }
        // A leading apostrophe is the spreadsheet literal-text marker; retain the original text after it.
        if formulaMarkers.contains(first) || first.properties.generalCategory == .control { return "'" + text }
        let firstVisible = text.unicodeScalars.first {
            !CharacterSet.whitespacesAndNewlines.contains($0)
                && $0.properties.generalCategory != .control
                && $0.properties.generalCategory != .format
        }
        return firstVisible.map { formulaMarkers.contains($0) } == true ? "'" + text : text
    }
    let rows = [["Datum", "Typ", "Konto/Depot", "Wertpapier", "Betrag", "Währung", "Stück", "Notiz"]] + document.transactions.map { tx in
        [
            tx.date,
            tx.type,
            spreadsheetText(document.accounts.first { $0.id == tx.ownerId }?.name ?? document.portfolios.first { $0.id == tx.ownerId }?.name ?? tx.ownerId),
            spreadsheetText(document.securities.first { $0.id == tx.securityId }?.name ?? ""),
            tx.amount,
            tx.currency,
            tx.shares,
            spreadsheetText(tx.note ?? ""),
        ]
    }
    return "\u{feff}" + rows.map { $0.map(quoted).joined(separator: ";") }.joined(separator: "\r\n")
}
