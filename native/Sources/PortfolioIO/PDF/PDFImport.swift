// SPDX-License-Identifier: EPL-1.0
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
    return parseLegacyBrokerPDF(raw, context: context)
}

// Matches ExtractorUtils.fixGrossValue and the rounding tolerance of Transaction.Unit.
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
