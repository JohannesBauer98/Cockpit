import ImportKit
import Foundation
import PortfolioCore

private let cetesSource = "Cetesdirecto"
private let cetesMoney = #"-?(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)(?:\.[0-9]{1,2})?"#
private let cetesDay = #"[0-9]{2}/[0-9]{2}/[0-9]{2}"#

private struct CetesMovement {
    let folio: String
    let type: String
    let date: String
    let settlement: String
    let name: String
    let shares: String
    let debit: Decimal
    let credit: Decimal
    let balance: Decimal
    var note: String?
}

func isCetesDirectoDocument(_ raw: String) -> Bool {
    raw.contains("contacto@cetesdirecto.com") && raw.contains("Movimientos del período")
}

func parseCetesDirectoPDF(_ raw: String, context: ImportContext) -> ImportPreview {
    var preview = ImportPreview(source: cetesSource)
    let lines = raw.split(whereSeparator: \.isNewline).map {
        $0.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }.filter { !$0.isEmpty }
    do {
        let starts = lines.indices.filter { lines[$0].hasPrefix("Saldo inicial ") }
        let ends = lines.indices.filter { lines[$0].hasPrefix("Saldo final ") }
        guard lines.contains(where: { $0.contains("Moneda: PESOS") }), starts.count == 1, ends.count == 1,
              lines[..<starts[0]].contains("Movimientos del período"), starts[0] + 1 < ends[0] else {
            throw cetesError("Die MXN-Umsatztabelle und ihre Salden sind nicht eindeutig.")
        }
        let start = try cetesValue(String(lines[starts[0]].dropFirst("Saldo inicial ".count)))
        let end = try cetesValue(String(lines[ends[0]].dropFirst("Saldo final ".count)))
        var balance = start
        var movements: [CetesMovement] = []
        for line in lines[(starts[0] + 1)..<ends[0]] {
            let movement = try cetesMovement(line)
            guard movement.date <= movement.settlement,
                  balance + movement.credit - movement.debit == movement.balance else {
                throw cetesError("Bewegung und laufender Saldo stimmen nicht überein.")
            }
            balance = movement.balance
            movements.append(movement)
        }
        guard balance == end else { throw cetesError("Der Endsaldo stimmt nicht überein.") }

        var folios: Set<String> = []
        var index = 0
        while index < movements.count {
            let row = movements[index]
            guard row.type != "ISR", folios.insert(row.folio).inserted else {
                throw cetesError("Steuereinbehalt oder Buchungsreferenz ist nicht eindeutig zugeordnet.")
            }
            var tax: Decimal = 0
            if row.type == "AMORTIZACION", index + 1 < movements.count {
                let next = movements[index + 1]
                if next.type == "ISR", next.folio == row.folio, next.date == row.date,
                   next.settlement == row.settlement, next.name == row.name {
                    tax = next.debit
                    index += 1
                }
            }
            let isSale = row.type == "AMORTIZACION"
            let amount = isSale ? row.credit - tax : row.debit
            guard amount > 0 else { throw cetesError("Der Abrechnungsbetrag ist nicht positiv.") }
            let matches = (context.existingSecurities + preview.securities).filter {
                $0.name == row.name && $0.currency == "MXN"
            }
            let active = matches.filter { $0.retired != true }
            let candidates = active.isEmpty ? matches : active
            guard candidates.count <= 1 else { throw cetesError("Die Emittentenserie ist mehreren Wertpapieren zugeordnet.") }
            let security: Security
            if let existing = candidates.first {
                security = existing
            } else {
                security = Security(id: UUID().uuidString.lowercased(), name: row.name, currency: "MXN", feed: "MANUAL")
                preview.securities.append(security)
            }
            let units = tax == 0 ? [] : [TransactionUnit(type: "TAX", amount: decimalString(tax), currency: "MXN")]
            try appendImportTransaction(&preview, context, type: isSale ? "SELL" : "BUY",
                date: row.type == "COMPSI" ? row.settlement : row.date, amount: decimalString(amount),
                currency: "MXN", shares: row.shares, securityID: security.id, units: units, note: row.note)
            index += 1
        }
        return preview
    } catch {
        var rejected = ImportPreview(source: cetesSource)
        rejected.errors = [error.localizedDescription]
        return rejected
    }
}

