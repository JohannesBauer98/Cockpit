import ImportKit
// SPDX-License-Identifier: EPL-1.0
// PP0.90.0 DeutscheBankPDFExtractor ordered tax/fee sections and ExtrExchangeRate inverse scale.
import Foundation
import PortfolioCore

func deutscheBankTaxes(_ text: String, currency: String) throws -> [TransactionUnit] {
    let rows = text.components(separatedBy: "\n")
    var consumed: Set<Int> = [], units: [TransactionUnit] = []
    let patterns = [
        "^Kapitalertragsteuer \\(KESt\\) +(?:- [0-9.,]+ [A-Z]{3} )?- ([0-9.,]+) ([A-Z]{3})$",
        "^Kapitalertragsteuer ([A-Z]{3}) -([0-9.,]+)$",
        "^Solidarit.tszuschlag auf KESt +(?:- [0-9.,]+ [A-Z]{3} )?- ([0-9.,]+) ([A-Z]{3})$",
        "^Solidarit.tszuschlag auf Kapitalertragsteuer ([A-Z]{3}) -([0-9.,]+)$",
        "^Kirchensteuer auf Kapitalertragsteuer ([A-Z]{3}) -([0-9.,]+)$",
        "^Kirchensteuer auf KESt +- ([0-9.,]+) ([A-Z]{3})$",
        "^Kirchensteuer auf KESt +- [0-9.,]+ [A-Z]{3} - ([0-9.,]+) ([A-Z]{3})$",
        "^[0-9.,]+ % Ausl.ndische Quellensteuer(?: \\([A-Z]{2}\\))? +(?:- [0-9.,]+ [A-Z]{3} )?- ([0-9.,]+) ([A-Z]{3})$"
    ]
    var withholding = false
    for (number, pattern) in patterns.enumerated() {
        let matches = rows.enumerated().compactMap { index, line in regexFirst(line, pattern).map { (index,$0) } }
        guard matches.count <= 1 else { throw PortfolioIOError.invalid("Deutsche Bank: wiederholte Steuerzeilen benötigen eigene Zuordnung") }
        for (index,m) in matches {
            consumed.insert(index)
            let reversed = [1,3,4].contains(number), code = m[reversed ? 1 : 2], value = try dbAmount(m[reversed ? 2 : 1])
            guard code == currency else { throw PortfolioIOError.invalid("Deutsche Bank: Steuerumrechnung ohne ausgewiesenen Gegenwert nicht unterstützt") }
            if number == 7 { withholding = true }
            if value != "0" { units.append(TransactionUnit(type: "TAX", amount: value, currency: currency)) }
        }
    }
    let credits = rows.enumerated().compactMap { index,line in regexFirst(line, "^Anrechenbare ausl.ndische Quellensteuer ([0-9.,]+) ([A-Z]{3})$").map { (index,$0) } }
    guard credits.count <= 1 else { throw PortfolioIOError.invalid("Deutsche Bank: mehrere anrechenbare Quellensteuern") }
    if let (index,m) = credits.first {
        consumed.insert(index)
        if !withholding {
            guard m[2] == currency else { throw PortfolioIOError.invalid("Deutsche Bank: anrechenbare Quellensteuer in fremder Währung") }
            let value = try dbAmount(m[1]); if value != "0" { units.append(TransactionUnit(type: "TAX", amount: value, currency: currency)) }
        }
    }
    for (index,line) in rows.enumerated() where !consumed.contains(index) {
        if regexFirst(line, "^(?:Kapitalertragsteuer|Solidarit.tszuschlag|Kirchensteuer|[0-9.,]+ % Ausl.ndische Quellensteuer|Anrechenbare ausl.ndische Quellensteuer)\\b") != nil {
            throw PortfolioIOError.invalid("Deutsche Bank: nicht zugeordnete Steuerzeile: \(line)")
        }
    }
    return units
}

