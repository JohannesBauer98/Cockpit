// SPDX-License-Identifier: EPL-1.0
// Language variants based on the BaaderBank and ScalableCapital PDF extractors in PP 0.90.0.
import Foundation

/// Normalizes documented equivalent field labels.
/// Financial values stay as decimal strings. Provider rules validate transaction invariants.
package func normalizePDFLayout(_ input: String) -> String {
    var text = input
    let baaderEnglish = regexFirst(text, "Transaction Statement:|^Fund Distribution|^Dividend Statement", options: .anchorsMatchLines) != nil && regexFirst(text, "Baader Bank", options: .caseInsensitive) != nil
    let scalableEnglish = regexFirst(text, "^Entitled security|^Effect met recht", options: .anchorsMatchLines) != nil && text.contains("Scalable Capital")
    let tradeRepublic = regexFirst(text, "trade republic", options: .caseInsensitive) != nil
    let trEnglishNumbers = tradeRepublic && regexFirst(text, "(?:GESAMT|TOTAL|TOTALE)\\s+-?[0-9,]+\\.[0-9]+\\s+[A-Z]{3}") != nil
    if baaderEnglish || scalableEnglish || trEnglishNumbers {
        if let regex = try? NSRegularExpression(pattern: "(?<![\\w.])[+-]?[0-9][0-9,]*\\.[0-9]+(?![\\w.])") {
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                guard let range = Range(match.range, in: text) else { continue }
                let value = text[range].replacingOccurrences(of: ",", with: "").replacingOccurrences(of: ".", with: ",")
                text.replaceSubrange(range, with: value)
            }
        }
    }
    let mappings: [(String, String)]
    if baaderEnglish {
        mappings = [("Transaction Statement: Purchase", "Wertpapierabrechnung: Kauf"), ("Transaction Statement: Sale", "Wertpapierabrechnung: Verkauf"), ("Fund Distribution", "Fondsausschüttung"), ("Dividend Statement", "Dividendenabrechnung"), ("Units ", "STK "), ("Market Value", "Kurswert"), ("Amount debited to account", "Zu Lasten Konto"), ("Amount credited to account", "Zu Gunsten Konto"), (" Value:", " Valuta:"), ("Trade Date Trade Time", "Handelsdatum Handelsuhrzeit"), ("Exchange Rate:", "Umrechnungskurs:"), ("Gross Amount", "Bruttobetrag"), ("German flat rate tax", "Kapitalertragsteuer"), ("Capital Gains Tax", "Kapitalertragsteuer"), ("Solidarity Surcharge", "Solidaritätszuschlag"), ("Solidarity surcharge", "Solidaritätszuschlag"), ("Church Tax", "Kirchensteuer"), ("US withholding tax", "US-Quellensteuer"), ("Withholding tax", "Quellensteuer"), ("Commission", "Provision"), ("p. Unit", "p.STK")]
    } else if scalableEnglish {
        mappings = [("Entitled security", "Berechtigtes Wertpapier"), ("Effect met recht", "Berechtigtes Wertpapier"), ("Entitled quantity", "Berechtigte Anzahl"), ("Rechthebbende hoeveelheid", "Berechtigte Anzahl"), ("Dividend", "Dividende"), (" Credit ", " Gutschrift "), (" Krediet ", " Gutschrift "), ("Buitenlandse bronbelasting", "Quellensteuer"), ("Taxes ", "Steuern "), ("Total ", "Gesamtbetrag "), ("Totaal ", "Gesamtbetrag "), ("Please ensure", "Bitte beachten"), ("Zorg ervoor", "Bitte beachten")]
    } else if tradeRepublic {
        mappings = [("SECURITIES SETTLEMENT", "WERTPAPIERABRECHNUNG"), ("Savings plan execution on", "Sparplanausführung am"), ("Buy on", "Kauf am"), ("Sell on", "Verkauf am"), (" at ", " um "), ("External cost surcharge", "Fremdkostenzuschlag"), ("BOOKING", "BUCHUNG"), ("DISTRIBUTION", "AUSSCHÜTTUNG"), ("RÉSERVATION", "BUCHUNG"), ("POSITION QUANTITÉ REVENU MONTANT", "POSITION ANZAHL ERTRAG BETRAG"), ("DIVIDENDE EN ESPÈCES", "DIVIDENDE"), ("CASH DIVIDEND", "DIVIDENDE"), ("DIVIDENDO", "DIVIDENDE"), ("TOTAL ", "GESAMT "), ("TOTALE ", "GESAMT "), ("Sous-total", "Zwischensumme"), ("Subtotale", "Zwischensumme"), ("Subtotal", "Zwischensumme"), ("Sub Total", "Zwischensumme"), ("Impôt à la source pour les émetteurs américains", "Quellensteuer"), ("Quellensteuer für US-Emittenten", "Quellensteuer"), ("Withholding Tax", "Quellensteuer"), ("Ritenuta alla fonte", "Quellensteuer"), ("titre(s)", "Stk."), ("Pz.", "Stk."), ("Pcs.", "Stk."), ("unit.", "Stücke"), ("POSITION QUANTITÉ TAUX MONTANT", "POSITION ANZAHL ERTRAG BETRAG"), ("POSITION QUANTITY YIELD AMOUNT", "POSITION ANZAHL ERTRAG BETRAG")]
        if let regex = try? NSRegularExpression(pattern: "([0-9]{2})/([0-9]{2})/([0-9]{4})") { text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1.$2.$3") }
    } else { mappings = [] }
    for (source, replacement) in mappings { text = text.replacingOccurrences(of: source, with: replacement) }
    if tradeRepublic { text = text.replacingOccurrences(of: "(?m)^DIVIDEND$", with: "DIVIDENDE", options: .regularExpression) }
    // Group complete numeric tokens only. Keep a preceding date or year separate from the amount.
    if tradeRepublic, let regex = try? NSRegularExpression(pattern: "(?<![\\w.,])[+-]?[0-9]{1,3} (?:[0-9]{3} )*[0-9]{3}(?:[,.][0-9]+)?(?= [A-Z]{3}|$)") {
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: text) else { continue }
            text.replaceSubrange(range, with: text[range].replacingOccurrences(of: " ", with: ""))
        }
    }
    // PDFBox can join an amount and currency to the following ISIN without a space.
    if tradeRepublic { text = text.replacingOccurrences(of: "([0-9] [A-Z]{3})([A-Z]{2}[A-Z0-9]{9}[0-9])(?=\\s|$)", with: "$1\n$2", options: .regularExpression) }
    return text
}
