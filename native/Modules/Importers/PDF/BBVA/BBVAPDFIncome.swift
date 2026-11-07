import ImportKit
import Foundation
import PortfolioCore

func appendBBVAIncome(_ lines: BBVALines, context: ImportContext, preview: inout ImportPreview) throws {
    let isin = try lines.one("^CODIGO CUENTA VALOR VALOR \\((" + bbvaISIN + ")\\).*$")[1]
    let position = try lines.one(#"^[0-9]+ [0-9]+ [0-9]+ [0-9]+ (.+) ([0-9]{2}/[0-9]{2}/[0-9]{4}) ("# + bbvaNumber + ") ([A-Z]{3})/([A-Z]{3})$")
    let fx = try BBVAConversion(position[3], foreign: position[4], local: position[5])
    let perShare = try lines.one("^(" + bbvaNumber + ") (" + bbvaNumber + ") " + fx.foreign + " (" + bbvaNumber + ") " + fx.foreign + "$")
    let sourceGross = try lines.one("^IMPORTE EFECTIVO " + fx.foreign + " (" + bbvaNumber + ") (" + bbvaNumber + ") (" + bbvaNumber + ")$")
    let foreignTax = try bbvaValue(lines.one("^RETENCION EN ORIGEN " + fx.foreign + " -(" + bbvaNumber + ")$")[1])
    let sourceNet = try bbvaValue(lines.one("^SUBTOTAL EN ORIGEN " + fx.foreign + " (" + bbvaNumber + ")$")[1])
    let convertedGross = try bbvaIncomeConversion(lines, concept: "IMPORTE EFECTIVO", fx: fx)
    let convertedNet = try bbvaIncomeConversion(lines, concept: "SUBTOTAL EN ORIGEN", fx: fx)
    let withholding = try lines.one("^RETENCION " + fx.local + " (" + bbvaNumber + ") (" + bbvaNumber + ")% -(" + bbvaNumber + ")$")
    let commission = try bbvaValue(lines.one("^COMISION BANCARIA Mínimo " + fx.local + " -(" + bbvaNumber + ")$")[1])
    let vat = try lines.one(#"^I\. V\. A\. % S/comisión bancaria "# + fx.local + " (" + bbvaNumber + ") (" + bbvaNumber + ")% -(" + bbvaNumber + ")$")
    let totalCosts = try bbvaValue(lines.one("^IMPORTE TOTAL GASTOS " + fx.local + " (" + bbvaNumber + ")$")[1])
    let net = try bbvaValue(lines.one("^IMPORTE TOTAL " + fx.local + " (" + bbvaNumber + ")$")[1])

    let shares = try bbvaValue(perShare[1], precision: 8)
    let unitGross = try bbvaValue(perShare[2], precision: 8)
    let unitNet = try bbvaValue(perShare[3], precision: 8)
    let forex = try bbvaValue(sourceGross[3])
    let localTax = try bbvaValue(withholding[3])
    let vatAmount = try bbvaValue(vat[3])
    let convertedTax = fx.convert(foreignTax)
    guard shares > 0, forex > 0, net >= 0, rounded(shares * unitGross) == forex,
          rounded(shares * unitNet) == sourceNet, forex - foreignTax == sourceNet,
          try bbvaValue(sourceGross[1], precision: 8) == shares,
          try bbvaValue(sourceGross[2], precision: 8) == unitGross,
          convertedGross.forex == forex, convertedNet.forex == sourceNet,
          convertedGross.local - convertedTax == convertedNet.local,
          try bbvaValue(withholding[1]) == convertedNet.local,
          try rounded(convertedNet.local * bbvaValue(withholding[2], precision: 8) / 100) == localTax,
          try bbvaValue(vat[1]) == commission,
          try rounded(commission * bbvaValue(vat[2], precision: 8) / 100) == vatAmount,
          totalCosts == commission, convertedNet.local - localTax - commission - vatAmount == net else {
        throw bbvaError("Ausschüttung, Abgaben und Abrechnungsbetrag stimmen nicht überein.")
    }
    let security = try bbvaSecurity(position[1], isin: isin, fx: fx, context: context, preview: &preview)
    let foreignSecurity = security.currency == fx.foreign
    var units = foreignSecurity ? [fx.unit("GROSS_VALUE", local: convertedGross.local, foreign: forex)] : []
    units.append(foreignSecurity ? fx.unit("TAX", local: convertedTax, foreign: foreignTax)
        : TransactionUnit(type: "TAX", amount: decimalString(convertedTax), currency: fx.local))
    units += [
        TransactionUnit(type: "TAX", amount: decimalString(localTax), currency: fx.local),
        TransactionUnit(type: "FEE", amount: decimalString(commission), currency: fx.local),
        TransactionUnit(type: "FEE", amount: decimalString(vatAmount), currency: fx.local),
    ]
    try appendImportTransaction(&preview, context, type: "DIVIDENDS", date: bbvaDate(position[2]),
        amount: decimalString(net), currency: fx.local, shares: decimalString(shares), securityID: security.id, units: units)
}

private func bbvaIncomeConversion(_ lines: BBVALines, concept: String, fx: BBVAConversion) throws -> (local: Decimal, forex: Decimal) {
    let row = try lines.one("^CONTRAVALOR " + fx.local + " " + concept + " " + fx.local
        + " (" + bbvaNumber + ") (" + bbvaNumber + ") (" + bbvaNumber + ")$")
    let forex = try bbvaValue(row[1])
    let printedRate = try bbvaValue(row[2], precision: 8)
    let local = try bbvaValue(row[3])
    guard fx.convert(forex) == local, rounded(forex * printedRate) == local else {
        throw bbvaError("Der ausgewiesene Währungsgegenwert ist widersprüchlich.")
    }
    return (local, forex)
}

func appendBBVACustody(_ lines: BBVALines, context: ImportContext, preview: inout ImportPreview) throws {
    let period = try lines.one(#"^COD\. CUENTA VALOR: .* PERÍODO LIQUIDACIÓN: ([0-9]{2}/[0-9]{2}/[0-9]{2}) - ([0-9]{2}/[0-9]{2}/[0-9]{2}) N° FACTURA: .+$"#)
    let date = try bbvaDate(period[2])
    let commission = try bbvaValue(lines.one("^COMISION BANCARIA (" + bbvaNumber + ")$")[1])
    let vat = try lines.one(#"^I\. V\. A\. ("# + bbvaNumber + ") % S/comisión bancaria (" + bbvaNumber + ")$")
    let vatRate = try bbvaValue(vat[1], precision: 8) / 100
    let vatAmount = try bbvaValue(vat[2])
    let total = try bbvaValue(lines.one("^IMPORTE TOTAL (" + bbvaNumber + ")$")[1])
    let pattern = "^(.+) [TN] (" + bbvaNumber + ") ([A-Z]{3}) (" + bbvaNumber + ") (" + bbvaNumber + ") Mínimo (" + bbvaNumber + ")$"
    let positions = lines.rows.compactMap { regexFirst($0, pattern) }
    guard try bbvaDate(period[1]) <= date, lines.rows.contains(where: { $0.hasSuffix("APLICADO EN EUROS") }),
          !positions.isEmpty, commission > 0, rounded(commission * vatRate) == vatAmount,
          commission + vatAmount == total, Set(positions.map { $0[1] }).count == positions.count else {
        throw bbvaError("Die EUR-Depotgebühren oder ihre Steuersumme sind nicht eindeutig.")
    }
    var feeSum = Decimal.zero
    var taxSum = Decimal.zero
    for row in positions {
        let fx = try BBVAConversion(row[4], foreign: row[3], local: "EUR")
        let position = try bbvaValue(row[2])
        let fee = try bbvaValue(row[6])
        let tax = rounded(fee * vatRate)
        guard position > 0, fee > 0, try fx.convert(position) == bbvaValue(row[5]) else {
            throw bbvaError("Die Depotgebührenzeile enthält einen widersprüchlichen Gegenwert.")
        }
        let amount = fee + tax
        let security = try bbvaSecurity(row[1], isin: nil, fx: fx, context: context, preview: &preview)
        let units = security.currency == fx.foreign
            ? [fx.unit("GROSS_VALUE", local: amount, foreign: rounded(amount * fx.quote))] : []
        try appendImportTransaction(&preview, context, type: "FEES", date: date, amount: decimalString(amount),
            currency: "EUR", securityID: security.id, units: units)
        feeSum += fee
        taxSum += tax
    }
    guard feeSum == commission, taxSum == vatAmount else {
        throw bbvaError("Die einzelnen Depotgebühren stimmen nicht mit der Gesamtabrechnung überein.")
    }
}
