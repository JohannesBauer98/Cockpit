import AppContracts
import FeatureRealEstate
import Foundation
import PortfolioCore

extension ScreenshotScenes {
  static let estateDesignSections: [String: RealEstateSection] = [
    "estate-design-holdings": .inventory, "estate-design-holdings-narrow": .inventory,
    "estate-design-property": .inventory,
    "estate-design-units": .units, "estate-design-maintenance": .units,
    "estate-design-unit-editor": .units, "estate-design-unit-add": .units,
    "estate-design-rental": .rental, "estate-design-loans": .financing,
    "estate-design-loans-scoped": .financing,
    "estate-design-loans-history": .financing, "estate-design-loans-activity": .financing,
    "estate-design-loans-add": .financing, "estate-design-loans-payment": .financing,
    "estate-design-loans-payoff": .financing,
    "estate-design-construction": .construction, "estate-design-valuations": .values,
    "estate-design-valuations-privacy": .values,
    "estate-design-valuation-detail": .values,
    "estate-design-cash-flow": .cashFlow, "estate-design-cash-flow-bookings": .cashFlow,
    "estate-design-cash-flow-editor": .cashFlow, "estate-design-journal": .journal,
    "estate-design-journal-editor": .journal, "estate-design-journal-assignment": .journal
  ]

  static let estateDesignLoanEditors: [String: RealEstateKind] = [
    "estate-design-loans-add": .loan, "estate-design-loans-payment": .payment,
    "estate-design-loans-payoff": .payoff
  ]

  static func configureEstateDesignJournal(_ document: inout PortfolioDocument) {
    guard var homes = document.realEstate, homes.count == 3 else { return }
    homes.removeFirst()
    for index in homes.indices {
      homes[index].entries.removeAll { $0.kind.isCashFlow || $0.kind == .reserve }
    }
    let account = Account(id: "screenshot-property-account", name: L10n.text("Property account"), currency: "EUR")
    let rent = Transaction(id: "screenshot-property-rent", ownerType: "account", ownerId: account.id, type: "DEPOSIT",
      date: "2026-11-06T12:00", amount: "565", currency: "EUR", shares: "0", note: L10n.text("Rent payment"))
    let draw = Transaction(id: "screenshot-property-draw", ownerType: "account", ownerId: account.id, type: "DEPOSIT",
      date: "2026-11-20T12:00", amount: "1000", currency: "EUR", shares: "0", note: L10n.text("Disbursement"))
    let loan = homes[1].entries.last { $0.kind == .loan }
    let lease = homes[0].entries.first { $0.kind == .lease }
    homes[0].entries += [
      RealEstateEntry(kind: .expense, name: L10n.text("Property expense"), day: "2026-11-12", values: ["amount": "89"]),
      RealEstateEntry(kind: .rent, name: L10n.text("Rent payment"), day: "2026-11-06",
        values: ["amount": "480", "utilities": "85"], relatedID: lease?.id, transactionID: rent.id)
    ]
    homes[1].entries += [
      RealEstateEntry(kind: .draw, name: L10n.text("Disbursement"), day: "2026-11-20",
        values: ["amount": "1000"], relatedID: loan?.id, transactionID: "screenshot-replaced-transaction"),
      RealEstateEntry(kind: .constructionInterest, name: L10n.text("Construction interest"), day: "2026-11-02",
        values: ["amount": "231.13", "category": "construction"], relatedID: loan?.id)
    ]
    document.realEstate = homes
    document.accounts.append(account)
    document.transactions += [rent, draw]
  }

  static func estateDesignLoanEntries(for property: RealEstateProperty) -> [RealEstateEntry] {
    guard let loan = property.entries.first(where: { $0.kind == .loan }) else { return [] }
    return [
      .init(kind: .balance, name: "Kontoauszug", day: "2026-10-30",
        values: ["amount": "100000"], relatedID: loan.id),
      .init(kind: .payment, name: "Darlehensrate", day: "2026-11-15",
        values: ["amount": "500", "interest": "231.13"], relatedID: loan.id),
      .init(kind: .draw, name: "Nächster Abruf", day: "2027-04-02", planned: true,
        values: ["amount": "42500"], relatedID: loan.id)
    ]
  }

