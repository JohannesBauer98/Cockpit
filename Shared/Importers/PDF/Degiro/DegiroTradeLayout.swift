import ImportKit
// SPDX-License-Identifier: EPL-1.0
// Layout patterns adapted from DegiroPDFExtractor.addDepotStatementTransactions in PP 0.90.0.
import Foundation

struct DegiroTradeLayout: Sendable {
  let id: String
  let expression: NSRegularExpression
  let accountFromHeader: Bool
  let sharesFromNetLocale: Bool
  let usesPrintedGross: Bool

  init(
    _ id: String, _ pattern: String, accountFromHeader: Bool = false,
    sharesFromNetLocale: Bool = false, usesPrintedGross: Bool = false
  ) {
    self.id = id
    self.expression = try! NSRegularExpression(pattern: pattern)
    self.accountFromHeader = accountFromHeader
    self.sharesFromNetLocale = sharesFromNetLocale
    self.usesPrintedGross = usesPrintedGross
  }

  func fields(in line: String) -> [String: String]? {
    let source = line as NSString
    guard
      let match = expression.firstMatch(
        in: line, range: NSRange(location: 0, length: source.length))
    else { return nil }
    var result: [String: String] = [:]
    for key in [
      "date", "time", "name", "isin", "shares", "currency", "fee", "currencyFee", "amount",
      "netSign", "currencyAccount", "amountFx", "gross", "exchangeRate", "fxFee",
    ] {
      let range = match.range(withName: key)
      if range.location != NSNotFound { result[key] = source.substring(with: range) }
    }
    return result
  }

