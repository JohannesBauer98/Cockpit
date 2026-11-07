import ImportKit
// SPDX-License-Identifier: EPL-1.0
// PP0.90.0 TradeRepublicPDFExtractor: ordered original tax/fee sections and metadata.
import Foundation
import PortfolioCore

func rejectTradeRepublicCorrections(_ text: String) throws {
    let explanation = "Der Beleg kann nur zusammen mit der ursprünglichen Buchung geprüft werden. Vergleiche ihn mit der Originalabrechnung und dem Kontoauszug. Vermögen nimmt keine automatische Korrektur vor."
    if regexFirst(text, "Reklassifi(?:zierung|erzung)", options: .caseInsensitive) != nil {
        throw trError("Reklassifizierung erkannt. " + explanation)
    }
    if regexFirst(text, "Storno|Stornierung|Annulation|Annullamento|Cancelación", options: .caseInsensitive) != nil {
        throw trError("Stornobeleg erkannt. " + explanation)
    }
    if regexFirst(text, "^\\h*Steuerkorrektur für Rechnung\\b", options: [.anchorsMatchLines, .caseInsensitive]) != nil {
        throw trError("Korrigierte Zinsabrechnung erkannt. " + explanation)
    }
    if regexFirst(text, "^\\h*Korrektur des Belegs\\b", options: [.anchorsMatchLines, .caseInsensitive]) != nil
        || text.contains("STEUERKORREKTUREN") {
        throw trError("Belegkorrektur erkannt. " + explanation)
    }
}

func rejectTradeRepublicReinvestment(_ text: String) throws {
    let normalized = trText(text)
    guard trContains(normalized, "^REINVESTIERUNG$") else { return }
    let totals = regexMatches(normalized, "^GESAMT " + trNumber + " ([A-Z]{3})$", options: .anchorsMatchLines)
    if let billingCurrency = totals.last?[1], let payment = try? trSettlement(normalized),
       billingCurrency != payment.currency {
        throw trError("Die Reinvestierung rechnet den Barausgleich in \(billingCurrency) ab, die Kontobuchung nennt \(payment.currency). Prüfe die Abrechnung und den tatsächlichen Zahlungseingang, bevor du den Beleg erfasst.")
    }
    throw trError("Reinvestierungen benötigen die Zuordnung von Wertpapierbuchungen und Barausgleich. Prüfe die einzelnen Positionen anhand der Abrechnung und des Kontoauszugs.")
}

func tradeRepublicUnits(_ text: String, currency: String, gross: TransactionUnit? = nil, fees: Bool = true) throws -> [TransactionUnit] {
    let taxPatterns = [
        "(?:[0-9] )?Quellensteuer .+", "(?:[0-9] )?Quellensteuer",
        "(?:[0-9] )?Kapitalertrags(?:s)?teuer", "Kapitalertrags(?:s)?teuer [0-9.,]+ [A-Z]{3}/[A-Z]{3}",
        "(?:[0-9] )?Solidarit.tszuschlag", "Solidarit.tszuschlag [0-9.,]+ [A-Z]{3}/[A-Z]{3}",
        "Kirchensteuer", "Kirchensteuer [0-9.,]+ [A-Z]{3}/[A-Z]{3}",
        ".+ Finanztransaktionssteuer", "Finanztransaktionssteuer", "Zinssteuer",
        "Pr.l.vements sociaux", "Zinsabschlagsteuer", "Imp.t sur le revenu des personnes physiques", "Retenci.n IRPF"
    ]
    let feePatterns = ["Fremdkostenzuschlag", "Abwicklungs(?:kosten)?pauschale", "Fremde Spesen"]
    var result: [TransactionUnit] = []
    var recognized = Set<String>()
    for (type, patterns) in [("TAX", taxPatterns), ("FEE", fees ? feePatterns : [])] {
        for pattern in patterns {
            let rows = regexMatches(text, "^" + pattern + (type == "FEE" ? " (-[0-9.,]+) ([A-Z]{3})$" : " (-?[0-9.,]+) ([A-Z]{3})$"), options: .anchorsMatchLines)
            if rows.count > 1 {
                let amounts = rows.compactMap { try? importNumber($0[1]) }.map(decimalValue)
                if type == "TAX", amounts.contains(where: { $0 < 0 }), amounts.contains(where: { $0 > 0 }) {
                    throw trError("Dieselbe Steuer ist als Belastung und Erstattung ausgewiesen. Vergleiche die Nettogutschrift mit dem Kontoauszug und prüfe, ob eine gesonderte Steuerabrechnung vorliegt.")
                }
                throw trError("Eine Steuer- oder Gebührenposition steht mehrfach in der Abrechnung. Prüfe die Beträge und verwende bei Bedarf eine korrigierte Abrechnung.")
            }
            for row in rows {
                recognized.insert(row[0])
                let amount = try pdfAmount(row[1])
                if row[2] == currency { result.append(TransactionUnit(type: type, amount: amount, currency: currency)) }
                else {
                    guard let gross, gross.forexCurrency == row[2], let rate = gross.exchangeRate, decimalValue(rate) > 0 else { throw PortfolioIOError.invalid("Trade Republic: Kostenwährung ohne belegten Wechselkurs") }
                    result.append(TransactionUnit(type: type, amount: decimalString(rounded(decimalValue(amount) * decimalValue(rate))), currency: currency, forexAmount: amount, forexCurrency: row[2], exchangeRate: rate))
                }
            }
        }
    }
    for row in regexMatches(text, "^(.+) ([+-]?[0-9.,]+) ([A-Z]{3})$", options: .anchorsMatchLines) {
        let label = row[1]
        guard regexFirst(label, "steuer|tax|spesen|kosten|cost|fee|entgelt|surcharge|pauschale|solidarit|kirchen|pr.l.v|retenci|imp.t", options: .caseInsensitive) != nil else { continue }
        if regexFirst(label, "Besteuerungsgrundlage|Verlusttopf|Freistellungsauftrag|Quellensteuertopf", options: .caseInsensitive) != nil { continue }
        if label.hasSuffix(" Optimierung"), !row[2].hasPrefix("-"), regexFirst(label, "^(?:Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer) Optimierung$") != nil { continue }
        guard recognized.contains(row[0]) else { throw PortfolioIOError.invalid("Trade Republic: nicht zugeordnete Steuer-/Kostenzeile: " + label) }
    }
    return result
}

