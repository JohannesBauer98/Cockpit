import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Securities account reports based on DekaBankPDFExtractor in Portfolio Performance 0.90.0.
import Foundation
import PortfolioCore

struct DekaReportFund: Hashable {
    let name: String
    let isin: String
}

private struct DekaReportBooking {
    let type: String
    let date: String
    let amount: Decimal
    let shares: String?
    let fund: DekaReportFund?
    let note: String?
    var exDate: String? = nil
    var linkedKey: String? = nil

    func append(to preview: inout ImportPreview, context: ImportContext) throws {
        let security = try fund.map {
            try dekaSecurity($0.name, isin: $0.isin, currency: "EUR", context: context, preview: &preview)
        }
        try appendImportTransaction(&preview, context, type: type, date: date, amount: decimalString(amount),
            currency: "EUR", shares: shares ?? "0", securityID: security?.id, note: note)
        if let exDate { preview.transactions[preview.transactions.count - 1].exDate = exDate }
    }
}

private struct DekaReportBalance {
    private var shares: Decimal?
    private var reconciled = false
    private var consistent = true
    private(set) var hasDividend = false

    mutating func record(_ printed: Decimal) {
        if let shares {
            reconciled = shares == printed
            consistent = consistent && reconciled
        } else {
            shares = printed
        }
    }

    mutating func apply(_ amount: Decimal, sale: Bool) {
        if let shares {
            let updated = shares + (sale ? -amount : amount)
            self.shares = updated
            consistent = consistent && updated >= 0
        }
        reconciled = false
    }

    mutating func dividendShares() throws -> String {
        guard consistent, let shares, shares > 0 else {
            throw dekaError("Der Bestand vor der Ausschüttung ist nicht eindeutig.")
        }
        hasDividend = true
        return decimalString(shares)
    }

    func verify() throws {
        if hasDividend, !consistent || !reconciled {
            throw dekaError("Anfangsbestand, Anteilsbewegungen und Schlussbestand stimmen nicht überein.")
        }
    }
}

private let dekaReportIncompleteDate = " " + dekaNumber + " [+-] *" + dekaNumber + " " + dekaDay + "$"
let dekaReportDatePair = " (" + dekaDay + ") (" + dekaDay + ")$"
let dekaReportColumns = " (" + dekaNumber + ") " + dekaNumber + " ([+-]) *(" + dekaNumber + ")" +
    dekaReportDatePair
let dekaReportTradeKinds = "Ausschüttung / Kauf aus Ertrag|Kauf / Tausch|Verkauf / Tausch|Kauf(?! aus Steuererstattung)|Lastschrifteinzug|Verkauf|Zulagenrückforderung|Depotpreis|Vertragspreis|Schädliche Verwendung|Entgelt Auflösung"

