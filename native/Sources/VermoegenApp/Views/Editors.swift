import Foundation
import PortfolioCore
import SwiftUI

enum NativeEditor: Identifiable {
  case security(Security?)
  case account(Account?)
  case portfolio(Portfolio?)
  case transaction(PortfolioCore.Transaction?)
  case price(Security, Price?)

  var id: String {
    switch self {
    case .security(let row): "security/\(row?.id ?? "new")"
    case .account(let row): "account/\(row?.id ?? "new")"
    case .portfolio(let row): "portfolio/\(row?.id ?? "new")"
    case .transaction(let row): "transaction/\(row?.id ?? "new")"
    case .price(let row, let price): "price/\(row.id)/\(price?.date ?? "new")"
    }
  }
}

struct NativeEditorSheet: View {
  let editor: NativeEditor
  @ObservedObject var model: AppModel

  var body: some View {
    switch editor {
    case .security, .account, .portfolio: EntityEditor(editor: editor, model: model)
    case .transaction(let row): TransactionEditor(row: row, model: model)
    case .price(let row, let price): PriceEditor(security: row, price: price, model: model)
    }
  }
}

private struct EntityEditor: View {
  let editor: NativeEditor
  @ObservedObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @State private var currency = ""
  @State private var note = ""
  @State private var isin = ""
  @State private var wkn = ""
  @State private var ticker = ""
  @State private var feed = "MANUAL"
  @State private var coinID = ""
  @State private var calendar = "default"
  @State private var feedURL = ""
  @State private var dateColumn = ""
  @State private var priceColumn = ""
  @State private var dateFormat = ""
  @State private var jsonSettings: [String: String] = [:]
  @State private var securityAttributes = SecurityAttributeDraft()
  @State private var account = ""
  @State private var retired = false
  @State private var error: String?
  @State private var deleting = false

  init(editor: NativeEditor, model: AppModel) {
    self.editor = editor
    self.model = model
    switch editor {
    case .security(let row):
      _name = State(initialValue: row?.name ?? "")
      _currency = State(initialValue: row?.currency ?? model.document.baseCurrency)
      _note = State(initialValue: row?.note ?? "")
      _isin = State(initialValue: row?.isin ?? "")
      _wkn = State(initialValue: row?.wkn ?? "")
      _ticker = State(initialValue: row?.ticker ?? "")
      _feed = State(initialValue: row?.feed ?? "MANUAL")
      _coinID = State(initialValue: row?.feedProperties?["COINGECKOCOINID"] ?? "")
      _calendar = State(initialValue: row?.calendar ?? "default")
      _feedURL = State(initialValue: row?.feedUrl ?? "")
      _dateColumn = State(initialValue: displayedColumn(row?.feedProperties?["DATE_COLUMN"]))
      _priceColumn = State(initialValue: displayedColumn(row?.feedProperties?["PRICE_COLUMN"]))
      _dateFormat = State(initialValue: row?.feedProperties?["DATE_FORMAT"] ?? "")
      _jsonSettings = State(
        initialValue: (row?.feedProperties ?? [:]).filter { jsonFeedKeys.contains($0.key) })
      _securityAttributes = State(
        initialValue: SecurityAttributeDraft(
          definitions: model.document.securityAttributeDefinitions ?? [],
          values: row?.typedAttributes))
      _retired = State(initialValue: row?.retired ?? false)
    case .account(let row):
      _name = State(initialValue: row?.name ?? "")
      _currency = State(initialValue: row?.currency ?? model.document.baseCurrency)
      _note = State(initialValue: row?.note ?? "")
      _retired = State(initialValue: row?.retired ?? false)
    case .portfolio(let row):
      _name = State(initialValue: row?.name ?? "")
      _note = State(initialValue: row?.note ?? "")
      _account = State(initialValue: row?.referenceAccountId ?? "")
      _retired = State(initialValue: row?.retired ?? false)
    default: break
    }
  }

  private var entity: (String, String?) {
    switch editor {
    case .security(let row): ("Wertpapier", row?.id)
    case .account(let row): ("Konto", row?.id)
    case .portfolio(let row): ("Depot", row?.id)
    default: ("Eintrag", nil)
    }
  }

