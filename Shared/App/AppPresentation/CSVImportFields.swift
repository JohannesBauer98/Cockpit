import PortfolioCore

package let csvColumns: [(String, String)] = [
  ("date", "Datum"), ("type", "Typ"), ("amount", "Betrag"), ("currency", "Währung"),
  ("security", "Wertpapier"), ("isin", "ISIN"), ("ticker", "Ticker"), ("shares", "Stück"),
  ("fee", "Gebühren"), ("tax", "Steuern"), ("owner", "Konto/Depot"), ("note", "Notiz"),
  ("gross", "Bruttobetrag"), ("currencyGross", "Bruttowährung"), ("exchangeRate", "Wechselkurs"),
  ("account", "Konto"), ("account2nd", "Gegenkonto"),
  ("portfolio", "Depot"), ("portfolio2nd", "Gegendepot"),
]

package let positionCSVFields = [
    ("date", "Datum"), ("time", "Uhrzeit"), ("isin", "ISIN"), ("wkn", "WKN"),
    ("ticker", "Ticker-Symbol"), ("name", "Wertpapiername"), ("value", "Wert"),
    ("currency", "Währung"), ("shares", "Stück"), ("note", "Notiz"),
    ("gross", "Bruttobetrag"), ("currencyGross", "Währung Bruttobetrag"),
    ("exchangeRate", "Wechselkurs"),
    ("quoteDate", "Kursdatum"), ("quote", "Kurs"), ("account", "Konto"), ("portfolio", "Depot"),
  ]

package let securityCSVBaseFields = [
    ("isin", "ISIN"), ("wkn", "WKN"), ("ticker", "Ticker"), ("name", "Name"),
    ("currency", "Währung"), ("note", "Notiz"), ("date", "Kursdatum"), ("quote", "Kurs"),
  ]

package func securityCSVFields(in document: PortfolioDocument) -> [(String, String)] {
    securityCSVBaseFields
      + (document.securityAttributeDefinitions ?? [])
      .filter {
        $0.target == "name.abuchen.portfolio.model.Security"
          && ($0.kind == "date" || $0.kind == "limit")
    }
      .map { ("attribute:" + $0.id, $0.name) }
}

package struct BookingCSVColumnPreset: Codable {
  package let columns: [String: String]
  package let delimiter: String
  package let decimal: String

  package init(columns: [String: String], delimiter: String, decimal: String) {
    self.columns = columns
    self.delimiter = delimiter
    self.decimal = decimal
  }
}