  static let layouts: [Self] = [
    .init(
      "documentContext-withoutExchangeRate-withFee-withStockExchangePlace",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} [\w]{4} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} (?<currency>[\w]{3}) (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} (0[\.,]0000 )?0[\.,]00 \-(?<fee>[\.,'’\d\s]+[\.|,][\d]{2}) (?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2})$"#,
      accountFromHeader: true, sharesFromNetLocale: true),
    .init(
      "documentContext-withoutExchangeRate-withFee-withoutStockExchangePlace",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} (?<currency>[\w]{3}) (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} (0[\.,]0000 )?0[\.,]00 \-(?<fee>[\.,'’\d\s]+[\.|,][\d]{2}) (?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2})$"#,
      accountFromHeader: true, sharesFromNetLocale: true),
    .init(
      "documentContext-withoutExchangeRate-withoutFee-withStockExchangePlace",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} [\w]{4} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} (?<currency>[\w]{3}) (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} (0[\.,]0000 )?0[\.,]00 (?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2})$"#,
      accountFromHeader: true, sharesFromNetLocale: true),
    .init(
      "documentContext-withoutExchangeRate-withoutFee-withoutStockExchangePlace",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} (?<currency>[\w]{3}) (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} (0[\.,]0000 )?0[\.,]00 (?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2})$"#,
      accountFromHeader: true, sharesFromNetLocale: true),
    .init(
      "documentContext-withExchangeRate-withAutoFxFee-withFee-withStockExchangePlace",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} [\w]{4} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} (?<currency>[\w]{3}) (\-)?(?<amountFx>[\.,'’\d\s]+[\.|,][\d]{2}) [\w]{3} (\-)?(?<gross>[\.,'’\d\s]+[\.|,][\d]{2}) (?<exchangeRate>[\.,'’\d]+[\.|,][\d]{1,4}) \-(?<fxFee>[\.,'’\d\s]+[\.|,][\d]{2}) \-(?<fee>[\.,'’\d\s]+[\.|,][\d]{2}) (?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2})$"#,
      accountFromHeader: true, sharesFromNetLocale: true, usesPrintedGross: true),
    .init(
      "documentContext-withExchangeRate-withAutoFxFee-withStockExchangePlace",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} [\w]{4} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} (?<currency>[\w]{3}) (\-)?(?<amountFx>[\.,'’\d\s]+[\.|,][\d]{2}) [\w]{3} (\-)?(?<gross>[\.,'’\d\s]+[\.|,][\d]{2}) (?<exchangeRate>[\.,'’\d]+[\.|,][\d]{1,4}) \-(?<fxFee>[\.,'’\d\s]+[\.|,][\d]{2}) (?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2})$"#,
      accountFromHeader: true, sharesFromNetLocale: true, usesPrintedGross: true),
    .init(
      "documentContext-withExchangeRate-withoutFee-withoutStockExchangePlace",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} (?<currency>[\w]{3}) (\-)?(?<amountFx>[\.,'’\d\s]+[\.|,][\d]{2}) [\w]{3} (\-)?(?<gross>[\.,'’\d\s]+[\.|,][\d]{2}) (?<exchangeRate>[\.,'’\d]+[\.|,][\d]{1,4}) 0[\.,]00 (?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2})$"#,
      accountFromHeader: true, sharesFromNetLocale: true, usesPrintedGross: true),
    .init(
      "withExchangeRate-withFee-withoutStockExchangePlace",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} ([\s]+)?(?<shares>[\-\.,'’\d]+) [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} (?<currency>[\w]{3}) (\-)?(?<amountFx>[\.,'’\d\s]+[\.|,][\d]{2}) [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} (?<exchangeRate>[\.,'’\d\s]+[\.|,][\d]{1,4}) (?<currencyFee>[\w]{3}) (\-)?(?<fee>[\.,'’\d\s]+[\.|,][\d]{2}) ([\s]+)?(?<currencyAccount>[\w]{3}) (?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2})([\s]+)?$"#
    ),
    .init(
      "withExchangeRate-withoutFee-withStockExchangePlace",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} [\w]{4} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} [\w]{3}.* (\-)?(?<amountFx>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currency>[\w]{3}).* (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (?<exchangeRate>[\.,'’\d\s]+[\.|,][\d]{1,4}) ([\s]+)?(?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currencyAccount>[\w]{3})([\s]+)?$"#
    ),
    .init(
      "withExchangeRate-withFee-withoutStockExchangePlace - <currency> <amount>",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} [\w]{3} (\-)?(?<amountFx>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currency>[\w]{3}).* (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (?<exchangeRate>[\.,'’\d\s]+[\.|,][\d]{1,4})( )?(\-)?(?<fee>[\.,'’\d\s]*[\.|,]?[\d]{0,2}) (?<currencyFee>[\w]{3}) ([\s]+)?(?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currencyAccount>[\w]{3})([\s]+)?$"#
    ),
    .init(
      "withExchangeRate-withoutFee-withoutStockExchangePlace - <currency> <amount>",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} ([\s]+)?(?<shares>[\-\.,'’\d]+) [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} (?<currency>[\w]{3}) (\-)?(?<amountFx>[\.,'’\d\s]+[\.|,][\d]{2}) [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} (?<exchangeRate>[\.,'’\d\s]+[\.|,][\d]{1,4}) ([\s]+)?(?<currencyAccount>[\w]{3}) (?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2})([\s]+)?$"#
    ),
    .init(
      "withExchangeRate-withoutFee-withoutStockExchangePlace - <amount> <currency>",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} [\w]{3} (\-)?(?<amountFx>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currency>[\w]{3}) (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (?<exchangeRate>[\.,'’\d\s]+[\.|,][\d]{1,4}) ([\s]+)?(?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currencyAccount>[\w]{3})([\s]+)?$"#
    ),
    .init(
      "withExchangeRate-withFee-withStockExchangePlace - <amount> <currency>",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} [\w]{4} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,]?[\d]{0,6} [\w]{3} (\-)?(?<amountFx>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currency>[\w]{3}) (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (?<exchangeRate>[\.,'’\d\s]+[\.|,][\d]{1,4}) (\-)?(?<fee>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currencyFee>[\w]{3}) ([\s]+)?(?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currencyAccount>[\w]{3})([\s]+)?$"#
    ),
    .init(
      "withoutExchangeRate-withoutFeeColumn-withoutStockExchangePlace - <amount> <currency>",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,]?[\d]{0,6} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} (?<currency>[\w]{3}) [\w]{3} (?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2}) [\w]{3}([\s]+)?$"#
    ),
    .init(
      "withoutExchangeRate-withoutFee-withoutStockExchangePlace - <amount> <currency>",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} ([\s]+)?(?<shares>[\-\.,'’\d]+) [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} ([\s]+)?(?<currency>[\w]{3}) (?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2})([\s]+)?$"#
    ),
    .init(
      "withoutExchangeRate-withoutFee-withoutStockExchangePlace - <currency> <amount>",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} ([\s]+)?(?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|\,][\d]{2}) (?<currency>[\w]{3})([\s]+)?$"#
    ),
    .init(
      "withoutExchangeRate-withFee-withoutStockExchangePlace - <amount> <currency>",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} ([\s]+)?(?<shares>[\-\.,'’\d]+) [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} (?<currencyFee>[\w]{3}) (\-)?(?<fee>[\.,'’\d\s]+[\.|,][\d]{2}) ([\s]+)?(?<currency>[\w]{3}) (?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2})([\s]+)?$"#
    ),
    .init(
      "withoutExchangeRate-withFee-withoutStockExchangePlace - <currency> <amount>",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (\-)?(?<fee>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currencyFee>[\w]{3}) ([\s]+)?(?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currency>[\w]{3})([\s]+)?$"#
    ),
    .init(
      "withoutExchangeRate-withFee-withStockExchangePlace",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} [\w]{4} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,]?[\d]{0,6} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3}( )?(\-)?(?<fee>[\.,'’\d\s]*[\.|,]?[\d]{0,2}) (?<currencyFee>[\w]{3}) ([\s]+)?(?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currency>[\w]{3})([\s]+)?$"#
    ),
    .init(
      "withoutExchangeRate-withoutFee-withStockExchangePlace",
      #"^(?<date>[\d]{2}\-[\d]{2}\-[\d]{4}) (?<time>[\d]{2}:[\d]{2}) (?<name>.*) (?<isin>[A-Z]{2}[A-Z0-9]{9}[0-9]) [\w]{3} [\w]{4} ([\s]+)?(?<shares>[\-\.,'’\d]+) (\-)?[\.,'’\d\s]+[\.|,][\d]{2,6} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} (\-)?[\.,'’\d\s]+[\.|,][\d]{2} [\w]{3} ([\s]+)?(?<netSign>-)?(?<amount>[\.,'’\d\s]+[\.|,][\d]{2}) (?<currency>[\w]{3})([\s]+)?$"#
    ),
  ]
}