  var body: some View {
    SheetLayout(
      title: "\(entity.0) \(entity.1 == nil ? "hinzufügen" : "bearbeiten")", subtitle: nil,
      error: error, actionTitle: "Speichern", cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      if case .portfolio = editor {
        Picker("Verrechnungskonto", selection: $account) {
          Text("Kein Konto").tag("")
          ForEach(model.document.accounts) { row in
            Text("\(row.name) · \(row.currency)").tag(row.id)
          }
        }
      } else {
        TextField("Währung", text: $currency)
      }
      if case .security = editor {
        TextField("ISIN", text: $isin)
        TextField("WKN", text: $wkn)
        TextField("Ticker", text: $ticker)
        Picker("Kursanbieter", selection: $feed) {
          if !quoteProviders.contains(where: { $0.0 == feed }) {
            Text("Importiert: " + feed).tag(feed)
          }
          ForEach(quoteProviders, id: \.0) { Text($0.1).tag($0.0) }
        }
        if ["ALPHAVANTAGE", "EODHISTORICALDATA"].contains(feed),
          !model.configuredQuoteProviders.contains(feed)
        {
          Text("Hinterlege den API-Schlüssel für den Kursabruf in den Einstellungen.")
            .font(.caption).foregroundStyle(.secondary)
        }
        if feed == "COINGECKO" { TextField("CoinGecko-Coin-ID", text: $coinID) }
        if ["GENERIC_HTML_TABLE", "GENERIC-JSON"].contains(feed) {
          TextField("HTTPS-Adresse", text: $feedURL)
        }
        if feed == "GENERIC_HTML_TABLE" {
          Section("Optionale Tabelleneinstellungen") {
            TextField("Datumsspalte (ab 1)", text: $dateColumn)
            TextField("Kursspalte (ab 1)", text: $priceColumn)
            TextField("Datumsformat", text: $dateFormat, prompt: Text("dd.MM.yyyy"))
          }
        }
        if feed == "GENERIC-JSON" {
          TextField(
            "JSON-Pfad zum Datum", text: jsonSetting("GENERIC-JSON-DATE"),
            prompt: Text("$.data[*].date"))
          TextField(
            "JSON-Pfad zum Schlusskurs", text: jsonSetting("GENERIC-JSON-CLOSE"),
            prompt: Text("$.data[*].close"))
          Text(
            "JSON-Pfade können Felder, Array-Indizes und Platzhalter enthalten. Filterausdrücke werden beim Abruf abgelehnt."
          )
          .font(.caption).foregroundStyle(.secondary)
          Section("Optionale JSON-Einstellungen") {
            TextField(
              "Datumsformat", text: jsonSetting("GENERIC-JSON-DATE-FORMAT"),
              prompt: Text("yyyy-MM-dd"))
            TextField(
              "Zeitzone", text: jsonSetting("GENERIC-JSON-DATE-TIMEZONE"),
              prompt: Text("Europe/Berlin"))
            TextField(
              "Sprachregion", text: jsonSetting("GENERIC-JSON-DATE-LOCALE"), prompt: Text("de_DE"))
            TextField("Kursfaktor", text: jsonSetting("GENERIC-JSON-FACTOR"), prompt: Text("1"))
          }
        }
        Picker("Handelskalender", selection: $calendar) {
          if !marketCalendars.contains(where: { $0.0 == calendar }) {
            Text("Importiert: " + calendar).tag(calendar)
          }
          ForEach(marketCalendars, id: \.0) { Text($0.1).tag($0.0) }
        }
        SecurityAttributeEditor(draft: $securityAttributes, currency: currency)
      }
      TextField("Notiz", text: $note, axis: .vertical).lineLimit(2...4)
      Toggle("Inaktiv", isOn: $retired)
      if entity.1 != nil {
        Button("\(entity.0) löschen …", role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog("\(entity.0) löschen?", isPresented: $deleting, titleVisibility: .visible) {
      Button("Endgültig löschen", role: .destructive, action: remove)
      Button("Abbrechen", role: .cancel) {}
    } message: {
      Text("Der Eintrag wird aus dem aktuellen Portfolio entfernt.")
    }
  }

  private func jsonSetting(_ key: String) -> Binding<String> {
    Binding(get: { jsonSettings[key] ?? "" }, set: { jsonSettings[key] = $0 })
  }

  private func save() {
    let success = model.updateDocument("\(entity.0) gespeichert") { document in
      let name = try WorkbenchFormat.validatedName(name)
      switch editor {
      case .security(let original):
        let currency = try WorkbenchFormat.validatedCurrency(currency)
        let isin = WorkbenchFormat.trimmed(isin).uppercased()
        if !isin.isEmpty
          && isin.range(of: #"^[A-Z]{2}[A-Z0-9]{9}[0-9]$"#, options: .regularExpression) == nil
        {
          throw ViewInputError("Die ISIN hat ein ungültiges Format.")
        }
        let current = original.flatMap { old in document.securities.first { $0.id == old.id } }
        if original != nil && current == nil {
          throw ViewInputError("Dieses Wertpapier wurde inzwischen entfernt.")
        }
        var row = current ?? Security(id: UUID().uuidString, name: name, currency: currency)
        if row.currency != currency
          && (document.transactions.contains { $0.securityId == row.id } || !row.prices.isEmpty)
        {
          throw ViewInputError(
            "Bei vorhandenen Kursen oder Buchungen ist die Wertpapierwährung festgelegt.")
        }
        row.name = name
        row.currency = currency
        row.note = optional(note)
        row.isin = optional(isin)
        row.wkn = optional(wkn.uppercased())
        row.ticker = optional(ticker)
        row.retired = retired
        if current?.feed != nil || feed != "MANUAL" { row.feed = feed }
        if current?.calendar != nil || calendar != "default" { row.calendar = calendar }
        if feed == "COINGECKO" {
          var properties = row.feedProperties ?? [:]
          properties["COINGECKOCOINID"] = optional(coinID)
          row.feedProperties = properties.isEmpty ? nil : properties
        }
        if ["GENERIC_HTML_TABLE", "GENERIC-JSON"].contains(feed) {
          let url = optional(feedURL)
          if current?.feed != feed || url != current?.feedUrl {
            guard let url, let address = URLComponents(string: url), address.scheme == "https",
              address.host != nil, address.user == nil, address.password == nil
            else {
              throw ViewInputError("Gib eine HTTPS-Adresse ohne Zugangsdaten ein.")
            }
          }
          row.feedUrl = url
        }
        if feed == "GENERIC_HTML_TABLE" {
          var properties = row.feedProperties ?? [:]
          if dateColumn != displayedColumn(properties["DATE_COLUMN"]) {
            properties["DATE_COLUMN"] = try storedColumn(dateColumn, label: "Datumsspalte")
          }
          if priceColumn != displayedColumn(properties["PRICE_COLUMN"]) {
            properties["PRICE_COLUMN"] = try storedColumn(priceColumn, label: "Kursspalte")
          }
          properties["DATE_FORMAT"] = optional(dateFormat)
          row.feedProperties = properties.isEmpty ? nil : properties
        }
        if feed == "GENERIC-JSON" {
          var properties = row.feedProperties ?? [:]
          let changed =
            current?.feed != feed
            || jsonFeedKeys.contains { optional(jsonSettings[$0] ?? "") != properties[$0] }
          if changed {
            guard optional(jsonSettings["GENERIC-JSON-DATE"] ?? "") != nil,
              optional(jsonSettings["GENERIC-JSON-CLOSE"] ?? "") != nil
            else {
              throw ViewInputError("Gib die JSON-Pfade für Datum und Schlusskurs ein.")
            }
            if let timezone = optional(jsonSettings["GENERIC-JSON-DATE-TIMEZONE"] ?? ""),
              TimeZone(identifier: timezone) == nil
            {
              throw ViewInputError("Die JSON-Zeitzone ist ungültig.")
            }
            for key in jsonFeedKeys { properties[key] = optional(jsonSettings[key] ?? "") }
            if let factor = properties["GENERIC-JSON-FACTOR"] {
              let normalized = try WorkbenchFormat.localizedDecimal(factor, label: "Kursfaktor")
              guard (WorkbenchFormat.decimal(normalized) ?? 0) > 0 else {
                throw ViewInputError("Der Kursfaktor muss größer als null sein.")
              }
              properties["GENERIC-JSON-FACTOR"] = normalized
            }
          }
          row.feedProperties = properties.isEmpty ? nil : properties
        }
        try securityAttributes.apply(to: &row, definitions: &document.securityAttributeDefinitions)
        upsert(row, in: &document.securities)
      case .account(let current):
        let currency = try WorkbenchFormat.validatedCurrency(currency)
        var row = current ?? Account(id: UUID().uuidString, name: name, currency: currency)
        if row.currency != currency
          && document.transactions.contains(where: {
            $0.ownerType == "account" && $0.ownerId == row.id
          })
        {
          throw ViewInputError("Bei vorhandenen Buchungen ist die Kontowährung festgelegt.")
        }
        row.name = name
        row.currency = currency
        row.note = optional(note)
        row.retired = retired
        upsert(row, in: &document.accounts)
      case .portfolio(let current):
        var row = current ?? Portfolio(id: UUID().uuidString, name: name)
        row.name = name
        row.note = optional(note)
        row.referenceAccountId = optional(account)
        row.retired = retired
        upsert(row, in: &document.portfolios)
      default: break
      }
    }
    complete(success)
  }

  private func remove() {
    guard let id = entity.1 else { return }
    let success = model.updateDocument("\(entity.0) gelöscht") { document in
      switch editor {
      case .security:
        guard !document.transactions.contains(where: { $0.securityId == id }),
          !document.plans.contains(where: { $0.securityId == id })
        else {
          throw ViewInputError("Das Wertpapier wird in Buchungen oder Sparplänen verwendet.")
        }
        document.securities.removeAll { $0.id == id }
        for i in document.watchlists.indices {
          document.watchlists[i].securityIds.removeAll { $0 == id }
        }
        for i in document.taxonomies.indices {
          removeAssignments(id, in: &document.taxonomies[i].root)
        }
      case .account:
        guard
          !document.transactions.contains(where: { $0.ownerType == "account" && $0.ownerId == id }),
          !document.portfolios.contains(where: { $0.referenceAccountId == id }),
          !document.plans.contains(where: { $0.accountId == id })
        else {
          throw ViewInputError("Das Konto wird in Buchungen, Depots oder Sparplänen verwendet.")
        }
        document.accounts.removeAll { $0.id == id }
        for i in document.taxonomies.indices {
          removeAssignments(id, in: &document.taxonomies[i].root)
        }
      case .portfolio:
        guard
          !document.transactions.contains(where: { $0.ownerType == "portfolio" && $0.ownerId == id }
          ),
          !document.plans.contains(where: { $0.portfolioId == id })
        else {
          throw ViewInputError("Das Depot wird in Buchungen oder Sparplänen verwendet.")
        }
        document.portfolios.removeAll { $0.id == id }
      default: break
      }
    }
    complete(success)
  }

  private func complete(_ saved: Bool) {
    if saved {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}

private func removeAssignments(_ id: String, in category: inout Classification) {
  category.assignments.removeAll { $0.vehicleId == id }
  for index in category.children.indices { removeAssignments(id, in: &category.children[index]) }
}

private struct PriceEditor: View {
  let security: Security
  let price: Price?
  @ObservedObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var date: Date
  @State private var amount: String
  @State private var error: String?
  @State private var deleting = false

  init(security: Security, price: Price?, model: AppModel) {
    self.security = security
    self.price = price
    self.model = model
    _date = State(initialValue: WorkbenchFormat.day(price?.date) ?? Date())
    _amount = State(initialValue: price?.value ?? "")
  }

  var body: some View {
    SheetLayout(
      title: price == nil ? "Kurs erfassen" : "Kurs bearbeiten", subtitle: security.name,
      error: error, actionTitle: "Speichern", cancel: { dismiss() }, submit: { save(delete: false) }
    ) {
      DatePicker("Datum", selection: $date, displayedComponents: .date)
      TextField("Kurs in \(security.currency)", text: $amount)
      if price != nil { Button("Kurs löschen …", role: .destructive) { deleting = true } }
    }
    .confirmationDialog("Kurs löschen?", isPresented: $deleting, titleVisibility: .visible) {
      Button("Löschen", role: .destructive) { save(delete: true) }
      Button("Abbrechen", role: .cancel) {}
    }
  }

  private func save(delete: Bool) {
    if model.updateDocument(
      delete ? "Kurs gelöscht" : "Kurs gespeichert",
      { document in
        guard let i = document.securities.firstIndex(where: { $0.id == security.id }) else {
          throw ViewInputError("Das Wertpapier fehlt.")
        }
        var prices = document.securities[i].prices
        if let price { prices.removeAll { $0.date == price.date } }
        if !delete {
          let amount = try WorkbenchFormat.localizedDecimal(amount, label: "Kurs")
          guard (WorkbenchFormat.decimal(amount) ?? 0) > 0 else {
            throw ViewInputError("Der Kurs muss größer als null sein.")
          }
          let day = WorkbenchFormat.iso(date)
          prices.removeAll { $0.date == day }
          prices.append(Price(date: day, value: amount))
        }
        if let latest = document.securities[i].latest,
          latest.date == price?.date || latest.date == WorkbenchFormat.iso(date)
        {
          document.securities[i].latest = nil
        }
        document.securities[i].prices = prices.sorted { $0.date < $1.date }
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}

private let portfolioTypes = [
  "BUY", "SELL", "DELIVERY_INBOUND", "DELIVERY_OUTBOUND", "TRANSFER_OUT",
]
private let accountTypes = [
  "DEPOSIT", "REMOVAL", "DIVIDENDS", "INTEREST", "INTEREST_CHARGE", "FEES", "FEES_REFUND", "TAXES",
  "TAX_REFUND", "TRANSFER_OUT",
]

private struct TransactionEditor: View {
  let row: PortfolioCore.Transaction?
  private let linkedTransfer: PortfolioCore.Transaction?
  @ObservedObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var ownerType: String
  @State private var ownerId: String
  @State private var type: String
  @State private var date: Date
  @State private var time: String
  @State private var amount: String
  @State private var currency: String
  @State private var shares: String
  @State private var securityId: String
  @State private var note: String
  @State private var peer: String
  @State private var target = ""
  @State private var targetAmount: String
  @State private var fee: String
  @State private var tax: String
  @State private var error: String?
  @State private var deleting = false

  init(row: PortfolioCore.Transaction?, model: AppModel) {
    self.row = row
    self.model = model
    let linkedTransfer: PortfolioCore.Transaction? =
      if let row, row.ownerType == "account", let group = row.crossEntryId,
        ["TRANSFER_IN", "TRANSFER_OUT"].contains(row.type)
      {
        model.document.transactions.first {
          $0.crossEntryId == group && $0.id != row.id && $0.ownerType == "account"
        }
      } else { nil }
    self.linkedTransfer = linkedTransfer
    let ownerType = row?.ownerType ?? (model.document.portfolios.isEmpty ? "account" : "portfolio")
    let portfolio =
      model.document.portfolios.first(where: { $0.retired != true })
      ?? model.document.portfolios.first
    let account =
      model.document.accounts.first(where: { $0.retired != true }) ?? model.document.accounts.first
    let peer = portfolio?.referenceAccountId ?? ""
    let ownerId = row?.ownerId ?? ((ownerType == "portfolio" ? portfolio?.id : account?.id) ?? "")
    let currency =
      model.document.accounts.first(where: { $0.id == (ownerType == "portfolio" ? peer : ownerId) }
      )?.currency ?? model.document.baseCurrency
    _ownerType = State(initialValue: ownerType)
    _ownerId = State(initialValue: ownerId)
    _type = State(initialValue: row?.type ?? (ownerType == "portfolio" ? "BUY" : "DEPOSIT"))
    _date = State(initialValue: WorkbenchFormat.day(row?.date) ?? Date())
    _time = State(initialValue: WorkbenchFormat.transactionTime(row?.date))
    _amount = State(initialValue: row?.amount ?? "")
    _currency = State(initialValue: row?.currency ?? currency)
    _shares = State(initialValue: row?.shares ?? "")
    _securityId = State(initialValue: row?.securityId ?? "")
    _note = State(initialValue: row?.note ?? "")
    _peer = State(initialValue: peer)
    _targetAmount = State(initialValue: linkedTransfer?.amount ?? "")
    _fee = State(initialValue: row?.units.first(where: { $0.type == "FEE" })?.amount ?? "")
    _tax = State(initialValue: row?.units.first(where: { $0.type == "TAX" })?.amount ?? "")
  }

  private var document: PortfolioDocument { model.document }
  private var isPortfolio: Bool { ownerType == "portfolio" }
  private var isTrade: Bool { isPortfolio && ["BUY", "SELL"].contains(type) }
  private var showUnits: Bool {
    isTrade || type == "DIVIDENDS"
      || row?.units.contains(where: { $0.type == "FEE" || $0.type == "TAX" }) == true
  }
  private var editableUnits: Bool {
    let units = row?.units.filter { $0.type == "FEE" || $0.type == "TAX" } ?? []
    return Set(units.map(\.type)).count == units.count
      && units.allSatisfy { $0.forexCurrency == nil && $0.currency == row?.currency }
  }
  private var targetCurrency: String? {
    linkedTransfer?.currency ?? document.accounts.first { $0.id == target }?.currency
  }

  var body: some View {
    SheetLayout(
      title: row == nil ? "Buchung erfassen" : "Buchung bearbeiten",
      subtitle: row?.crossEntryId == nil ? nil : "Mit Gegenbuchung verknüpft", error: error,
      actionTitle: "Speichern", cancel: { dismiss() }, submit: save
    ) {
      Picker("Bereich", selection: $ownerType) {
        Text("Konto").tag("account")
        Text("Depot").tag("portfolio")
      }.disabled(row != nil)
      Picker(isPortfolio ? "Depot" : "Konto", selection: $ownerId) {
        Text("Bitte wählen").tag("")
        if isPortfolio {
          ForEach(document.portfolios) { value in Text(value.name).tag(value.id) }
        } else {
          ForEach(document.accounts) { value in
            Text("\(value.name) · \(value.currency)").tag(value.id)
          }
        }
      }.disabled(row != nil)
      Picker("Buchungsart", selection: $type) {
        let choices = isPortfolio ? portfolioTypes : accountTypes
        if !choices.contains(type) { Text(bookingLabel(type)).tag(type) }
        ForEach(choices, id: \.self) { Text(bookingLabel($0)).tag($0) }
      }.disabled(row != nil)
      DatePicker("Datum", selection: $date, displayedComponents: .date)
      TextField("Uhrzeit", text: $time, prompt: Text("HH:MM:SS · optional"))
        .help("Stunden und Minuten eingeben, bei Bedarf mit Sekunden.")
      if row == nil && isTrade {
        Picker("Verrechnungskonto", selection: $peer) {
          Text("Bitte wählen").tag("")
          ForEach(document.accounts) { value in
            Text("\(value.name) · \(value.currency)").tag(value.id)
          }
        }
      }
      if row == nil && type == "TRANSFER_OUT" {
        targetFields
      } else if let linkedTransfer {
        let accountName = document.accounts.first { $0.id == linkedTransfer.ownerId }?.name ?? "—"
        LabeledContent("Gegenkonto", value: "\(accountName) · \(linkedTransfer.currency)")
        if linkedTransfer.currency != row?.currency {
          TextField("Gegenbetrag in \(linkedTransfer.currency)", text: $targetAmount)
        }
      }
      if isPortfolio || type == "DIVIDENDS" || row?.securityId != nil {
        Picker("Wertpapier", selection: $securityId) {
          Text("Bitte wählen").tag("")
          ForEach(document.securities) { value in Text(value.name).tag(value.id) }
        }
      }
      TextField("Betrag", text: $amount)
      if linkedTransfer != nil {
        LabeledContent("Währung", value: currency)
      } else {
        TextField("Währung", text: $currency)
      }
      if isPortfolio || type == "DIVIDENDS" { TextField("Stück", text: $shares) }
      if showUnits {
        if editableUnits {
          TextField("Gebühren im Betrag enthalten", text: $fee)
          TextField("Steuern im Betrag enthalten", text: $tax)
        } else {
          Text("Die importierten Gebühren und Steuereinheiten bleiben erhalten.").font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      TextField("Notiz", text: $note, axis: .vertical).lineLimit(2...4)
      if row != nil { Button("Buchung löschen …", role: .destructive) { deleting = true } }
    }
    .onChange(of: ownerType) { _, value in
      type = value == "portfolio" ? "BUY" : "DEPOSIT"
      ownerId =
        (value == "portfolio" ? document.portfolios.first?.id : document.accounts.first?.id) ?? ""
      target = ""
    }
    .onChange(of: ownerId) { _, value in
      if isPortfolio {
        peer = document.portfolios.first(where: { $0.id == value })?.referenceAccountId ?? ""
      } else {
        currency =
          document.accounts.first(where: { $0.id == value })?.currency ?? document.baseCurrency
      }
      target = ""
    }
    .onChange(of: peer) { _, value in
      if let account = document.accounts.first(where: { $0.id == value }) {
        currency = account.currency
      }
    }
    .confirmationDialog("Buchung löschen?", isPresented: $deleting, titleVisibility: .visible) {
      Button("Endgültig löschen", role: .destructive, action: remove)
      Button("Abbrechen", role: .cancel) {}
    } message: {
      Text(
        row?.crossEntryId == nil
          ? "Die Buchung wird aus dem Portfolio entfernt."
          : "Die Buchung und ihre Gegenbuchung werden entfernt.")
    }
  }

  private var targetFields: some View {
    Group {
      Picker(isPortfolio ? "Zieldepot" : "Zielkonto", selection: $target) {
        Text("Bitte wählen").tag("")
        if isPortfolio {
          ForEach(document.portfolios.filter { $0.id != ownerId }) { value in
            Text(value.name).tag(value.id)
          }
        } else {
          ForEach(document.accounts.filter { $0.id != ownerId }) { value in
            Text("\(value.name) · \(value.currency)").tag(value.id)
          }
        }
      }.onChange(of: target) { _, _ in targetAmount = "" }
      if !isPortfolio, let targetCurrency,
        targetCurrency != WorkbenchFormat.trimmed(currency).uppercased()
      {
        TextField("Zielbetrag in \(targetCurrency)", text: $targetAmount)
      }
    }
  }

  private func save() {
    do {
      guard !ownerId.isEmpty else { throw ViewInputError("Wähle ein Konto oder Depot aus.") }
      if isPortfolio || type == "DIVIDENDS" {
        guard !securityId.isEmpty else { throw ViewInputError("Wähle ein Wertpapier aus.") }
      }
      if row == nil && isTrade && peer.isEmpty {
        throw ViewInputError("Wähle ein Verrechnungskonto aus.")
      }
      if row == nil && type == "TRANSFER_OUT" && target.isEmpty {
        throw ViewInputError("Wähle ein Ziel für die Umbuchung aus.")
      }
      let currency = try WorkbenchFormat.validatedCurrency(currency)
      let amount = try WorkbenchFormat.localizedDecimal(amount, label: "Betrag")
      let shares = try WorkbenchFormat.localizedDecimal(
        shares.isEmpty ? "0" : shares, label: "Stück")
      if isPortfolio && (WorkbenchFormat.decimal(shares) ?? 0) <= 0 {
        throw ViewInputError("Die Stückzahl muss größer als null sein.")
      }
      var units = row?.units ?? []
      if showUnits && editableUnits {
        units.removeAll { $0.type == "FEE" || $0.type == "TAX" }
        for (kind, text, name) in [("FEE", fee, "Gebühr"), ("TAX", tax, "Steuer")]
        where !text.isEmpty {
          let amount = try WorkbenchFormat.localizedDecimal(text, label: name)
          if (WorkbenchFormat.decimal(amount) ?? 0) > 0 {
            units.append(TransactionUnit(type: kind, amount: amount, currency: currency))
          }
        }
      }
      let counterpartAmount: String?
      if let targetCurrency, targetCurrency != currency,
        linkedTransfer != nil || (row == nil && type == "TRANSFER_OUT" && !isPortfolio)
      {
        let label = linkedTransfer == nil ? "Zielbetrag" : "Gegenbetrag"
        let amount = try WorkbenchFormat.localizedDecimal(targetAmount, label: label)
        if let linkedTransfer,
          WorkbenchFormat.decimal(linkedTransfer.amount) == WorkbenchFormat.decimal(amount)
        {
          counterpartAmount = linkedTransfer.amount
        } else {
          counterpartAmount = amount
        }
      } else {
        counterpartAmount = nil
      }
      let date = try WorkbenchFormat.transactionDate(date, time: time, preserving: row?.date)
      let transaction = PortfolioCore.Transaction(
        id: row?.id ?? UUID().uuidString, ownerType: ownerType, ownerId: ownerId, type: type,
        date: date, amount: amount, currency: currency, shares: shares,
        securityId: optional(securityId), note: optional(note), crossEntryId: row?.crossEntryId,
        units: units, sourcePath: row?.sourcePath)
      if model.saveTransaction(
        transaction, peerAccountId: optional(peer), targetOwnerId: optional(target),
        targetAmount: counterpartAmount)
      {
        dismiss()
      } else {
        error = model.error
        model.error = nil
      }
    } catch { self.error = error.localizedDescription }
  }

  private func remove() {
    guard let id = row?.id else { return }
    if model.deleteTransaction(id) {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }
}

func optional(_ value: String) -> String? {
  let value = WorkbenchFormat.trimmed(value)
  return value.isEmpty ? nil : value
}

func upsert<T: Identifiable>(_ item: T, in list: inout [T]) {
  if let index = list.firstIndex(where: { $0.id == item.id }) {
    list[index] = item
  } else {
    list.append(item)
  }
}

let quoteProviders: [(String, String)] = [
  ("MANUAL", "Manuell"), ("YAHOO", "Yahoo Finance"),
  ("YAHOO-ADJUSTEDCLOSE", "Yahoo Finance (bereinigt)"),
  ("KRAKEN", "Kraken"), ("COINGECKO", "CoinGecko"), ("GENERIC_HTML_TABLE", "HTML-Kurstabelle"),
  ("PP", "Portfolio Performance"), ("GENERIC-JSON", "JSON-Kursquelle"),
  ("ALPHAVANTAGE", "Alpha Vantage"), ("EODHISTORICALDATA", "EOD Historical Data"),
]

private let jsonFeedKeys: Set<String> = [
  "GENERIC-JSON-DATE", "GENERIC-JSON-CLOSE", "GENERIC-JSON-DATE-FORMAT",
  "GENERIC-JSON-DATE-TIMEZONE", "GENERIC-JSON-DATE-LOCALE", "GENERIC-JSON-FACTOR",
]

private let marketCalendars: [(String, String)] = [
  ("default", "Standard"), ("minimum", "Wochenenden"), ("TARGET2", "TARGET2"),
  ("de", "Deutschland"), ("nyse", "New York Stock Exchange"), ("euronext", "Euronext"),
  ("six", "SIX Swiss Exchange"), ("asx", "Australian Securities Exchange"),
  ("lse", "London Stock Exchange"), ("sse", "Shanghai Stock Exchange"),
  ("tsx", "Toronto Stock Exchange"), ("empty", "Alle Tage"),
  ("first-of-the-month", "Erster Tag des Monats"),
]

private func displayedColumn(_ raw: String?) -> String {
  guard let raw, let index = Int(raw), index >= 0, index < Int.max else { return "" }
  return String(index + 1)
}

private func storedColumn(_ raw: String, label: String) throws -> String? {
  guard let value = optional(raw) else { return nil }
  guard let index = Int(value), (1...512).contains(index) else {
    throw ViewInputError("\(label): Gib eine Spaltennummer zwischen 1 und 512 ein.")
  }
  return String(index - 1)
}
