// SPDX-License-Identifier: EPL-1.0
// Layoutreferenzen: Portfolio Performance 0.90.0, TradeRepublic/ScalableCapital/BaaderBank PDFExtractor.
// Native Swift-Regeln; Originalparserwerte: reference/*pp-0.90.0.json.
import Foundation
import PortfolioCore

let pdfNumber = "[+-]?[0-9.]+(?:,[0-9]+)?"
let pdfDay = "(?:[0-9]{2}\\.[0-9]{2}\\.[0-9]{4}|[0-9]{4}-[0-9]{2}-[0-9]{2})"
func pdfMatch(_ text: String, _ pattern: String, _ label: String, last: Bool = false) throws -> [String] {
    let matches = regexMatches(text, pattern, options: [.anchorsMatchLines])
    guard let match = last ? matches.last : matches.first else { throw PortfolioIOError.invalid("\(label) wurde nicht eindeutig erkannt") }; return match
}
func pdfAmount(_ text: String) throws -> String { decimalString(rounded(abs(decimalValue(try importNumber(text, locale: "de"))))) }
func pdfISIN(_ text: String) throws -> String {
    let ids = Set(regexMatches(text, "\\b[A-Z]{2}[A-Z0-9]{9}[0-9]\\b").map { $0[0] })
    guard ids.count == 1 else { throw PortfolioIOError.invalid("Genau eine ISIN erwartet, \(ids.count) erkannt") }; return ids.first!
}
public func parsePDFText(_ raw: String, context: ImportContext) -> ImportPreview {
    if isEasyBankDocument(raw) { return parseEasyBankPDF(raw, context: context) }
    if isVolkswagenBankDocument(raw) { return parseVolkswagenBankPDF(raw, context: context) }
    if isBawagDocument(raw) { return parseBawagPDF(raw, context: context) }
    if isOrangeBankDocument(raw) { return parseOrangeBankPDF(raw, context: context) }
    if isRelaiDocument(raw) { return parseRelaiPDF(raw, context: context) }
    if isRobinhoodDocument(raw) { return parseRobinhoodPDF(raw, context: context) }
    if isSuresseDirektBankDocument(raw) { return parseSuresseDirektBankPDF(raw, context: context) }
    if isNordaxBankDocument(raw) { return parseNordaxBankPDF(raw, context: context) }
    if isUpvestDocument(raw) { return parseUpvestPDF(raw, context: context) }
    if isDebitumInvestmentsDocument(raw) { return parseDebitumInvestmentsPDF(raw, context: context) }
    if isAudiBankDocument(raw) { return parseAudiBankPDF(raw, context: context) }
    if isChaseDocument(raw) { return parseChasePDF(raw, context: context) }
    if isBank99Document(raw) { return parseBank99PDF(raw, context: context) }
    if isNIBCBankDocument(raw) { return parseNIBCBankPDF(raw, context: context) }
    if isFidelityInternationalDocument(raw) { return parseFidelityInternationalPDF(raw, context: context) }
    if isFreiburgerKantonalbankDocument(raw) { return parseFreiburgerKantonalbankPDF(raw, context: context) }
    if isVolksbankWienDocument(raw) { return parseVolksbankWienPDF(raw, context: context) }
    if isSimpelDocument(raw) && !isSunriseDocument(raw, tradeOnly: true) { return parseSimpelPDF(raw, context: context) }
    if isAvivaDocument(raw) { return parseAvivaPDF(raw, context: context) }
    if isWealthsimpleDocument(raw) { return parseWealthsimplePDF(raw, context: context) }
    if isThurgauerKantonalbankDocument(raw) { return parseThurgauerKantonalbankPDF(raw, context: context) }
    if isSchwabDocument(raw) { return parseSchwabPDF(raw, context: context) }
    if isAustrianAnadiBankDocument(raw) { return parseAustrianAnadiBankPDF(raw, context: context) }
    if isHargreavesLansdownDocument(raw) { return parseHargreavesLansdownPDF(raw, context: context) }
    if isETradeDocument(raw) { return parseETradePDF(raw, context: context) }
    if isFirstradeDocument(raw) { return parseFirstradePDF(raw, context: context) }
    if isKFintechDocument(raw) { return parseKFintechPDF(raw, context: context) }
    if isAkfBankDocument(raw) { return parseAkfBankPDF(raw, context: context) }
    if isABNAMRODocument(raw) { return parseABNAMROPDF(raw, context: context) }
    if isBarclaysBankIrelandDocument(raw) { return parseBarclaysBankIrelandPDF(raw, context: context) }
    if isCommSecDocument(raw) { return parseCommSecPDF(raw, context: context) }
    if isBondoraCapitalDocument(raw) { return parseBondoraCapitalPDF(raw, context: context) }
    if isDekaBankDocument(raw) { return parseDekaBankPDF(raw, context: context) }
    if isRaiffeisenDocument(raw) { return parseRaiffeisenPDF(raw, context: context) }
    if isDirekt1822BankDocument(raw) { return parseDirekt1822BankPDF(raw, context: context) }
    if isGenoBrokerDocument(raw) { return parseGenoBrokerPDF(raw, context: context) }
    if isOldenburgischeLandesbankDocument(raw) { return parseOldenburgischeLandesbankPDF(raw, context: context) }
    if isUnicreditDocument(raw) { return parseUnicreditPDF(raw, context: context) }
    if isDZBankGroupDocument(raw) { return parseDZBankGroupPDF(raw, context: context) }
    if isEbaseDocument(raw) { return parseEbasePDF(raw, context: context) }
    if let bank = CryptoStatementBank.identify(raw) {
        return parseCryptoStatementPDF(raw, bank: bank, context: context)
    }
    if isSutorBankDocument(raw) { return parseSutorBankPDF(raw, context: context) }
    if isPostfinanceDocument(raw) { return parsePostfinancePDF(raw, context: context) }
    if isQuirinBankDocument(raw) { return parseQuirinBankPDF(raw, context: context) }
    if isErsteBankDocument(raw) { return parseErsteBankPDF(raw, context: context) }
    if isSchelhammerCapitalBankDocument(raw) { return parseSchelhammerCapitalBankPDF(raw, context: context) }
    if isDADATDocument(raw) { return parseDADATPDF(raw, context: context) }
    if isFILFondbankDocument(raw) { return parseFILFondbankPDF(raw, context: context) }
    if isFondsdepotBankDocument(raw) { return parseFondsdepotBankPDF(raw, context: context) }
    if isKeytradeBankDocument(raw) { return parseKeytradeBankPDF(raw, context: context) }
    if isKBCGroupDocument(raw) { return parseKBCGroupPDF(raw, context: context) }
    if isNeonDocument(raw) { return parseNeonPDF(raw, context: context) }
    if isLiechtensteinischeLBDocument(raw) { return parseLiechtensteinischeLBPDF(raw, context: context) }
    if isUBSBankDocument(raw) { return parseUBSBankPDF(raw, context: context) }
    if isZuercherKantonalbankDocument(raw) { return parseZuercherKantonalbankPDF(raw, context: context) }
    if isCreditSuisseDocument(raw) { return parseCreditSuissePDF(raw, context: context) }
    if isHypothekarbankLenzburgDocument(raw) { return parseHypothekarbankLenzburgPDF(raw, context: context) }
    if isBankSLMDocument(raw) { return parseBankSLMPDF(raw, context: context) }
    if isTigerBrokersDocument(raw) { return parseTigerBrokersPDF(raw, context: context) }
    if isSantanderConsumerBankDocument(raw) { return parseSantanderConsumerBankPDF(raw, context: context) }
    if isMLPBankingDocument(raw) { return parseMLPBankingPDF(raw, context: context) }
    if isSwissquoteDocument(raw) { return parseSwissquotePDF(raw, context: context) }
    if isTargobankDocument(raw) { return parseTargobankPDF(raw, context: context) }
    if isSaxoBankDocument(raw) { return parseSaxoBankPDF(raw, context: context) }
    if isArkeaDirectBankDocument(raw) { return parseArkeaDirectBankPDF(raw, context: context) }
    if isFindependentDocument(raw) { return parseFindependentPDF(raw, context: context) }
    if isMorganStanleyDocument(raw) { return parseMorganStanleyPDF(raw, context: context) }
    if isPictetDocument(raw) { return parsePictetPDF(raw, context: context) }
    if isLGTBankDocument(raw) { return parseLGTBankPDF(raw, context: context) }
    if isQuestradeDocument(raw) { return parseQuestradePDF(raw, context: context) }
    if isTrading212Document(raw) { return parseTrading212PDF(raw, context: context) }
    if isWirBankDocument(raw) { return parseWirBankPDF(raw, context: context) }
    if isRevolutDocument(raw) { return parseRevolutPDF(raw, context: context) }
    if isApoBankDocument(raw) { return parseApoBankPDF(raw, context: context) }
    if isSunriseDocument(raw) { return parseSunrisePDF(raw, context: context) }
    if isScorePriorityDocument(raw) { return parseScorePriorityPDF(raw, context: context) }
    if isDreiBankenEDVDocument(raw) { return parseDreiBankenEDVPDF(raw, context: context) }
    if isVanguardGroupEuropeDocument(raw) { return parseVanguardGroupEuropePDF(raw, context: context) }
    if isCetesDirectoDocument(raw) { return parseCetesDirectoPDF(raw, context: context) }
    if isBourseDirectDocument(raw) { return parseBourseDirectPDF(raw, context: context) }
    if isUmweltBankDocument(raw) { return parseUmweltBankPDF(raw, context: context) }
    if isBBVADocument(raw) { return parseBBVAPDF(raw, context: context) }
    if isBoursoBankDocument(raw) { return parseBoursoBankPDF(raw, context: context) }
    if isDirectaSimDocument(raw) { return parseDirectaSimPDF(raw, context: context) }
    if isGladbacherBankDocument(raw) { return parseGladbacherBankPDF(raw, context: context) }
    if isRenaultBankDirektDocument(raw) { return parseRenaultBankDirektPDF(raw, context: context) }
    if isHelloBankDocument(raw) { return parseHelloBankPDF(raw, context: context) }
    if isLimeTradingDocument(raw) { return parseLimeTradingPDF(raw, context: context) }
    if isLibertyVorsorgeDocument(raw) { return parseLibertyVorsorgePDF(raw, context: context) }
    if isWeberbankDocument(raw) { return parseWeberbankPDF(raw, context: context) }
    if isMerkurPrivatBankDocument(raw) { return parseMerkurPrivatBankPDF(raw, context: context) }
    if isVDKBankDocument(raw) { return parseVDKBankPDF(raw, context: context) }
    if isStGallerKantonalbankDocument(raw) { return parseStGallerKantonalbankPDF(raw, context: context) }
    if isAlpianDocument(raw) { return parseAlpianPDF(raw, context: context) }
    if let bank = ContractNoteBank.identify(raw) {
        return parseContractNotePDF(raw, bank: bank, context: context)
    }
    if let bank = PaymentStatementBank.identify(raw) {
        return parsePaymentStatementPDF(raw, bank: bank, context: context)
    }
    if let bank = AdditionalStatementBank.identify(raw) {
        return parseAdditionalStatementPDF(raw, bank: bank, context: context)
    }
    if isOnvistaDocument(raw) { return parseOnvistaPDF(raw, context: context) }
    if isDegiroDocument(raw) { return parseDegiroPDF(raw, context: context) }
    if isDABDocument(raw) { return parseDABPDF(raw, context: context) }
    if isC24Document(raw) { return parseC24PDF(raw, context: context) }
    if isAlpacCapitalDocument(raw) { return parseAlpacCapitalPDF(raw, context: context) }
    if isBank11Document(raw) { return parseBank11PDF(raw, context: context) }
    if isBundesschatzDocument(raw) { return parseBundesschatzPDF(raw, context: context) }
    if isRaisinBankDocument(raw) { return parseRaisinBankPDF(raw, context: context) }
    if isFordMoneyDocument(raw) { return parseFordMoneyPDF(raw, context: context) }
    if isOpenBankDocument(raw) { return parseOpenBankPDF(raw, context: context) }
    if isTradegateDocument(raw) { return parseTradegatePDF(raw, context: context) }
    if isDeutscheBankDocument(raw) { return parseDeutscheBankPDF(raw, context: context) }
    if isN26Document(raw) { return parseN26PDF(raw, context: context) }
    if isFinTechDocument(raw) { return parseFinTechPDF(raw, context: context) }
    if isPostbankDocument(raw) { return parsePostbankPDF(raw, context: context) }
    if isCommerzbankDocument(raw) { return parseCommerzbankPDF(raw, context: context) }
    if isSBrokerDocument(raw) { return parseSBrokerPDF(raw, context: context) }
    if let bank = additionalPDFBank(raw) { return parseAdditionalBankPDF(raw, bank: bank, context: context) }
    var text = normalizePDFLayout(raw).replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\u{00a0}", with: " ")
    let split = "^(\(pdfNumber))\\s*\\n(Ordergeb.hren|Steuern)\\s*\\n([A-Z]{3})\\s*$"
    if let regex = try? NSRegularExpression(pattern: split, options: .anchorsMatchLines) { text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$2 $1 $3") }
    let bank = regexFirst(text, "baader\\s*bank|baaderbank\\.de", options: .caseInsensitive) != nil ? "Baader Bank" : regexFirst(text, "trade\\s*republic", options: .caseInsensitive) != nil ? "Trade Republic" : regexFirst(text, "scalable\\s*capital", options: .caseInsensitive) != nil ? "Scalable Capital" : "PDF (unbekannt)"
    var result = ImportPreview(source: bank)
    do {
        guard bank != "PDF (unbekannt)" else { throw PortfolioIOError.invalid("Kein unterstützter PDF-Anbieter erkannt") }
        if bank == "Trade Republic", let expanded = try parseTradeRepublicExtended(raw, context: context) { return expanded }
        if bank == "Trade Republic" {
            guard regexFirst(text, "^TRADE REPUBLIC BANK GMBH(?:, BRANCH [A-Z]+|, SUCURSAL EN ESPAÑA)?(?: |$)", options: .anchorsMatchLines) != nil else { throw PortfolioIOError.invalid("Trade-Republic-Absenderkopf fehlt") }
            try rejectTradeRepublicCorrections(text)
            try rejectTradeRepublicReinvestment(text)
        } else {
            guard regexFirst(text, "Storno|Stornierung|Reklassifizierung", options: .caseInsensitive) == nil else { throw PortfolioIOError.invalid("Storno/Reklassifizierung benötigt die ursprüngliche Buchung") }
        }
        if bank == "Trade Republic", regexFirst(text, "^VORABPAUSCHALE$", options: .anchorsMatchLines) != nil { try appendTradeRepublicAdvanceTax(text, context: context, result: &result); return result }
        if bank == "Trade Republic", regexFirst(text, "^(?:ABRECHNUNG ZINSEN|ZINSZAHLUNG|INTEREST INVOICE|RESOCONTO INTERESSI MATURATI|RAPPORT D.INTÉRÊTS|INFORME DE INTERESES)$", options: .anchorsMatchLines) != nil { try appendTradeRepublicInterest(text, context: context, result: &result); try finalizeTradeRepublicMetadata(&result, raw: raw); return result }
        if bank == "Trade Republic", regexFirst(text, "^(?:STEUERABRECHNUNG|STEUERLICHE OPTIMIERUNG|AUSSCHÜTTUNG / AUSSCHÜTTUNGSGLEICHER ERTRAG)$", options: .anchorsMatchLines) != nil { try appendTradeRepublicTaxStatement(text, context: context, result: &result); try finalizeTradeRepublicMetadata(&result, raw: raw); return result }
        if bank == "Trade Republic", regexFirst(text, "^STEUERKORREKTUR$", options: .anchorsMatchLines) != nil { try appendTradeRepublicTaxCorrection(text, context: context, result: &result); try finalizeTradeRepublicMetadata(&result, raw: raw); return result }
        if bank == "Baader Bank", regexFirst(text, "^Zeichnung$", options: .anchorsMatchLines) != nil { try appendBaaderSubscription(text, context: context, result: &result); return result }
        if bank == "Baader Bank", regexFirst(text, "^\\s*(?:Spitzenregulierung|Ablauf der Optionsfrist|Obligatorische Barabfindung|Gesamtr.ckzahlung)(?: KOPIE)?\\s*$", options: .anchorsMatchLines) != nil { try appendPDFDividend(text, bank: bank, result: &result, context: context, redemption: true); return result }
        if bank == "Scalable Capital", regexFirst(text, "^\\s*(?:Laufzeitende|Knock Out)\\s*$", options: .anchorsMatchLines) != nil { try appendPDFDividend(text, bank: bank, result: &result, context: context, redemption: true); return result }
        if regexFirst(text, "^\\s*(?:Aussch.ttung|Fondsaussch.ttung|Dividende|Dividendenabrechnung|Zinszahlung|Zinsabrechnung|Ertragsthesaurierung|Kapitalr.ckzahlung|Wahldividende Cash-Anteil|Ertragsgutschrift|Dividendengutschrift)\\b", options: [.anchorsMatchLines, .caseInsensitive]) != nil { try appendPDFDividend(text, bank: bank, result: &result, context: context); if bank == "Trade Republic" { try finalizeTradeRepublicMetadata(&result, raw: raw) }; return result }
        guard regexFirst(text, "Wertpapierabrechnung", options: .caseInsensitive) != nil else { throw PortfolioIOError.invalid("Dieser Dokumenttyp wird noch nicht unterstützt") }
        let isin = try pdfISIN(text), type: String, name: String, shares: String, code: String, date: String
        var gross: String, total: String, refund = "0", securityCurrency: String?, coupon = Decimal.zero, separateFees = Decimal.zero, negativeSettlement = false, bond = false
        var units: [TransactionUnit] = []
        if bank == "Trade Republic" {
            let execution = try pdfMatch(text, "(?:Kauf|Verkauf|BUY|SELL|Kindergeld-Ausf.hrung|Sparplanausf.hrung|Ausf.hrung von (?:Round up|Saveback))\\s+am\\s+([0-9]{2}\\.[0-9]{2}\\.[0-9]{4})(?:,?\\s+(?:um\\s+)?([0-9]{2}:[0-9]{2}(?::[0-9]{2})?))?", "Ausführung")
            type = execution[0].contains("Verkauf") || execution[0].contains("SELL") ? "SELL" : "BUY"; date = try importDate(execution[1] + (execution[2].isEmpty ? "" : " " + execution[2]))
            let line: [String]
            if let stock = regexFirst(text, "^(.+?)\\s+(\(pdfNumber))\\s+Stk\\.?\\s+\(pdfNumber)\\s+([A-Z]{3})\\s+(\(pdfNumber))\\s+\\3\\s*$", options: .anchorsMatchLines) { line = stock }
            else {
                let nominal = try pdfMatch(text, "^(.+?) (\(pdfNumber)) [A-Z]{3} \(pdfNumber) % (\(pdfNumber)) ([A-Z]{3})$", "Nominalposition")
                line = [nominal[0], nominal[1], nominal[2], nominal[4], nominal[3]]; bond = true
            }
            name = line[1]; shares = decimalString(decimalValue(try importNumber(line[2], locale: "de")) / (bond ? 100 : 1)); code = try importCurrency(line[3]); gross = try pdfAmount(line[4])
            let net = try pdfMatch(text, "^GESAMT\\s+(\(pdfNumber))\\s+([A-Z]{3})\\s*$", "Netto", last: true); total = try pdfAmount(net[1]); negativeSettlement = type == "SELL" && net[1].hasPrefix("-"); guard net[2] == code else { throw PortfolioIOError.invalid("Fremdwährungskauf benötigt eine eigene Regel") }
            for line in (text.components(separatedBy: "BUCHUNG").first ?? text).components(separatedBy: "\n") {
                if let optimization = regexFirst(line, "^(?:Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer) Optimierung (\(pdfNumber)) \(code)$"), !optimization[1].hasPrefix("-") { refund = decimalString(decimalValue(refund) + decimalValue(try pdfAmount(optimization[1]))); continue }
                if let interest = regexFirst(line, "^St.ckzinsen (\(pdfNumber)) \(code)$") { coupon = decimalValue(try pdfAmount(interest[1])); continue }
                if let unit = regexFirst(line, "^(Fremdkostenzuschlag|Abwicklungspauschale|Zinssteuer|Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer|(?:Frz\\.|Span\\.)? ?Finanztransaktionssteuer)\\s+(\(pdfNumber))\\s+([A-Z]{3})\\s*$") {
                    guard unit[3] == code else { throw PortfolioIOError.invalid("Kosten in anderer Währung") }; units.append(TransactionUnit(type: unit[1].hasPrefix("Fremd") || unit[1] == "Abwicklungspauschale" ? "FEE" : "TAX", amount: try pdfAmount(unit[2]), currency: code))
                }
            }
            units = try tradeRepublicUnits(text.components(separatedBy: "BUCHUNG").first ?? text, currency: code)
        } else if bank == "Scalable Capital" {
            let execution = try pdfMatch(text, "Ausf.hrung\\s+([0-9]{2}\\.[0-9]{2}\\.[0-9]{4})\\s+([0-9]{2}:[0-9]{2}:[0-9]{2})", "Ausführung"); date = try importDate(execution[1] + " " + execution[2])
            let line = try pdfMatch(text, "^(Kauf|Verkauf)\\s+(.+?)\\s+(\(pdfNumber))\\s+Stk\\.?\\s+\(pdfNumber)\\s+([A-Z]{3})\\s+(\(pdfNumber))\\s+\\4\\s*$", "Wertpapierposition")
            type = line[1] == "Verkauf" ? "SELL" : "BUY"; name = line[2]; shares = try importNumber(line[3], locale: "de"); code = try importCurrency(line[4]); gross = try pdfAmount(line[5])
            let net = try pdfMatch(text, "^(?:Total|Belastung|Gutschrift)\\s+(\(pdfNumber))\\s+([A-Z]{3})\\s*$", "Netto", last: true); total = try pdfAmount(net[1]); guard net[2] == code else { throw PortfolioIOError.invalid("Fremdwährungskauf benötigt eigene Regel") }
            for line in (text.components(separatedBy: "Bitte überprüfen").first ?? text).components(separatedBy: "\n") {
                if let unit = regexFirst(line, "^(Ordergeb.hren|Steuern|Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer|(?:Frz\\.|Span\\.)? ?Finanztransaktionssteuer)\\s+(\(pdfNumber))\\s+([A-Z]{3})\\s*$") { guard unit[3] == code else { throw PortfolioIOError.invalid("Kosten in anderer Währung") }; if unit[1] == "Steuern" && unit[2].hasPrefix("+") { refund = try pdfAmount(unit[2]) } else { units.append(TransactionUnit(type: unit[1].hasPrefix("Order") ? "FEE" : "TAX", amount: try pdfAmount(unit[2]), currency: code)) } }
            }
        } else {
            type = try pdfMatch(text, "Wertpapierabrechnung:\\s*(Kauf|Verkauf)", "Buchungsart")[1] == "Verkauf" ? "SELL" : "BUY"
            let executions = regexMatches(text, "^(?:STK|[A-Z]{3})\\s+[^\\n]+?(\(pdfDay))\\s+([0-9]{2}:[0-9]{2}:[0-9]{2})", options: .anchorsMatchLines)
            guard executions.count <= 1 else { throw PortfolioIOError.invalid("Mehrere Teilausführungen werden noch nicht unterstützt") }
            guard let execution = regexFirst(text, "Handelsdatum\\s+Handelsuhrzeit\\s*\\n(\(pdfDay))\\s+([0-9]{2}:[0-9]{2}:[0-9]{2})") ?? executions.first else { throw PortfolioIOError.invalid("Handelsdatum fehlt") }; date = try importDate(execution[1] + " " + execution[2])
            let position = try baaderPosition(text); shares = position.shares; name = position.name; securityCurrency = position.currency
            let value = try pdfMatch(text, "^Kurswert(?: Umrechnungskurs [A-Z]{3}/[A-Z]{3}: \(pdfNumber))?\\s+([A-Z]{3})\\s+(\(pdfNumber))\\s*$", "Kurswert"); gross = try pdfAmount(value[2]); code = try importCurrency(value[1])
            let net = try pdfMatch(text, "^Zu (?:Lasten|Gunsten) Konto.*?Valuta:\\s*\(pdfDay)\\s+([A-Z]{3})\\s+(\(pdfNumber))\\s*$", "Netto"); total = try pdfAmount(net[2]); guard net[1] == code else { throw PortfolioIOError.invalid("Fremdwährungskauf benötigt eigene Regel") }
            for line in text.components(separatedBy: "\n") {
                if let unit = regexFirst(line, "^(Provision(?: [A-Za-z]+)?|Stamp HongKong|Finanzkommission [A-Za-z]+|Vermittlungsentgelt [A-Za-z]+|Orderentgelt|Handelsplatzgeb.hr|B.rsengeb.hren|Mindermengenzuschlag(?: Finanzen.net)?|(?:Frz\\.|Span\\.)? ?Finanztransaktionssteuer|Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer)\\s+([A-Z]{3})\\s+(\(pdfNumber))\\s*[-+]?\\s*$", options: .caseInsensitive) { guard unit[2] == code else { throw PortfolioIOError.invalid("Kosten in anderer Währung") }; units.append(TransactionUnit(type: regexFirst(unit[1], "steuer|Solidarit", options: .caseInsensitive) != nil ? "TAX" : "FEE", amount: try pdfAmount(unit[3]), currency: code)) }
            }
        }
        if bank == "Baader Bank" {
            if let interest = regexFirst(text, "^St.ckzinsen f.r [0-9]+ Tag\\(e\\).* \(code) (\(pdfNumber))\\s*$", options: .anchorsMatchLines) { gross = decimalString(decimalValue(gross) + decimalValue(try pdfAmount(interest[1]))) }
            if let credit = regexFirst(text, "^Handelsplatzabh.ngige Gutschrift [A-Za-z]+\\s+\(code)\\s+(\(pdfNumber))\\s*-?\\s*$", options: .anchorsMatchLines) {
                let fee = units.filter { $0.type == "FEE" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) } - decimalValue(try pdfAmount(credit[1]))
                guard fee >= 0 else { throw PortfolioIOError.invalid("Gebührenerstattung übersteigt Gebühren; separate Zuordnung erforderlich") }
                units.removeAll { $0.type == "FEE" }; if fee > 0 { units.append(TransactionUnit(type: "FEE", amount: decimalString(fee), currency: code)) }
            }
            if let securityCurrency, securityCurrency != code {
                let quoted = try importNumber(pdfMatch(text, "^Kurswert Umrechnungskurs \(securityCurrency)/\(code): (\(pdfNumber))", "Devisenkurs")[1], locale: "de")
                guard decimalValue(quoted) > 0 else { throw PortfolioIOError.invalid("Ungültiger Wechselkurs") }
                units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: code, forexAmount: decimalString(rounded(decimalValue(gross) * decimalValue(quoted))), forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / decimalValue(quoted), scale: 10))))
            }
        }
        if refund != "0" { total = decimalString(decimalValue(total) - decimalValue(refund)) }
        gross = decimalString(decimalValue(gross) + coupon)
        if negativeSettlement {
            let fees = units.filter { $0.type == "FEE" }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
            guard units.allSatisfy({ $0.type == "FEE" }) && fees - decimalValue(gross) == decimalValue(total) else { throw PortfolioIOError.invalid("Negativer Verkaufserlös nicht vollständig aufgelöst") }
            separateFees = fees; units = []; total = gross
        }
        let charges = units.filter { ["FEE", "TAX"].contains($0.type) }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }, expected = decimalValue(gross) + (type == "BUY" ? charges : -charges)
        guard expected == decimalValue(total) || (bond && abs(expected - decimalValue(total)) <= Decimal(string: "0.01")!) else { throw PortfolioIOError.invalid("Abrechnung nicht vollständig aufgelöst: Brutto, Netto und Kosten passen nicht zusammen") }
        if bond && expected != decimalValue(total) { result.warnings.append("Anleihe: Gedruckte Teilbeträge weichen um höchstens einen Cent ab; Abrechnungsbetrag wird übernommen.") }
        let security = try importSecurity(&result, context, name: name, isin: isin, currency: securityCurrency ?? code)
        try appendImportTransaction(&result, context, type: type, date: date, amount: total, currency: code, shares: shares, securityID: security.id, units: units, note: bank + " · Wertpapierabrechnung")
        if refund != "0" { try appendImportTransaction(&result, context, type: "TAX_REFUND", date: bank == "Trade Republic" ? date : String(date.prefix(10)) + "T00:00:00", amount: refund, currency: code, shares: shares, securityID: security.id, note: bank + " · Steuererstattung") }
        if separateFees > 0 { try appendImportTransaction(&result, context, type: "FEES", date: date, amount: decimalString(separateFees), currency: code, shares: shares, securityID: security.id, note: bank + " · Separates Entgelt") }
        if bank == "Trade Republic" { try finalizeTradeRepublicMetadata(&result, raw: raw) }
    } catch {
        if bank == "Trade Republic" { result = ImportPreview(source: bank) }
        result.errors.append(error.localizedDescription)
    }
    return result
}