func deutscheBankFees(_ text: String, currency: String) throws -> [TransactionUnit] {
    let rows = text.components(separatedBy: "\n")
    var consumed: Set<Int> = [], units: [TransactionUnit] = []
    func fee(_ value: String, _ code: String) throws -> Decimal {
        guard code == currency else { throw PortfolioIOError.invalid("Deutsche Bank: Gebühr/Rabatt in abweichender Währung") }
        return decimalValue(try dbAmount(value))
    }
    let provision = rows.enumerated().compactMap { index,line in regexFirst(line, "^Provision ([A-Z]{3}) -?([0-9.,]+)$").map { (index,$0) } }
    let discounts = rows.enumerated().compactMap { index,line in regexFirst(line, "^(?:Provisions-Rabatt|Ausgekehrte Zuwendungen, .*) ([A-Z]{3}) -([0-9.,]+)$").map { (index,$0) } }
    guard provision.count <= 1, discounts.count <= 2 else { throw PortfolioIOError.invalid("Deutsche Bank: mehrere Provisionen/Rabatte nicht zugeordnet") }
    if !discounts.isEmpty {
        guard let (index,m) = provision.first else { throw PortfolioIOError.invalid("Deutsche Bank: Rabatt ohne Provision") }
        consumed.insert(index); var net = try fee(m[2],m[1])
        var kinds: Set<String> = []
        for (i,d) in discounts { let kind = rows[i].hasPrefix("Provisions-Rabatt") ? "discount" : "rebate"; guard kinds.insert(kind).inserted else { throw PortfolioIOError.invalid("Deutsche Bank: doppelter Rabatt") }; consumed.insert(i); net -= try fee(d[2],d[1]) }
        guard net >= 0 else { throw PortfolioIOError.invalid("Deutsche Bank: Rabatt übersteigt Provision") }
        if net > 0 { units.append(TransactionUnit(type: "FEE", amount: decimalString(net), currency: currency)) }
    }
    for pattern in ["^Provision ([A-Z]{3}) -?([0-9.,]+)$", "^Provision \\([0-9.,]+ %\\) ([A-Z]{3}) -?([0-9.,]+)$", "^XETRA-Kosten ([A-Z]{3}) -?([0-9.,]+)$", "^Weitere Provision .* ([A-Z]{3}) -?([0-9.,]+)$", "^Fremde Spesen und Auslagen ([A-Z]{3}) -?([0-9.,]+)$"] {
        let matches = rows.enumerated().compactMap { index,line in regexFirst(line, pattern).map { (index,$0) } }
        guard matches.count <= 1 else { throw PortfolioIOError.invalid("Deutsche Bank: wiederholte Gebührenzeile") }
        for (index,m) in matches where !consumed.contains(index) { consumed.insert(index); let amount = try fee(m[2],m[1]); if amount > 0 { units.append(TransactionUnit(type: "FEE", amount: decimalString(amount), currency: currency)) } }
    }
    for (index,line) in rows.enumerated() where !consumed.contains(index) {
        if regexFirst(line, "^(?:Provision|Provisions-Rabatt|Ausgekehrte Zuwendungen|XETRA-Kosten|Weitere Provision|Fremde Spesen|Preisnachlass)\\b") != nil {
            throw PortfolioIOError.invalid("Deutsche Bank: nicht zugeordnete Kostenzeile: \(line)")
        }
    }
    return units
}

struct DeutscheBankFX {
    let quoted: Decimal
    let inverse: String
    init(_ raw: String) throws {
        quoted = decimalValue(try importNumber(raw, locale: "de", precision: 10))
        guard quoted >= Decimal(string: "0.000001")!, quoted <= 1_000_000 else { throw PortfolioIOError.invalid("Deutsche Bank: Kurs außerhalb geprüfter Grenzen") }
        let value = 1 / quoted, lower = rounded(value, scale: 10, mode: .down)
        inverse = decimalString(value - lower <= Decimal(string: "0.00000000005")! ? lower : lower + Decimal(string: "0.0000000001")!)
    }
    func convert(_ foreign: String) -> String { decimalString(rounded(decimalValue(foreign) / quoted)) }
}
