import ImportKit
// SPDX-License-Identifier: EPL-1.0
// easybank account statements, tax corrections, and unsupported corporate actions.
import Foundation
import PortfolioCore

func parseEasyBankTax(
    _ text: String, category: String, context: ImportContext, result: inout ImportPreview
) throws {
    let settlement = try easyBankSettlement(text)
    guard settlement.debit else { throw easyBankInvalid("Steuerabrechnung ohne Kontobelastung.") }
    let correction = category.hasPrefix("Steuerkorrektur")
    let label = correction ? "Kurs" : "(?:Ertrag|Dividende)/Steueranteil pro Stk\\."
    let quote = try easyBankOne(text, "^\(label): +\(easyBankNumber) +([A-Z]{3})$", "Wertpapierwährung")
    let fields = try easyBankTitle(text, currency: quote[1])
    let shares = try easyBankShares(text, isIncome: !correction)
    let date = try easyBankValueDate(settlement)
    let amount: Decimal
    if correction {
        let tax = try easyBankOne(
            text, "^Steuerkorrektur KESt aus Neubestand: +(-\(easyBankNumber)) +([A-Z]{3})$", "Steuerkorrektur")
        guard tax[2] == settlement.currency, abs(try easyBankDecimal(tax[1])) == settlement.amount else {
            throw easyBankInvalid("Steuerkorrektur widerspricht der Kontobelastung.")
        }
        amount = settlement.amount
    } else {
        let taxes = try ["KESt aus Neubestand", "Auslands-KESt neu"].map { label in
            try easyBankOne(text, "^\(label): +(-\(easyBankNumber)) +([A-Z]{3})$", label)
        }
        guard taxes[0][2] == taxes[1][2] else { throw easyBankInvalid("Steuerpositionen sind in unterschiedlichen Währungen.") }
        let withheld = try taxes.reduce(Decimal.zero) { $0 + abs(try easyBankDecimal($1[1])) }
        if taxes[0][2] == settlement.currency {
            guard withheld == settlement.amount else { throw easyBankInvalid("Steuerpositionen widersprechen der Kontobelastung.") }
        } else {
            let rate = try easyBankOne(
                text, "^Devisenkurs: +(\(easyBankNumber)) +\\(\(easyBankDay)\\) +(-\(easyBankNumber)) +\(settlement.currency)$",
                "Devisenkurs und umgerechnete Steuer")
            let exchange = try easyBankDecimal(rate[1], precision: 10)
            guard exchange > 0, abs(try easyBankDecimal(rate[2])) == settlement.amount,
                  abs(rounded(withheld / exchange) - settlement.amount) <= Decimal(string: "0.01")! else {
                throw easyBankInvalid("Umgerechnete Steuer widerspricht der Kontobelastung.")
            }
        }
        if let credit = try easyBankTaxCredit(text) {
            guard credit[2] == settlement.currency else {
                throw easyBankInvalid("Steuergutschrift hat eine abweichende Währung.")
            }
            amount = settlement.amount - (try easyBankDecimal(credit[1]))
        } else {
            amount = settlement.amount
        }
    }
    guard amount > 0 else { throw easyBankInvalid("Nettosteuer muss positiv sein.") }
    let detail = regexFirst(category, #"^Steuerkorrektur - Abrechnung Verkauf (.+)$"#)?[1]
    let note = correction ? "Steuerkorrektur" + (detail.map { " | " + $0 } ?? "") : nil
    let security = try easyBankSecurity(fields, context: context, result: &result)
    try appendImportTransaction(
        &result, context, type: "TAXES", date: date, amount: decimalString(amount),
        currency: settlement.currency, shares: shares, securityID: security.id, note: note)
}

func parseEasyBankStatement(
    _ text: String, context: ImportContext, result: inout ImportPreview
) throws {
    _ = try easyBankOne(text, #"^easybank Service Center +KONTOAUSZUG$"#, "Kontoauszugskopf")
    let issued = try easyBankOne(text, "^Wiedner Gürtel 11.* vom (\(easyBankDay))$", "Auszugsdatum")
    let opening = try easyBankOne(
        text, "^Alter Saldo per (\(easyBankDay)) +(\(easyBankNumber)-?)$", "Anfangssaldo")
    let ending = try easyBankOne(
        text, "^Neuer Saldo zu Ihren Gunsten +(\(easyBankNumber))$", "Schlusssaldo")
    let owner = try easyBankOne(
        text, "^Neuer Saldo zu Ihren Gunsten\\n[^\\n]+ ([A-Z]{3}) +(\(easyBankNumber))$", "Kontowährung")
    let credit = try easyBankOne(text, "^Summe der Gutschriften +(\(easyBankNumber))$", "Summe der Gutschriften")
    let debit = try easyBankOne(text, "^Summe der Lastschriften +(\(easyBankNumber)-?)$", "Summe der Lastschriften")
    let startDate = try easyBankDate(opening[1])
    let endDate = try easyBankDate(issued[1])
    let startYear = String(startDate.prefix(4))
    let endYear = String(endDate.prefix(4))
    let startBalance = try easyBankStatementMoney(opening[2])
    let endBalance = try easyBankDecimal(ending[1])
    let totalCredit = try easyBankDecimal(credit[1])
    let totalDebit = abs(try easyBankStatementMoney(debit[1]))
    guard startDate <= endDate, try easyBankDecimal(owner[2]) == endBalance else {
        throw easyBankInvalid("Auszugsdaten oder Schlusssalden widersprechen einander.")
    }

    let lines = text.components(separatedBy: "\n")
    let shortDate = #"[0-9]{2}\.[0-9]{2}"#
    let rowPattern = "^(\(shortDate)) +(.+?) +(\(shortDate)) +(\(easyBankNumber)-?)$"
    var observedCredit = Decimal.zero
    var observedDebit = Decimal.zero
    var portfolioRows = 0
    for (index, line) in lines.enumerated() where regexFirst(line, "^\(shortDate) +") != nil {
        try Task.checkCancellation()
        guard let row = regexFirst(line, rowPattern), index + 1 < lines.count else {
            throw easyBankInvalid("Datierte Auszugszeile ist unvollständig.")
        }
        let amount = try easyBankStatementMoney(row[4])
        let following = lines[index + 1]
        let dates = try Set([startYear, endYear]).map { try easyBankDate(row[1] + "." + $0) }
            .filter { startDate <= $0 && $0 <= endDate }
        guard dates.count == 1, let date = dates.first else {
            throw easyBankInvalid("Buchungstag liegt außerhalb der eindeutigen Auszugsperiode.")
        }
        observedCredit += max(amount, 0)
        observedDebit += max(-amount, 0)
        let note: String
        let type: String
        if row[2] == "Abschluss", amount < 0,
            let fee = regexFirst(following, "^(Kontoführungsgebühr) +(\(easyBankNumber)-)$")
        {
            guard try easyBankStatementMoney(fee[2]) == amount else {
                throw easyBankInvalid("Abschlussbetrag und Kontoführungsgebühr weichen ab.")
            }
            note = fee[1]
            type = "FEES"
        } else if row[2].contains("Depot"),
                  regexFirst(following, "^ISIN \(easyBankISIN)(?: |$)") != nil
        {
            portfolioRows += 1
            continue
        } else if amount > 0, following.hasPrefix("IBAN:"), index + 2 < lines.count,
                  lines[index + 2].hasPrefix("REF: ")
        {
            note = lines[index + 2]
            type = "DEPOSIT"
        } else {
            throw easyBankInvalid("Auszugszeile hat keinen eindeutig unterstützten Buchungstyp.")
        }
        try appendImportTransaction(
            &result, context, type: type, date: date, amount: decimalString(abs(amount)),
            currency: owner[1], note: note)
    }
    guard !result.transactions.isEmpty || portfolioRows > 0 else {
        throw easyBankInvalid("Auszug enthält keine lesbaren Buchungszeilen.")
    }
    if portfolioRows > 0 {
        result.warnings.append("easybank AG: \(portfolioRows) Depotbuchungen benötigen ihre jeweilige Wertpapierabrechnung.")
    }
    if observedCredit != totalCredit || observedDebit != totalDebit || startBalance + observedCredit - observedDebit != endBalance {
        result.warnings.append("easybank AG: Die erkannten Kontoauszugszeilen stimmen mit den angegebenen Summen oder Salden nicht überein.")
    }
}

private func easyBankStatementMoney(_ value: String) throws -> Decimal {
    if value.hasSuffix("-") { return -(try easyBankDecimal(String(value.dropLast()))) }
    return try easyBankDecimal(value)
}
