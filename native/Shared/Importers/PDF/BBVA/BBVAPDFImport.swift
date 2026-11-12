import ImportKit
import Foundation
import PortfolioCore

let bbvaNumber = #"(?:[0-9]+|[0-9]{1,3}(?:\.[0-9]{3})+)(?:,[0-9]+)?"#
let bbvaISIN = #"[A-Z]{2}[A-Z0-9]{9}[0-9]"#
private let bbvaSource = "Banco Bilbao Vizcaya Argentaria"
private let bbvaFundHeader = #"^CARTA DE AVISO POR OPERACIONES DE FONDOS (SUSCRIPCIÓN|REEMBOLSO) EN EFECTIVO$"#
private let bbvaTradeHeader = #"^Te facilitamos el detalle de la operación (VENTA|COMPRA) DE VALORES que hemos liquidado en tu cuenta\.$"#

struct BBVALines {
    let rows: [String]

    func one(_ pattern: String) throws -> [String] {
        guard let row = try optional(pattern) else { throw bbvaError("Ein erforderliches Abrechnungsfeld fehlt.") }
        return row
    }

    func optional(_ pattern: String) throws -> [String]? {
        let matches = rows.compactMap { regexFirst($0, pattern) }
        guard matches.count <= 1 else { throw bbvaError("Ein Abrechnungsfeld ist mehrfach vorhanden.") }
        return matches.first
    }
}

func isBBVADocument(_ raw: String) -> Bool {
    if raw.contains("BANCO BILBAO VIZCAYA ARGENTARIA") && raw.contains("DATOS DE LA OPERACIÓN") { return true }
    if raw.contains("CARTA DE AVISO POR OPERACIONES DE FONDOS") && raw.contains("CODIGO CUENTA VALOR: NOMBRE DEL FONDO") { return true }
    if raw.contains("ABONO DE DIVIDENDOS") && raw.contains("CODIGO CUENTA VALOR VALOR (") && raw.contains("IMPORTE EFECTIVO") { return true }
    return raw.contains("CARTA DE CARGO POR OPERACIONES VALORES") && raw.contains("ADMINISTRACION DE DEPOSITOS")
        && raw.contains("utilizado por BBVA")
}

func parseBBVAPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var preview = ImportPreview(source: bbvaSource)
    let lines = BBVALines(rows: raw.split(whereSeparator: \.isNewline).map {
        $0.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }.filter { !$0.isEmpty })
    do {
        let trade = try lines.optional(bbvaTradeHeader)
        let fund = try lines.optional(bbvaFundHeader)
        let income = lines.rows.contains("ABONO DE DIVIDENDOS")
        let custody = lines.rows.contains("ADMINISTRACION DE DEPOSITOS")
        guard [trade != nil, fund != nil, income, custody].filter({ $0 }).count == 1 else {
            throw bbvaError("Abrechnungsart oder Anzahl der Dokumente ist nicht eindeutig.")
        }
        if let trade {
            try appendBBVATrade(lines, isBuy: trade[1] == "COMPRA", context: context, preview: &preview)
        } else if let fund {
            try appendBBVAFund(lines, instruction: fund[1], context: context, preview: &preview)
        } else if income {
            try appendBBVAIncome(lines, context: context, preview: &preview)
        } else {
            try appendBBVACustody(lines, context: context, preview: &preview)
        }
        return preview
    } catch {
        var rejected = ImportPreview(source: bbvaSource)
        rejected.errors = [error.localizedDescription]
        return rejected
    }
}