private func appendPDFDividend(_ text: String, bank: String, result: inout ImportPreview, context: ImportContext, redemption: Bool = false) throws {
    let isin = try pdfISIN(text), name: String, shares: String, securityCurrency: String, code: String, date: String
    var net: String, refund = Decimal.zero
    let taxRefund = bank == "Baader Bank" && regexFirst(text, "^Nominale ISIN: .* Thesaurierung brutto$", options: .anchorsMatchLines) != nil
    var gross: String, units: [TransactionUnit] = []
    if bank == "Trade Republic" {
        let line = try tradeRepublicDividendPosition(text)
        name = line[1]; shares = try importNumber(line[2], locale: "de"); securityCurrency = try importCurrency(line[3]); let foreign = try pdfAmount(line[4])
        let total = try pdfMatch(text, "^GESAMT\\s+(\(pdfNumber))\\s+([A-Z]{3})\\s*$", "Netto", last: true); net = try pdfAmount(total[1]); code = try importCurrency(total[2]); gross = foreign
        date = try importDate(pdfMatch(text, "^\\S+\\s+(\(pdfDay))\\s+\(pdfNumber)\\s+\(code)\\s*$", "Valuta")[1])
        if code != securityCurrency {
            let fx = try pdfMatch(text, "^Zwischensumme\\s+(\(pdfNumber))\\s+(?:\(code)/\(securityCurrency)|\(securityCurrency)/\(code))\\s+(\(pdfNumber))\\s+\(code)\\s*$", "Währungsumrechnung")
            let rate = rounded(1 / decimalValue(try importNumber(fx[1], locale: "de")), scale: 10); gross = decimalString(rounded(decimalValue(foreign) * rate))
            units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: code, forexAmount: foreign, forexCurrency: securityCurrency, exchangeRate: decimalString(rate)))
        }
        for line in (text.components(separatedBy: "BUCHUNG").first ?? text).components(separatedBy: "\n") {
            if let optimization = regexFirst(line, "^(?:Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer) Optimierung\\s+(\(pdfNumber))\\s+\(code)\\s*$"), !optimization[1].hasPrefix("-") { refund += decimalValue(try pdfAmount(optimization[1])); continue }
            guard let unit = regexFirst(line, "^(Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer|Quellensteuer(?: DE f.r US-Emittent)?|Fremdkostenzuschlag|Fremde Spesen)\\s+(?:\(pdfNumber)\\s+[A-Z]{3}/[A-Z]{3}\\s+)?(\(pdfNumber))\\s+([A-Z]{3})\\s*$") else { continue }
            let amount = try pdfAmount(unit[2])
            if unit[3] == code { units.append(TransactionUnit(type: unit[1].hasPrefix("Fremd") || unit[1] == "Abwicklungspauschale" ? "FEE" : "TAX", amount: amount, currency: code)) }
            else { guard let fx = units.first(where: { $0.type == "GROSS_VALUE" && $0.forexCurrency == unit[3] }), let rate = fx.exchangeRate else { throw PortfolioIOError.invalid("Steuerumrechnung nicht belegt") }; units.append(TransactionUnit(type: unit[1].hasPrefix("Fremd") || unit[1] == "Abwicklungspauschale" ? "FEE" : "TAX", amount: decimalString(rounded(decimalValue(amount) * decimalValue(rate))), currency: code, forexAmount: amount, forexCurrency: unit[3], exchangeRate: rate)) }
        }
        units = units.filter { $0.type == "GROSS_VALUE" } + (try tradeRepublicUnits(text.components(separatedBy: "BUCHUNG").first ?? text, currency: code, gross: units.first { $0.type == "GROSS_VALUE" }))
    } else if bank == "Scalable Capital" {
        name = try pdfMatch(text, "^Berechtigtes\\s*Wertpapier\\s+(.+)$", "Wertpapiername")[1].trimmingCharacters(in: .whitespaces)
        shares = try importNumber(pdfMatch(text, "^Berechtigte Anzahl\\s+(\(pdfNumber))\\s*$", "Stückzahl")[1], locale: "de")
        let booking = try pdfMatch(text, "^(\(pdfDay))\\s+(\(pdfDay))\\s+Gutschrift\\s+(\(pdfNumber))\\s+([A-Z]{3})\\s+\(pdfNumber)\\s+(\(pdfNumber))\\s+([A-Z]{3})\\s*$", "Gutschrift")
        date = try importDate(booking[redemption ? 1 : 2]); securityCurrency = try importCurrency(booking[4]); code = try importCurrency(booking[6]); gross = try pdfAmount(booking[5])
        net = try pdfAmount(pdfMatch(text, "^Gesamtbetrag\\s+(\(pdfNumber))\\s+\(code)\\s*$", "Gesamtbetrag")[1])
        if code != securityCurrency { let quoted = try importNumber(pdfMatch(text, "^\(securityCurrency) / \(code)\\s+(\(pdfNumber))\\s*$", "Währungsumrechnung")[1], locale: "de"), rate = rounded(1 / decimalValue(quoted), scale: 10), foreign = rounded(decimalValue(gross) * decimalValue(quoted)); units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: code, forexAmount: decimalString(foreign), forexCurrency: securityCurrency, exchangeRate: decimalString(rate))) }
        for line in (text.components(separatedBy: "Bitte beachten").first ?? text).components(separatedBy: "\n") {
            if let unit = regexFirst(line, "^(Ausl.ndische Quellensteuer|Quellensteuer|Steuern|Kapitalertrags?steuer|Solidarit.tszuschlag|Kirchensteuer)\\s+(\(pdfNumber))\\s+([A-Z]{3})\\s*$") { guard unit[3] == code else { throw PortfolioIOError.invalid("Steuer in anderer Währung") }; units.append(TransactionUnit(type: "TAX", amount: try pdfAmount(unit[2]), currency: code)) }
        }
    } else {
        let position = try baaderPosition(text); shares = position.shares; name = position.name; securityCurrency = position.currency
        let booking = try pdfMatch(text, "^Zu Gunsten Konto.*?Valuta:\\s*(\(pdfDay))\\s+([A-Z]{3})\\s+(\(pdfNumber))\\s*$", "Gutschrift")
        date = try importDate(booking[1]); code = try importCurrency(booking[2]); net = try pdfAmount(booking[3]); gross = try pdfAmount(pdfMatch(text, "^\(taxRefund ? "Steuerliquidit.t" : "Bruttobetrag")\\s+\(code)\\s+(\(pdfNumber))\\s*$", "Bruttobetrag")[1])
        if code != securityCurrency { let foreign = try pdfAmount(pdfMatch(text, "^Bruttobetrag\\s+\(securityCurrency)\\s+(\(pdfNumber))\\s*$", "Fremdwährungsbetrag")[1]), quoted = try importNumber(pdfMatch(text, "^Umrechnungskurs:\\s+(?:\(code)/\(securityCurrency)|\(securityCurrency)/\(code))\\s+(\(pdfNumber))\\s*$", "Wechselkurs")[1], locale: "de"); units.append(TransactionUnit(type: "GROSS_VALUE", amount: gross, currency: code, forexAmount: foreign, forexCurrency: securityCurrency, exchangeRate: decimalString(rounded(1 / decimalValue(quoted), scale: 10)))) }
        for line in text.components(separatedBy: "\n") {
            if let unit = regexFirst(line, "^(Geb.hren extern ADR|Kapitalertrags?steuer|Kirchensteuer|Solidarit.tszuschlag|(?:[A-Z]{2}-)?Quellensteuer)\\s+([A-Z]{3})\\s+(\(pdfNumber))\\s*-?\\s*$", options: .caseInsensitive) { guard unit[2] == code else { throw PortfolioIOError.invalid("Steuer in anderer Währung") }; units.append(TransactionUnit(type: unit[1].hasPrefix("Geb") ? "FEE" : "TAX", amount: try pdfAmount(unit[3]), currency: code)) }
        }
    }
    if refund > 0 { net = decimalString(decimalValue(net) - refund) }
    let charges = units.filter { ["TAX", "FEE"].contains($0.type) }.reduce(Decimal.zero) { $0 + decimalValue($1.amount) }
    if bank == "Trade Republic", let index = units.firstIndex(where: { $0.type == "GROSS_VALUE" }) {
        gross = decimalString(decimalValue(net) + charges)
        if decimalValue(units[index].amount) != decimalValue(gross) {
            let adjusted = adjustedPDFGrossUnit(units.remove(at: index), gross: gross)
            units.append(adjusted)
        }
    }
    guard decimalValue(gross) - charges == decimalValue(net) else { throw PortfolioIOError.invalid("Dividendenabrechnung nicht vollständig aufgelöst") }
    let security = try importSecurity(&result, context, name: name, isin: isin, currency: securityCurrency)
    try appendImportTransaction(&result, context, type: redemption ? "SELL" : taxRefund ? "TAX_REFUND" : "DIVIDENDS", date: date, amount: net, currency: code, shares: shares, securityID: security.id, units: taxRefund ? [] : units, note: bank + " · Dividende")
    if refund > 0 {
        var refundUnits: [TransactionUnit] = []
        if let fx = units.first(where: { $0.type == "GROSS_VALUE" }), let rate = fx.exchangeRate { refundUnits = [TransactionUnit(type: "GROSS_VALUE", amount: decimalString(refund), currency: code, forexAmount: decimalString(rounded(refund / decimalValue(rate), mode: .bankers)), forexCurrency: fx.forexCurrency, exchangeRate: rate)] }
        try appendImportTransaction(&result, context, type: "TAX_REFUND", date: date, amount: decimalString(refund), currency: code, shares: shares, securityID: security.id, units: refundUnits, note: bank + " · Steueroptimierung")
    }
}