  static func estateDesignProperties() -> [RealEstateProperty] {
    func entry(_ kind: RealEstateKind, _ name: String, _ day: String, _ values: [String: String] = [:],
      related: UUID? = nil, planned: Bool = false
    ) -> RealEstateEntry {
      RealEstateEntry(kind: kind, name: name, day: day, planned: planned, values: values, relatedID: related)
    }

    let parkOne = entry(.unit, "Wohnung 1", "2023-02-01", ["floor": "Erdgeschoss", "area": "65", "rooms": "3"])
    let parkTwo = entry(.unit, "Wohnung 2", "2023-02-01", ["floor": "1. Obergeschoss", "area": "58", "rooms": "2"])
    let parkThree = entry(.unit, "Wohnung 3", "2023-02-01", ["floor": "2. Obergeschoss", "area": "51", "use": "vacant"])
    let roseOne = entry(.unit, "Wohnung 1", "2024-09-01", ["floor": "Erdgeschoss", "area": "73"])
    let roseTwo = entry(.unit, "Wohnung 2", "2024-09-01", ["floor": "1. Obergeschoss", "area": "62", "use": "owner"])
    let parkLeaseOne = entry(.lease, parkOne.name, "2024-03-01", ["amount": "840", "dueDay": "3"], related: parkOne.id)
    let parkLeaseTwo = entry(.lease, parkTwo.name, "2025-09-01", ["amount": "750", "dueDay": "5"], related: parkTwo.id)
    let roseLease = entry(.lease, roseOne.name, "2025-05-01", ["amount": "870", "dueDay": "6"], related: roseOne.id)
    let bank = entry(.loan, "Nordbank · Annuitätendarlehen", "2023-02-01",
      ["amount": "260000", "rate": "1.05", "fixedUntil": "2031-03-31", "monthly": "300"])
    let repair = entry(.expense, "Dachrinnenreparatur", "2026-08-18", ["amount": "1190"])
    var park = RealEstateProperty(name: "Parkallee 18", address: "Leipzig", category: "Mehrfamilienhaus", entries: [
      parkOne, parkTwo, parkThree, parkLeaseOne, parkLeaseTwo, bank, repair,
      entry(.acquisition, "Erwerb", "2023-02-01", ["amount": "535000"]),
      entry(.draw, "Kaufpreisfinanzierung", "2023-02-01", ["amount": "260000"], related: bank.id),
      entry(.balance, "Kontoauszug", "2026-11-01", ["amount": "228500"], related: bank.id),
      entry(.maintenance, "Dachrinne repariert", "2026-08-18",
        ["amount": "1250", "status": "completed", "expenseID": repair.id.uuidString]),
      entry(.maintenance, "Dachrinne reinigen", "2026-11-24", ["amount": "180", "status": "scheduled"]),
      entry(.maintenance, "Heizungswartung", "2026-12-10", ["amount": "650", "status": "ordered"]),
      entry(.valuation, "Gutachten", "2026-02-01", ["amount": "610000", "source": "Gutachten"]),
      entry(.valuation, "Eigene Schätzung", "2026-06-10", ["amount": "620000", "source": "Eigene Schätzung"]),
      entry(.valuation, "Eigene Schätzung", "2026-09-15", ["amount": "625000", "source": "Eigene Schätzung"]),
      entry(.valuation, "Gutachten", "2026-11-18", ["amount": "640000", "source": "Gutachten"])
    ])
    var rose = RealEstateProperty(name: "Rosenhof 4", address: "Dresden", category: "Mehrfamilienhaus", debtFree: true, entries: [
      roseOne, roseTwo, roseLease,
      entry(.acquisition, "Erwerb", "2024-09-01", ["amount": "290000"]),
      entry(.maintenance, "Türschließer ersetzen", "2026-12-15", ["amount": "480", "status": "scheduled"], related: roseTwo.id),
      entry(.valuation, "Gutachten", "2026-02-10", ["amount": "300000", "source": "Gutachten"]),
      entry(.valuation, "Eigene Schätzung", "2026-05-28", ["amount": "305000", "source": "Eigene Schätzung"]),
      entry(.valuation, "Eigene Schätzung", "2026-10-02", ["amount": "315000", "source": "Eigene Schätzung"])
    ])
    let parkCosts = ["160", "180", "810", "285", "135", "120"]
    let roseCosts = ["225", "250", "280", "230", "205", "280"]
    for index in 0..<6 {
      let month = "2026-" + (index < 4 ? "0" : "") + String(index + 6)
      park.entries += [
        entry(.rent, "Miete · Wohnung 1", month + "-03", ["amount": "840", "period": month], related: parkLeaseOne.id),
        entry(.rent, index == 5 ? "Teilzahlung · Wohnung 2" : "Miete · Wohnung 2", month + "-05",
          ["amount": index == 5 ? "450" : "750", "period": month], related: parkLeaseTwo.id),
        entry(.expense, "Objektkosten", month + "-10", ["amount": parkCosts[index]]),
        entry(.payment, "Zinsen und Tilgung", month + "-15", ["amount": "100", "interest": "200"], related: bank.id),
        entry(.reserve, "Zuführung Rücklage", month + "-20", ["amount": "50"])
      ]
      rose.entries += [
        entry(.rent, "Miete · Wohnung 1", month + "-06", ["amount": "870", "period": month], related: roseLease.id),
        entry(.expense, "Objektkosten", month + "-18", ["amount": roseCosts[index]]),
        entry(.reserve, "Zuführung Rücklage", month + "-20", ["amount": "30"])
      ]
    }
    let first = entry(.milestone, "Beginn der Erdarbeiten", "2026-10-28", ["amount": "107500"], planned: true)
    var lender = entry(.loan, "Stadtbank · Hauptdarlehen", "2026-09-01",
      ["amount": "270000", "rate": "3.18", "fixedUntil": "2036-09-30"])
    var subsidy = entry(.loan, "KfW · Förderdarlehen", "2026-09-01",
      ["amount": "50000", "rate": "2.15", "fixedUntil": "2036-09-30"])
    lender.tracksLoanFromStart = true
    subsidy.tracksLoanFromStart = true
    let construction = RealEstateProperty(name: "Uferhöfe 7", address: "Potsdam", category: "Eigentumswohnung",
      status: .planning, entries: [
        entry(.acquisition, "Erwerb", "2026-09-01", ["amount": "430000"], planned: true),
        entry(.valuation, "Bewertung vor Übergabe", "2026-09-01", ["amount": "430000"]),
        entry(.unit, "Wohnung 7", "2027-09-30", ["floor": "2. Obergeschoss", "area": "64"], planned: true),
        lender, subsidy, first,
        entry(.milestone, "Rohbau und Dach", "2027-04-02", ["amount": "120400"], planned: true),
        entry(.milestone, "Innenausbau", "2027-07-15", ["amount": "122550"], planned: true),
        entry(.milestone, "Fertigstellung und Übergabe", "2027-09-30", ["amount": "79550"], planned: true),
        entry(.draw, "Erster Darlehensabruf", first.day, ["amount": "100000", "milestoneID": first.id.uuidString], related: lender.id),
        entry(.draw, "Erster Fördermittelabruf", first.day, ["amount": "7500", "milestoneID": first.id.uuidString], related: subsidy.id),
        entry(.purchasePayment, "Kaufpreisrate", first.day, ["amount": "107500", "milestoneID": first.id.uuidString])
      ], constructionCompletionDay: "2027-09-30")
    return [park, rose, construction]
  }
}