private func cetesMovement(_ line: String) throws -> CetesMovement {
    let prefix = "^(" + cetesDay + ") (" + cetesDay
        + #") ([A-Z]{3}[0-9]{9})\s*(COMPRA|COMPSI|AMORTIZACION|ISR) ([A-Z]+) ([A-Z0-9]+) (.+)$"#
    guard let row = regexFirst(line, prefix) else { throw cetesError("Unbekannte Zeile in der Umsatztabelle.") }
    let fields = row[7].split(separator: " ").map(String.init)
    let date = try cetesDate(row[1])
    let settlement = try cetesDate(row[2])
    let name = row[5] + " (" + row[6] + ")"
    switch row[4] {
    case "COMPRA", "COMPSI":
        guard fields.count == 7, let term = Int(fields[2]), term >= 0,
              try cetesValue(fields[3]) >= 0, try cetesValue(fields[5]) == 0 else {
            throw cetesError("Die Kaufabrechnung ist unvollständig.")
        }
        let shares = try importNumber(fields[0], locale: "en")
        let price = decimalValue(try importNumber(fields[1], locale: "en"))
        let debit = try cetesValue(fields[4])
        guard decimalValue(shares) > 0, price > 0, debit == rounded(decimalValue(shares) * price) else {
            throw cetesError("Stückzahl, Preis und Kaufbelastung stimmen nicht überein.")
        }
        return CetesMovement(folio: row[3], type: row[4], date: date, settlement: settlement, name: name,
            shares: shares, debit: debit, credit: 0, balance: try cetesValue(fields[6]),
            note: row[4] == "COMPRA" ? "Term: \(fields[2]) | Rate: \(fields[3])" : nil)
    case "AMORTIZACION":
        guard fields.count == 5, try cetesValue(fields[1]) == 0, try cetesValue(fields[2]) == 0 else {
            throw cetesError("Die Rückzahlung ist unvollständig.")
        }
        let shares = try importNumber(fields[0], locale: "en")
        let credit = try cetesValue(fields[3])
        guard decimalValue(shares) > 0, credit > 0 else { throw cetesError("Die Rückzahlung ist nicht positiv.") }
        return CetesMovement(folio: row[3], type: row[4], date: date, settlement: settlement, name: name,
            shares: shares, debit: 0, credit: credit, balance: try cetesValue(fields[4]))
    default:
        guard fields.count == 4, try cetesValue(fields[0]) == 0, try cetesValue(fields[2]) == 0 else {
            throw cetesError("Die Steuerzeile ist unvollständig.")
        }
        let debit = try cetesValue(fields[1])
        guard debit >= 0 else { throw cetesError("Das Vorzeichen des Steuereinbehalts ist widersprüchlich.") }
        return CetesMovement(folio: row[3], type: row[4], date: date, settlement: settlement, name: name,
            shares: "0", debit: debit, credit: 0, balance: try cetesValue(fields[3]))
    }
}

private func cetesValue(_ raw: String) throws -> Decimal {
    guard regexFirst(raw, "^" + cetesMoney + "$") != nil else { throw cetesError("Ungültiger MXN-Betrag.") }
    return decimalValue(try importNumber(raw, locale: "en", precision: 2))
}

private func cetesDate(_ raw: String) throws -> String {
    let parts = raw.split(separator: "/")
    return try importDate("20\(parts[2])-\(parts[1])-\(parts[0])")
}

private func cetesError(_ message: String) -> PortfolioIOError { .invalid("\(cetesSource): \(message)") }