// Mehrzeilige Positionslayouts ab 2024; ISIN und Buchungsfelder bleiben getrennt.
private func tradeRepublicDividendPosition(_ text: String) throws -> [String] {
    if let line = regexFirst(text, "^(.+?)\\s+(\(pdfNumber))\\s+(?:Stk\\.?|St.cke)\\s+\(pdfNumber)\\s+([A-Z]{3})\\s+(\(pdfNumber))\\s+\\3\\s*$", options: .anchorsMatchLines) { return line }
    let lines = text.components(separatedBy: "\n")
    guard let index = lines.firstIndex(where: { $0.hasPrefix("POSITION ANZAHL") && ($0.contains("ERTRAG") || $0.contains("Ertrag")) }), lines.count > index + 2 else { throw PortfolioIOError.invalid("Dividendenposition fehlt") }
    let name = lines[index + 1].replacingOccurrences(of: "\\s+\(pdfNumber)\\s+[A-Z]{3}\\s*$", with: "", options: .regularExpression)
    let qty = try pdfMatch(lines[index + 2], "^(?:[A-Z]{2}[A-Z0-9]{9}[0-9]\\s+)?(\(pdfNumber))\\s+St.cke\\s+\(pdfNumber)\\s+([A-Z]{3})\\s*$", "Dividendenstückzahl")
    let gross = try pdfMatch(text, "^GESAMT\\s+(\(pdfNumber))\\s+\(qty[2])\\s*$", "Bruttodividende")[1]
    return ["", name, qty[1], qty[2], gross]
}

// Entspricht ExtractorUtils.fixGrossValue und Transaction.Unit-Rundungstoleranz.
func adjustedPDFGrossUnit(_ unit: TransactionUnit, gross: String) -> TransactionUnit {
    var result = unit; result.amount = gross
    guard let foreign = unit.forexAmount, let rate = unit.exchangeRate else { return result }
    let amount = decimalValue(gross) * 100, forex = decimalValue(foreign) * 100, exchange = decimalValue(rate)
    guard exchange > 0 else { return result }
    let lower = rounded((exchange - Decimal(string: "0.003")!) * forex, scale: 0), upper = rounded((exchange + Decimal(string: "0.003")!) * forex, scale: 0)
    let reverseLower = rounded((amount - 1) / exchange, scale: 0, mode: .bankers), reverseUpper = rounded((amount + 1) / exchange, scale: 0, mode: .bankers)
    if !(lower...upper).contains(amount) && !(reverseLower...reverseUpper).contains(forex) { result.forexAmount = decimalString(rounded(amount / exchange, scale: 0, mode: .bankers) / 100) }
    return result
}