func parseDekaBankReport(_ lines: [String], context: ImportContext) throws -> ImportPreview {
    let summaryFunds = dekaReportSummaryFunds(lines)
    let contractEvidence = try dekaContractEvidence(lines)
    let contractDividends = contractEvidence.dividendShares
    var sectionFund: DekaReportFund?
    var contractFunds: Set<DekaReportFund> = []
    var inContract = false
    var balance = DekaReportBalance()
    var trades: [DekaReportBooking] = []
    var deliveries: [DekaReportBooking] = []
    var outboundDeliveries: [DekaReportBooking] = []
    var dividends: [DekaReportBooking] = []
    var feeSales: [DekaReportBooking] = []
    var fees: [DekaReportBooking] = []
    var contractFees: [DekaReportBooking] = []
    for (index, line) in lines.enumerated() {
        try Task.checkCancellation()
        if let section = regexFirst(line, "^(?:(.+)/ )?ISIN: (" + dekaISIN + ")(?: |$)") {
            try balance.verify()
            balance = DekaReportBalance()
            let isin = section[2]
            let names = Set(summaryFunds.filter { $0.isin == isin })
            sectionFund = names.count == 1 ? names.first : nil
            if names.isEmpty, !section[1].isEmpty {
                sectionFund = DekaReportFund(name: section[1].trimmingCharacters(in: .whitespaces), isin: isin)
            }
            if names.isEmpty, sectionFund == nil, !isin.hasPrefix("XF"), index > 0,
               lines[index - 1].hasPrefix("Deka"), !lines[index - 1].hasPrefix("DekaBank"),
               regexFirst(lines[index - 1], dekaISIN) == nil,
               index + 1 < lines.count, ["Verwahrart: GiroSammel", "Verwahrart: Wertpapierrechnung"].contains(lines[index + 1]) {
                sectionFund = DekaReportFund(name: lines[index - 1], isin: isin)
            }
            inContract = isin.hasPrefix("XF")
            contractFunds = []
            continue
        }
        if inContract, let fund = dekaReportContractFund(line) {
            contractFunds.insert(fund)
            continue
        }
        if line.hasPrefix("Depotpreis inkl.") || line.hasPrefix("Depotpreis incl.") {
            if let fee = try dekaReportFee(lines, index: index) { fees.append(fee) }
            continue
        }
        if !inContract, let printed = regexFirst(line, "^Bestand am " + dekaDay + " " +
            dekaNumber + " " + dekaNumber + " (" + dekaNumber + ")$") {
            balance.record(decimalValue(try importNumber(printed[1], locale: "de")))
            continue
        }
        guard regexFirst(line, dekaReportDatePair) != nil else {
            if regexFirst(line, dekaReportIncompleteDate) != nil {
                throw dekaError("Buchungs- und Abrechnungsdatum im Depotbericht sind unvollständig.")
            }
            continue
        }
        if let row = regexFirst(line, "^(" + dekaReportTradeKinds + ")(?: (.*?))?" + dekaReportColumns) {
            let fund = try dekaReportFund(name: row[2], sectionFund: sectionFund,
                contractFunds: contractFunds, inContract: inContract)
            let sale = ["Verkauf", "Verkauf / Tausch", "Zulagenrückforderung", "Depotpreis", "Vertragspreis", "Schädliche Verwendung", "Entgelt Auflösung"].contains(row[1])
            let date = try importDate(row[7])
            let amount = try dekaAmount(row[3])
            let shares = try importNumber(row[5], locale: "de")
            guard amount > 0, decimalValue(shares) > 0, sale == (row[4] == "-") else {
                throw dekaError("Vorzeichen, Betrag oder Stückzahl im Depotbericht sind widersprüchlich.")
            }
            let linkedKey = row[1] == "Ausschüttung / Kauf aus Ertrag" || ["Vertragspreis", "Entgelt Auflösung", "Depotpreis"].contains(row[1])
                ? "Deka report row \(index)" : contractEvidence.switchKeys[index]
            if row[1] == "Ausschüttung / Kauf aus Ertrag" {
                let eligible: String
                if inContract {
                    guard let reconstructed = contractDividends[index] else {
                        throw dekaError("The contract dividend has no reconciled chronological holding.")
                    }
                    eligible = reconstructed
                } else {
                    eligible = try balance.dividendShares()
                }
                dividends.append(DekaReportBooking(type: "DIVIDENDS", date: try importDate(row[6]), amount: amount,
                    shares: eligible, fund: fund, note: nil, exDate: date, linkedKey: linkedKey))
            }
            if !inContract { balance.apply(decimalValue(shares), sale: sale) }
            let note = ["Depotpreis", "Vertragspreis"].contains(row[1]) ? row[1] + " " + date.prefix(4)
                : ["Schädliche Verwendung", "Entgelt Auflösung"].contains(row[1]) ? row[1] : nil
            let trade = DekaReportBooking(type: sale ? "SELL" : "BUY", date: date, amount: amount,
                shares: shares, fund: fund, note: note, linkedKey: linkedKey)
            trades.append(trade)
            if row[1] == "Depotpreis" { feeSales.append(trade) }
            if ["Vertragspreis", "Entgelt Auflösung"].contains(row[1]) {
                guard inContract else { throw dekaError("The contract fee has no qualified contract section.") }
                contractFees.append(DekaReportBooking(type: "FEES", date: date, amount: amount,
                                                     shares: nil, fund: nil, note: note, linkedKey: linkedKey))
            }
        } else if let row = regexFirst(line, "^(Zulagenzahlung [0-9]{4}|Steuererstattung|Kauf aus Steuererstattung)(?: (.*?))?" + dekaReportColumns) {
            let fund = try dekaReportFund(name: row[2], sectionFund: sectionFund,
                contractFunds: contractFunds, inContract: inContract)
            let amount = try dekaAmount(row[3])
            let shares = try importNumber(row[5], locale: "de")
            guard row[4] == "+", amount > 0, decimalValue(shares) > 0 else {
                throw dekaError("Die Einlieferung aus Förderung oder Steuererstattung ist nicht eindeutig bewertet.")
            }
            deliveries.append(DekaReportBooking(type: "DELIVERY_INBOUND", date: try importDate(row[7]),
                amount: amount, shares: shares, fund: fund, note: row[1]))
            if !inContract { balance.apply(decimalValue(shares), sale: false) }
        } else if let row = regexFirst(line, "^(Steuerrückzahlung|Zulagenrückzahlung) (.+?)" + dekaReportColumns) {
            guard inContract, row[4] == "-", try dekaAmount(row[3]) > 0,
                  decimalValue(try importNumber(row[5], locale: "de")) > 0 else {
                throw dekaError("The valued contract repayment needs a positive amount and an explicit outgoing quantity.")
            }
            let fund = try dekaReportFund(name: row[2], sectionFund: sectionFund, contractFunds: contractFunds, inContract: true)
            outboundDeliveries.append(DekaReportBooking(type: "DELIVERY_OUTBOUND", date: try importDate(row[7]),
                amount: try dekaAmount(row[3]), shares: try importNumber(row[5], locale: "de"), fund: fund, note: row[1]))
        } else {
            throw dekaError("Der Depotbericht enthält eine noch nicht belegte Buchungsvariante.")
        }
    }
    try balance.verify()
    guard feeSales.count <= 1, fees.count <= 1 else { throw dekaError("Mehrere Depotpreiszeilen sind nicht eindeutig.") }
    if let sale = feeSales.first {
        if let fee = fees.first, sale.amount != fee.amount || sale.note != fee.note {
            throw dekaError("Depotpreis und dafür verkaufte Anteile stimmen nicht überein.")
        }
        fees = [DekaReportBooking(type: "FEES", date: sale.date, amount: sale.amount, shares: nil, fund: nil, note: sale.note, linkedKey: sale.linkedKey)]
    }
    if feeSales.isEmpty, !fees.isEmpty, lines.contains(where: {
        ($0.hasPrefix("Depotpreis inkl.") || $0.hasPrefix("Depotpreis incl.")) && $0.contains("belastet im Depot")
    }) {
        throw dekaError("Der im Depot belastete Preis hat keinen belegten Anteilsverkauf.")
    }
    let bookings = trades + deliveries + outboundDeliveries + dividends + fees + contractFees
    guard !bookings.isEmpty else { throw dekaError("Der Depotbericht enthält keine belegten Buchungen.") }
    var preview = ImportPreview(source: dekaBankSource)
    var linked: [String: [String]] = [:]
    for booking in bookings {
        let first = preview.transactions.count
        try booking.append(to: &preview, context: context)
        if let key = booking.linkedKey { linked[key, default: []] += preview.transactions.dropFirst(first).map(\.id) }
    }
    if !linked.isEmpty { preview.atomicBookingGroups = linked.keys.sorted().map { linked[$0]! } }
    if !contractDividends.isEmpty {
        preview.warnings.append("Deka contract dividend quantities are reconstructed in date order and reconciled with the complete opening and closing fund holdings. PP 0.90.0 can include later switches in an earlier dividend quantity.")
    }
    if lines.contains(where: { $0.hasPrefix("DekaLux-Geldmarkt: ") }) {
        preview.warnings.append("The full printed DekaLux-Geldmarkt fund name is preserved; PP 0.90.0 shortens it after the colon.")
    }
    return preview
}

