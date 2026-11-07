import ImportKit
// SPDX-License-Identifier: EPL-1.0
import Foundation
import PortfolioCore

func appendFinTechReinvestmentFee(_ text: String, context: ImportContext, result: inout ImportPreview) throws {
    let positions = regexMatches(text, "^([A-Z0-9]{6}) ([A-Z]{2}[A-Z0-9]{9}[0-9]) (.+) (\(pdfNumber))$", options: .anchorsMatchLines)
    let fees = regexMatches(text, "^für die neu eingebuchten Stücke Stamp Duty i\\.H\\.v\\. (\(pdfNumber)) EUR fällig\\.$", options: .anchorsMatchLines)
    let dates = regexMatches(text, "^Diese wurde Ihrem Konto mit Valuta (\(pdfDay)) belastet\\.$", options: .anchorsMatchLines)
    guard regexMatches(text, "^Stamp Duty aus Dividenden-Reinvestment$", options: .anchorsMatchLines).count == 1,
          positions.count == 1, fees.count == 1, dates.count == 1 else {
        throw PortfolioIOError.invalid("Flatex: the reinvestment fee needs one position, explicit EUR debit and value date.")
    }
    let shares = try importNumber(positions[0][4], locale: "de")
    let fee = try importNumber(fees[0][1], locale: "de", precision: 2)
    guard decimalValue(shares) > 0, decimalValue(shares) <= 10_000_000_000,
          decimalValue(fee) > 0, decimalValue(fee) <= 10_000_000_000 else {
        throw PortfolioIOError.invalid("Flatex: the reinvestment quantity and fee must be positive and within the supported range.")
    }
    for line in text.components(separatedBy: "\n") where regexFirst(line, "\(pdfNumber) [A-Z]{3}(?: |$)") != nil {
        guard line == fees[0][0] else {
            throw PortfolioIOError.invalid("Flatex: unrecognized monetary field on the reinvestment fee statement.")
        }
    }
    let security = try importSecurity(&result, context, name: positions[0][3], isin: positions[0][2],
                                      wkn: positions[0][1], currency: "EUR")
    try appendImportTransaction(&result, context, type: "FEES", date: try importDate(dates[0][1]),
                                amount: fee, currency: "EUR", shares: shares, securityID: security.id)
}