func tradeRepublicTradeNote(_ raw: String) -> String? {
    let order = [("AUFTRAG", "Auftrag: "), ("ORDER", "Order: "), ("ORDEN", "Orden: "), ("ORDRE", "Ordre : "), ("ORDINE", "Ordine: "), ("SPARPLAN", "Sparplan: "), ("SAVINGS PLAN", "Savings plan: "), ("PLAN DE INVERSIÓN", "Plan de Invesión: "), ("PLAN D..PARGNE", "Plan de D'épargne: "), ("PIANO D.INVESTIMENTO", "Piano D'Investimenton: "), ("SAVEBACK", "Saveback: "), ("ROUND UP", "Round Up: "), ("ACCUMULO", "Accumulo: "), ("PROGRAMM.", "Programmé : ")]
    var note: String?
    for (key, prefix) in order { if let row = regexFirst(raw, "^.*" + key + " (.*-.*)$", options: .anchorsMatchLines) { note = prefix + row[1].trimmingCharacters(in: .whitespaces); break } }
    for (key, separator) in [("EXÉCUTION", " | Exécution : "), ("EXECUTION", " | Execution: "), ("ESECUZIONE", " | Esecuzione: "), ("EJECUCI.N", " | Ejecución: "), ("AUSF.HRUNG", " | Ausführung: ")] {
        if let row = regexFirst(raw, "^.*" + key + " (.*-.*)$", options: .anchorsMatchLines) { note = note.map { $0 + separator + row[1].trimmingCharacters(in: .whitespaces) } ?? row[1].trimmingCharacters(in: .whitespaces); break }
    }
    if let row = regexFirst(raw, "^(St.ckzinsen) -([0-9.,]+ [A-Z]{3})$", options: .anchorsMatchLines) { note = [note, row[1] + " " + row[2]].compactMap { $0 }.joined(separator: " | ") }
    return note
}

func finalizeTradeRepublicMetadata(_ result: inout ImportPreview, raw: String) throws {
    let text = normalizePDFLayout(raw).components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
    let lines = text.components(separatedBy: "\n")
    for i in result.securities.indices {
        guard let isin = result.securities[i].isin else { continue }
        let name = result.securities[i].name
        if name == isin, let index = lines.firstIndex(where: { $0.hasPrefix("POSITION ANZAHL") }), index + 1 < lines.count {
            result.securities[i].name = lines[index + 1].replacingOccurrences(of: " +[0-9.,]+ [A-Z]{3}$", with: "", options: .regularExpression)
        } else if let index = lines.firstIndex(where: { $0.hasPrefix(name + " ") && regexFirst($0, " [0-9.,]+ (?:Stk\\.?|St.cke|[A-Z]{3}) ") != nil }), index + 2 < lines.count {
            let extra = lines[index + 1]
            if !extra.contains(isin), lines[index + 2].contains(isin), !extra.hasPrefix("GESAMT") {
                result.securities[i].name = name + " " + extra.replacingOccurrences(of: " [\\w]{4} [\\w]{3,4} [0-9.,]+$", with: "", options: .regularExpression)
            }
        }
    }
    let exPatterns = ["^.* (?:ex-tag|Ex-Tag|Ex-Date|l'ex-tag|Ex-Datum) *([0-9]{2}\\.[0-9]{2}\\.[0-9]{4})\\.$", "^Dividende . la date du ([0-9]{2}\\.[0-9]{2}\\.[0-9]{4})\\.$", "^Dividende en esp.ces .* -([0-9]{2}\\.[0-9]{2}\\.[0-9]{4})\\.$"]
    let exDate = try exPatterns.compactMap { regexFirst(text, $0, options: .anchorsMatchLines)?[1] }.first.map { try importDate($0) }
    let tradeNote = tradeRepublicTradeNote(raw)
    for i in result.transactions.indices {
        result.transactions[i].note = ["BUY", "SELL"].contains(result.transactions[i].type) ? tradeNote : nil
        if result.transactions[i].type == "DIVIDENDS" { result.transactions[i].exDate = exDate }
    }
}