private func dekaReportSummaryFunds(_ lines: [String]) -> Set<DekaReportFund> {
    let pattern = "^(" + dekaISIN + ") (?:[0-9]+ )?[0-9]{2}(?: -)? (.+?) " +
        dekaNumber + "(?: " + dekaNumber + " [A-Z]{3})? [+-]? *" + dekaNumber + "$"
    return Set(lines.compactMap { line in
        guard let match = regexFirst(line, pattern) else { return nil }
        // PDFKit can merge neighboring summary rows. Such a compound name must not
        // override the explicit name/ISIN/custody block in the transaction section.
        guard regexFirst(match[2], dekaISIN) == nil else { return nil }
        return DekaReportFund(name: match[2], isin: match[1])
    })
}

func dekaReportContractFund(_ line: String) -> DekaReportFund? {
    guard let match = regexFirst(line, "^(.+?) (" + dekaISIN + ") (?:GiroSammel|Wertpapierrechnung)(?: |$)")
    else { return nil }
    return DekaReportFund(name: match[1], isin: match[2])
}

func dekaReportFund(
    name: String, sectionFund: DekaReportFund?, contractFunds: Set<DekaReportFund>, inContract: Bool
) throws -> DekaReportFund {
    if !inContract, name.isEmpty, let sectionFund { return sectionFund }
    let matches = contractFunds.filter { !name.isEmpty && $0.name.hasPrefix(name) }
    guard inContract, matches.count == 1, let fund = matches.first else {
        throw dekaError("Der Depotbericht erlaubt keine eindeutige Zuordnung zum ausgewiesenen Fonds.")
    }
    return fund
}

private func dekaReportFee(_ lines: [String], index: Int) throws -> DekaReportBooking? {
    let line = lines[index]
    let annual = "^(" + dekaNumber + ") EUR inkl\\. " + dekaNumber + " EUR MwSt wurden für ([0-9]{4}) belastet$"
    if index + 1 < lines.count, let row = regexFirst(lines[index + 1], annual) {
        let amount = try dekaAmount(row[1])
        if amount == 0 { return nil }
        return DekaReportBooking(type: "FEES", date: try importDate("31.12." + row[2]), amount: amount,
            shares: nil, fund: nil, note: "Depotpreis " + row[2])
    }
    let old = "^Depotpreis (?:inkl|incl)\\. [0-9]+% MwSt: (" + dekaNumber + ") EUR belastet im Depot "
    if let row = regexFirst(line, old) {
        let years = Set(lines.compactMap { regexFirst($0, #"^Jahresdepotauszug per 31\.12\.([0-9]{4})$"#)?[1] })
        guard years.count == 1, let year = years.first else { throw dekaError("Gebührenjahr ist nicht eindeutig.") }
        let amount = try dekaAmount(row[1])
        if amount == 0 { return nil }
        return DekaReportBooking(type: "FEES", date: try importDate("31.12." + year), amount: amount,
            shares: nil, fund: nil, note: "Depotpreis " + year)
    }
    throw dekaError("Die Depotpreiszeile ist nicht eindeutig belegt.")
}
