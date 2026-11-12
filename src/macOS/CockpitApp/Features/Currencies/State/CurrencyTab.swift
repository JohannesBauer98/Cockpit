package enum CurrencyTab: String, CaseIterable, Identifiable {
  case history = "Wechselkurse"
  case converter = "Umrechner"

  package var id: Self { self }
}