private func appendBBVAFund(_ lines: BBVALines, instruction: String,
                           context: ImportContext, preview: inout ImportPreview) throws {
    let isin = try lines.one("^CODIGO CUENTA VALOR: NOMBRE DEL FONDO (" + bbvaISIN + ") NUMERO PARTICIPACIONES CAMBIO DIVISA$")[1]
    let position = try lines.one(#"^[0-9]+ [0-9]+ [0-9]+ [0-9]+ (.+) ("# + bbvaNumber + ") ([A-Z]{3})/([A-Z]{3})$")
    let execution = try lines.one(#"^([0-9]{2})-([0-9]{2})-([0-9]{4})$"#)
    let row = try lines.one("^" + instruction + " EFECTIVO ([A-Z]{3}) (" + bbvaNumber + ") (" + bbvaNumber + ")$")
    let total = try lines.one("^IMPORTE TOTAL ([A-Z]{3}) (" + bbvaNumber + ")$")
    let shares = try bbvaValue(position[2], precision: 8)
    let price = try bbvaValue(row[2], precision: 8)
    let amount = try bbvaValue(row[3])
    guard position[3] == row[1], position[4] == row[1], row[1] == total[1],
          try amount == bbvaValue(total[2]), shares > 0, price > 0, amount > 0,
          rounded(shares * price) == amount else { throw bbvaError("Fondsanteile und Abrechnungsbetrag stimmen nicht überein.") }
    let security = try contractSecurity(position[1], isin: isin, currency: row[1], context: context, result: &preview)
    try appendImportTransaction(&preview, context, type: instruction == "SUSCRIPCIÓN" ? "BUY" : "SELL",
        date: importDate("\(execution[3])-\(execution[2])-\(execution[1])"), amount: decimalString(amount),
        currency: row[1], shares: decimalString(shares), securityID: security.id)
}

private func appendBBVATrade(_ lines: BBVALines, isBuy: Bool,
                            context: ImportContext, preview: inout ImportPreview) throws {
    let name = try lines.one("^Valor (.+)$")[1]
    let isin = try lines.one("^ISIN Valor (" + bbvaISIN + ")$")[1]
    let shares = try bbvaValue(lines.one("^Nº de valores (" + bbvaNumber + ")$")[1], precision: 8)
    let time = try lines.one(#"^Hora ejecución ([0-9]{2}\.[0-9]{2}\.[0-9]{2})$"#)[1].replacingOccurrences(of: ".", with: ":")
    let date = try bbvaDate(lines.one(#"^Fecha ejecución ([0-9]{2}/[0-9]{2}/[0-9]{4})$"#)[1], time: time)
    let quote = try lines.one("^Cambio divisa (" + bbvaNumber + ") ([A-Z]{3})/([A-Z]{3})$")
    let fx = try BBVAConversion(quote[1], foreign: quote[2], local: quote[3])
    let details = try lines.one("^S/títulos ([A-Z]{3}) (" + bbvaNumber + ") (" + bbvaNumber + ") (-?" + bbvaNumber + ")$")
    let converted = try lines.one("^IMPORTE EFECTIVO ([A-Z]{3}) (" + bbvaNumber + ") (" + bbvaNumber + ") (" + bbvaNumber + ")$")
    let total = try lines.one("^IMPORTE TOTAL ([A-Z]{3}) (-?" + bbvaNumber + ")$")
    let totalFees = try lines.one("^IMPORTE TOTAL GASTOS ([A-Z]{3}) (" + bbvaNumber + ")$")
    let price = try bbvaValue(details[3], precision: 8)
    let forex = abs(try bbvaValue(details[4]))
    let gross = try bbvaValue(converted[4])
    let amount = abs(try bbvaValue(total[2]))
    let printedRate = try bbvaValue(converted[3], precision: 8)
    guard details[1] == fx.foreign, converted[1] == fx.local, total[1] == fx.local, totalFees[1] == fx.local,
          try shares == bbvaValue(details[2], precision: 8), try forex == bbvaValue(converted[2]),
          shares > 0, price > 0, amount > 0, rounded(shares * price) == forex,
          rounded(forex * printedRate) == gross, fx.convert(forex) == gross else {
        throw bbvaError("Handel und Fremdwährungsabrechnung stimmen nicht überein.")
    }
    let feeColumns = [
        #"^BOLSA \(comisión fija\) ([A-Z]{3}) \S+ (-?\S+)$"#,
        #"^SUBTOTAL EN ORIGEN\) ([A-Z]{3}) (-?\S+)$"#,
        #"^CANALIZADOR S/importe ([A-Z]{3}) \S+ \S+% (-?\S+)$"#,
        #"^(?:COMISION BANCARIA )?Mínimo ([A-Z]{3}) (-?\S+)$"#,
        #"^COMUNICACION ([A-Z]{3}) (-?\S+)$"#,
    ]
    let fees = try feeColumns.compactMap { pattern -> Decimal? in
        guard let row = try lines.optional(pattern) else { return nil }
        let fee = try bbvaValue(row[2])
        guard row[1] == fx.local, isBuy ? fee >= 0 : fee <= 0 else {
            throw bbvaError("Gebührenwährung oder Vorzeichen widerspricht dem Handel.")
        }
        return abs(fee)
    }
    let sum = fees.reduce(0, +)
    guard try sum == bbvaValue(totalFees[2]), amount == gross + (isBuy ? sum : -sum) else {
        throw bbvaError("Ausgewiesene Kosten und Nettobetrag widersprechen dem Bruttobetrag.")
    }
    let security = try bbvaSecurity(name, isin: isin, fx: fx, context: context, preview: &preview)
    let feeUnits = fees.map { TransactionUnit(type: "FEE", amount: decimalString($0), currency: fx.local) }
    let grossUnits = security.currency == fx.foreign ? [fx.unit("GROSS_VALUE", local: gross, foreign: forex)] : []
    try appendImportTransaction(&preview, context, type: isBuy ? "BUY" : "SELL", date: date,
        amount: decimalString(amount), currency: fx.local, shares: decimalString(shares),
        securityID: security.id, units: isBuy ? feeUnits + grossUnits : grossUnits + feeUnits)
}

struct BBVAConversion {
    let foreign: String
    let local: String
    let quote: Decimal
    let rate: Decimal

    init(_ quote: String, foreign: String, local: String) throws {
        let value = try bbvaValue(quote, precision: 8)
        guard value > 0, foreign != local else { throw bbvaError("Wechselkurs und Währungen sind nicht eindeutig.") }
        self.foreign = foreign
        self.local = local
        self.quote = value
        self.rate = rounded(1 / value, scale: 10)
    }

    func convert(_ foreignAmount: Decimal) -> Decimal { rounded(foreignAmount * rate) }

    func unit(_ type: String, local amount: Decimal, foreign forex: Decimal) -> TransactionUnit {
        TransactionUnit(type: type, amount: decimalString(amount), currency: local, forexAmount: decimalString(forex),
                        forexCurrency: foreign, exchangeRate: decimalString(rate))
    }
}

func bbvaSecurity(_ name: String, isin: String?, fx: BBVAConversion,
                  context: ImportContext, preview: inout ImportPreview) throws -> Security {
    let candidates = (context.existingSecurities + preview.securities).filter {
        isin == nil ? $0.name == name : $0.isin == isin
    }
    let active = candidates.filter { $0.retired != true }
    let matches = active.isEmpty ? candidates : active
    guard matches.count <= 1 else { throw bbvaError("Das Wertpapier ist mehrdeutig.") }
    if let security = matches.first {
        guard [fx.foreign, fx.local].contains(security.currency) else {
            throw bbvaError("Die vorhandene Wertpapierwährung passt nicht zur Abrechnung.")
        }
        return security
    }
    return try importSecurity(&preview, context, name: name, isin: isin, currency: fx.foreign)
}

func bbvaValue(_ raw: String, precision: Int = 2) throws -> Decimal {
    decimalValue(try importNumber(raw, locale: "de", precision: precision))
}

func bbvaDate(_ raw: String, time: String = "00:00:00") throws -> String {
    let parts = raw.split(separator: "/")
    let year = parts[2].count == 2 ? "20" + parts[2] : String(parts[2])
    return try importDate("\(year)-\(parts[1])-\(parts[0])T\(time)")
}

func bbvaError(_ message: String) -> PortfolioIOError { .invalid("\(bbvaSource): \(message)") }
