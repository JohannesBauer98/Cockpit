import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

enum NativeEditor {
  case security(Security?, suggested: Security? = nil)
  case account(Account?)
  case portfolio(Portfolio?)
  case transaction(PortfolioCore.Transaction?, context: BookingContext? = nil)
  case bookingCopy(BookingCopyDraft)
  case securityPlan(SecurityPlanLaunch)
  case price(Security, Price?, target: PriceEditTarget)

  func hasCurrentTarget(in document: PortfolioDocument) -> Bool {
    switch self {
    case .security(let row?, _): document.securities.contains(row)
    case .account(let row?): document.accounts.contains(row)
    case .portfolio(let row?): document.portfolios.contains(row)
    case .transaction(let row?, _): document.transactions.contains(row)
    default: true
    }
  }
}

struct NativeEditorPresentation: Identifiable {
  let id = UUID()
  let editor: NativeEditor
  let session: EditorSession

  @MainActor init(_ editor: NativeEditor, model: AppModel) {
    self.editor = editor
    self.session = EditorSession(document: DocumentStamp(model))
  }
}

struct NativeEditorSheet: View {
  let presentation: NativeEditorPresentation
  @ObservedObject var model: AppModel

  var body: some View {
    let editor = presentation.editor
    let session = presentation.session
    switch editor {
    case .security, .account, .portfolio:
      EntityEditor(editor: editor, session: session, model: model)
    case .transaction(let row, let context):
      TransactionEditor(row: row, context: context, session: session, model: model)
    case .bookingCopy(let draft):
      TransactionEditor(row: nil, context: nil, session: session, model: model, copyDraft: draft)
    case .securityPlan(let launch):
      PlanSheet(row: nil, model: model, launch: launch)
    case .price(let row, let price, let target):
      PriceEditor(security: row, price: price, target: target, model: model)
    }
  }
}

private struct EntityEditor: View {
  let editor: NativeEditor
  let session: EditorSession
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
  @State private var schemeCode = ""
  @State private var siftingAssetClass = "stocks"
  @State private var quandl = QuandlQuoteDraft()
  @State private var calendar = "default"
  @State private var feedURL = ""
  @State private var dateColumn = ""
  @State private var priceColumn = ""
  @State private var dateFormat = ""
  @State private var jsonSettings: [String: String] = [:]
  @State private var latestQuote = LatestQuoteDraft()
  @State private var securityAttributes = SecurityAttributeDraft()
  @State private var account = ""
  @State private var retired = false
  @State private var error: String?
  @State private var deleting = false

  init(editor: NativeEditor, session: EditorSession, model: AppModel) {
    self.editor = editor
    self.session = session
    self.model = model
    switch editor {
    case .security(let existing, let suggested):
      let row = existing ?? suggested
      _name = State(initialValue: row?.name ?? "")
      _currency = State(initialValue: row?.currency ?? model.document.baseCurrency)
      _note = State(initialValue: row?.note ?? "")
      _isin = State(initialValue: row?.isin ?? "")
      _wkn = State(initialValue: row?.wkn ?? "")
      _ticker = State(initialValue: row?.ticker ?? "")
      _feed = State(initialValue: row?.feed ?? "MANUAL")
      _coinID = State(initialValue: row?.feedProperties?["COINGECKOCOINID"] ?? "")
      _schemeCode = State(initialValue: row?.feedProperties?["SCHEMECODE"] ?? "")
      _siftingAssetClass = State(
        initialValue: row?.feedProperties?["SIFTINGASSETCLASS"] ?? "stocks")
      _quandl = State(initialValue: QuandlQuoteDraft(row))
      _calendar = State(initialValue: row?.calendar ?? "default")
      _feedURL = State(initialValue: row?.feedUrl ?? "")
      _dateColumn = State(initialValue: displayedColumn(row?.feedProperties?["DATE_COLUMN"]))
      _priceColumn = State(initialValue: displayedColumn(row?.feedProperties?["PRICE_COLUMN"]))
      _dateFormat = State(initialValue: row?.feedProperties?["DATE_FORMAT"] ?? "")
      _jsonSettings = State(
        initialValue: (row?.feedProperties ?? [:]).filter {
          HistoricalJSONQuoteDraft.keys.contains($0.key)
        })
      _latestQuote = State(initialValue: LatestQuoteDraft(row))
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
    case .security(let row, _): ("Wertpapier", row?.id)
    case .account(let row): ("Konto", row?.id)
    case .portfolio(let row): ("Depot", row?.id)
    default: ("Eintrag", nil)
    }
  }

  private var latestEffectiveFeed: String { latestQuote.effectiveFeed(historical: feed) }
  private func usesFeed(_ id: String) -> Bool { feed == id || latestEffectiveFeed == id }

  var body: some View {
    let entityTitle = L10n.text(entity.0)
    SheetLayout(
      title: L10n.text(entity.1 == nil ? "%@ hinzufügen" : "%@ bearbeiten", entityTitle),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Speichern"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      if case .portfolio = editor {
        Picker(L10n.text("Verrechnungskonto"), selection: $account) {
          Text(L10n.text("Kein Konto")).tag("")
          ForEach(model.document.accounts) { row in
            Text("\(row.name) · \(row.currency)").tag(row.id)
          }
        }
      } else {
        TextField(L10n.text("Währung"), text: $currency)
        if case .security(nil, let suggested?) = editor, suggested.currency.isEmpty {
          Menu(L10n.text("Währung wählen")) {
            if let base = discoveryCurrency(model.document.baseCurrency) {
              Button(L10n.text("Basiswährung %@ übernehmen", base)) { currency = base }
              Divider()
            }
            ForEach(currencyChoices, id: \.self) { code in
              Button(code) { currency = code }
            }
          }
          Text(L10n.text("Wähle die Kurswährung für diese Notierung oder gib den Währungscode ein."))
            .font(.caption).foregroundStyle(.secondary)
        }
        if case .security(nil, let suggested?) = editor, let price = suggested.latest {
          if WorkbenchFormat.trimmed(currency).uppercased() == suggested.currency {
            LabeledContent(L10n.text("Mitgelieferter letzter Kurs")) {
              Text(
                "\(WorkbenchFormat.quote(price.value, suggested.currency)) · \(WorkbenchFormat.dayLabel(price.date))"
              )
              .monospacedDigit()
            }
          } else {
            Text(
              L10n.text("Der mitgelieferte Kurs gilt für %@. Wähle diese Währung, um ihn zu übernehmen.", suggested.currency)
            )
            .font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      if case .security = editor {
        TextField("ISIN", text: $isin)
        TextField("WKN", text: $wkn)
        if feed == "ECBSDW" {
          Picker(L10n.text("EZB-Datenreihe"), selection: $ticker) {
            Text(L10n.text("Bitte wählen")).tag("")
            if !ticker.isEmpty && !ecbQuoteSeries.contains(where: { $0.id == ticker }) {
              Text(ticker).tag(ticker)
            }
            ForEach(ecbQuoteSeries) { series in Text(series.title).tag(series.id) }
          }
          TextField(L10n.text("Datenreihenkennung"), text: $ticker)
        } else if let pair = quotePairExamples[feed] {
          TextField(L10n.text("Handelspaar"), text: $ticker, prompt: Text(pair))
        } else if feed == "TWELVEDATA" {
          TextField("Ticker", text: $ticker, prompt: Text("AAPL.XNAS"))
        } else if feed == "LEEWAY" {
          TextField("Ticker", text: $ticker, prompt: Text("SYMBOL.EXCHANGE"))
        } else if feed == "EUROSTATHICP" {
          TextField(L10n.text("Regionscode"), text: $ticker, prompt: Text(L10n.text("DE, EA oder AT")))
        } else {
          TextField("Ticker", text: $ticker)
        }
        Picker(L10n.text("Kursanbieter"), selection: $feed) {
          if !quoteProviders.contains(where: { $0.0 == feed }) {
            Text(quoteProviderTitle(feed)).tag(feed)
          }
          ForEach(quoteProviders, id: \.0) { Text($0.1).tag($0.0) }
        }
        if requiredQuoteKeys.contains(feed),
          !model.configuredQuoteProviders.contains(feed)
        {
          Text(L10n.text("Hinterlege den API-Schlüssel für den Kursabruf in den Einstellungen."))
            .font(.caption).foregroundStyle(.secondary)
        }
        if usesFeed("COINGECKO") { TextField(L10n.text("CoinGecko-Coin-ID"), text: $coinID) }
        if usesFeed("MFAPI") {
          TextField(L10n.text("MFAPI-Scheme-Code"), text: $schemeCode)
          Text(L10n.text("MFAPI-Kurse werden in indischen Rupien (INR) veröffentlicht."))
            .font(.caption).foregroundStyle(.secondary)
        }
        if usesFeed("AMFIINDIA") {
          Text(
            L10n.text("AMFI liefert den zuletzt veröffentlichten Fondspreis zur ISIN in INR. Durch wiederholte Abrufe entsteht eine Kurshistorie.")
          )
          .font(.caption).foregroundStyle(.secondary)
        }
        if usesFeed("SIFTING") {
          Picker(L10n.text("Sifting-Anlageklasse"), selection: $siftingAssetClass) {
            if !siftingAssetClasses.contains(where: { $0.0 == siftingAssetClass }) {
              Text(L10n.text("Importiert: %@", siftingAssetClass)).tag(siftingAssetClass)
            }
            ForEach(siftingAssetClasses, id: \.0) { Text($0.1).tag($0.0) }
          }
          Text(L10n.text("Die Anlageklasse gilt für die Historie und den letzten Kurs von Sifting."))
            .font(.caption).foregroundStyle(.secondary)
        }
        if usesFeed(QuandlQuoteDraft.feed) {
          TextField(L10n.text("Datensatzcode"), text: $quandl.code, prompt: Text("DATABASE/DATASET"))
          TextField(L10n.text("Optionale Schlusskursspalte"), text: $quandl.close, prompt: Text("Close"))
          Text(
            L10n.text("Datensatzcode und Spaltenname gelten für die Historie und den letzten Kurs von Nasdaq Data Link.")
          )
          .font(.caption).foregroundStyle(.secondary)
        }
        if quoteURLFeeds.contains(feed) {
          TextField(L10n.text("HTTPS-Adresse"), text: $feedURL)
        }
        if usesFeed("GENERIC_HTML_TABLE") {
          Section(L10n.text("Optionale Tabelleneinstellungen")) {
            TextField(L10n.text("Datumsspalte (ab 1)"), text: $dateColumn)
            TextField(L10n.text("Kursspalte (ab 1)"), text: $priceColumn)
            TextField(L10n.text("Datumsformat"), text: $dateFormat, prompt: Text("dd.MM.yyyy"))
          }
        }
        if feed == "GENERIC-JSON" {
          TextField(
            L10n.text("JSON-Pfad zum Datum"), text: jsonSetting("GENERIC-JSON-DATE"),
            prompt: Text("$.data[*].date"))
          TextField(
            L10n.text("JSON-Pfad zum Schlusskurs"), text: jsonSetting("GENERIC-JSON-CLOSE"),
            prompt: Text("$.data[*].close"))
          Text(
            L10n.text("JSON-Pfade unterstützen Felder, Array-Indizes, Platzhalter und einfache Filter. Nicht unterstützte Ausdrücke meldet der Abruf.")
          )
          .font(.caption).foregroundStyle(.secondary)
          Section(L10n.text("Optionale JSON-Einstellungen")) {
            TextField(
              L10n.text("Datumsformat"), text: jsonSetting("GENERIC-JSON-DATE-FORMAT"),
              prompt: Text("yyyy-MM-dd"))
            TextField(
              L10n.text("Zeitzone"), text: jsonSetting("GENERIC-JSON-DATE-TIMEZONE"),
              prompt: Text("Europe/Berlin"))
            TextField(
              L10n.text("Sprachregion"), text: jsonSetting("GENERIC-JSON-DATE-LOCALE"), prompt: Text("de_DE"))
            TextField(L10n.text("Kursfaktor"), text: jsonSetting("GENERIC-JSON-FACTOR"), prompt: Text("1"))
            jsonFactorHint
          }
        }
        latestFeedFields
        Picker(L10n.text("Handelskalender"), selection: $calendar) {
          if !marketCalendars.contains(where: { $0.0 == calendar }) {
            Text(L10n.text("Importiert: %@", calendar)).tag(calendar)
          }
          ForEach(marketCalendars, id: \.0) { Text($0.1).tag($0.0) }
        }
        SecurityAttributeEditor(draft: $securityAttributes, currency: currency)
      }
      TextField(L10n.text("Notiz"), text: $note, axis: .vertical).lineLimit(2...4)
      Toggle(L10n.text("Inaktiv"), isOn: $retired)
      if entity.1 != nil {
        Button(L10n.text("%@ löschen …", entityTitle), role: .destructive) { deleting = true }
      }
    }
    .confirmationDialog(L10n.text("%@ löschen?", entityTitle), isPresented: $deleting, titleVisibility: .visible) {
      Button(L10n.text("Endgültig löschen"), role: .destructive, action: remove)
      Button(L10n.text("Abbrechen"), role: .cancel) {}
    } message: {
      Text(L10n.text("Der Eintrag wird aus dem aktuellen Portfolio entfernt."))
    }
  }

  private func jsonSetting(_ key: String) -> Binding<String> {
    Binding(get: { jsonSettings[key] ?? "" }, set: { jsonSettings[key] = $0 })
  }

  private var currencyChoices: [String] {
    let document = model.document
    return Set(
      [document.baseCurrency, "EUR", "USD", "GBP", "CHF", "JPY", "CAD", "AUD"]
        + document.accounts.map(\.currency) + document.securities.map(\.currency)
    ).sorted()
  }

  private var latestFeedFields: some View {
    Section(L10n.text("Letzter Kurs")) {
      Picker(L10n.text("Kursquelle"), selection: $latestQuote.feed) {
        Text(L10n.text("Wie historische Kurse")).tag("")
        if !latestQuote.feed.isEmpty
          && !latestQuoteProviders.contains(where: { $0.0 == latestQuote.feed })
        {
          Text(quoteProviderTitle(latestQuote.feed)).tag(latestQuote.feed)
        }
        ForEach(latestQuoteProviders, id: \.0) { Text($0.1).tag($0.0) }
      }
      if latestEffectiveFeed != "MANUAL" {
        if let pair = quotePairExamples[latestEffectiveFeed] {
          TextField(L10n.text("Abweichendes Handelspaar"), text: $latestQuote.ticker, prompt: Text(pair))
        } else {
          TextField(L10n.text("Abweichendes Tickersymbol"), text: $latestQuote.ticker)
        }
        if requiredQuoteKeys.contains(latestEffectiveFeed),
          !model.configuredQuoteProviders.contains(latestEffectiveFeed)
        {
          Text(L10n.text("Für diese Quelle fehlt ein API-Schlüssel in den Einstellungen."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      if quoteURLFeeds.contains(latestQuote.feed) {
        TextField(L10n.text("HTTPS-Adresse für den letzten Kurs"), text: $latestQuote.url)
      }
      if latestQuote.feed == "GENERIC-JSON" { latestJSONFields }
    }
  }

  @ViewBuilder private var latestJSONFields: some View {
    latestJSONField("DATE", label: L10n.text("Pfad zum Datum"))
    latestJSONField("CLOSE", label: L10n.text("Pfad zum Schlusskurs"))
    DisclosureGroup(L10n.text("Optionale JSON-Felder")) {
      ForEach(latestJSONLabels, id: \.0) { field, label in latestJSONField(field, label: label) }
      jsonFactorHint
    }
  }

  private var jsonFactorHint: some View {
    Text(L10n.text("Neue Kursfaktoren als positive Dezimalzahl mit bis zu acht Nachkommastellen eingeben."))
      .font(.caption).foregroundStyle(.secondary)
  }

  private func latestJSONField(_ field: String, label: String) -> some View {
    TextField(
      label,
      text: Binding(
        get: { latestQuote.json[field, default: ""] },
        set: { latestQuote.json[field] = $0 }))
  }

  private func save() {
    let success = updateDocument("\(entity.0) gespeichert") { document in
      let name = try WorkbenchFormat.validatedName(name)
      switch editor {
      case .security(let original, let suggested):
        let currency = try WorkbenchFormat.validatedCurrency(currency)
        let previousISIN = (original ?? suggested)?.isin
        let enteredISIN = optional(isin)
        let isin = enteredISIN == previousISIN ? previousISIN : enteredISIN?.uppercased()
        if let isin, isin != previousISIN,
          isin.range(of: #"^[A-Z]{2}[A-Z0-9]{9}[0-9]$"#, options: .regularExpression) == nil
        {
          throw ViewInputError(L10n.text("Die ISIN hat ein ungültiges Format."))
        }
        let current = original.flatMap { old in document.securities.first { $0.id == old.id } }
        if original != nil && current == nil {
          throw ViewInputError(L10n.text("Dieses Wertpapier wurde inzwischen entfernt."))
        }
        var row =
          current ?? suggested ?? Security(id: UUID().uuidString, name: name, currency: currency)
        if row.currency != currency
          && (document.transactions.contains { $0.securityId == row.id } || !row.prices.isEmpty
            || current?.latest != nil)
        {
          throw ViewInputError(
            L10n.text("Bei vorhandenen Kursen oder Buchungen ist die Wertpapierwährung festgelegt."))
        }
        if current == nil, let suggested {
          let quote = discoveryInitialQuote(
            suggested.latest, details: suggested.latestDetails,
            sourceCurrency: suggested.currency, confirmedCurrency: currency)
          row.latest = quote.price
          row.latestDetails = quote.details
        }
        row.name = name
        row.currency = currency
        row.note = optional(note)
        row.isin = isin
        row.wkn = optional(wkn.uppercased())
        row.ticker = optional(ticker)
        row.retired = retired
        if current == nil || current?.feed != nil || feed != "MANUAL" { row.feed = feed }
        if current?.calendar != nil || calendar != "default" { row.calendar = calendar }
        if quotePairExamples[feed] != nil,
          current?.feed != feed || row.ticker != current?.ticker
        {
          let pattern = feed == "BITFINEX" ? #"^[A-Z0-9:]+$"# : #"^[A-Z0-9_]+$"#
          guard let pair = row.ticker?.uppercased(),
            pair.range(of: pattern, options: .regularExpression) != nil
          else { throw ViewInputError(L10n.text("Gib ein gültiges Handelspaar ein.")) }
          row.ticker = pair
        }
        if feed == "ECBSDW", current?.feed != feed || row.ticker != current?.ticker {
          guard let series = row.ticker,
            ecbQuoteSeries.contains(where: { $0.id == series })
              || (series.range(of: #"^[A-Za-z0-9,._/-]+$"#, options: .regularExpression) != nil
                && !series.contains("..") && series.contains("/"))
          else {
            throw ViewInputError(L10n.text("Wähle eine EZB-Reihe oder gib eine gültige Kennung ein."))
          }
        }
        if feed == "EUROSTATHICP", current?.feed != feed || row.ticker != current?.ticker {
          guard let region = row.ticker?.uppercased(),
            region.range(of: #"^[A-Z0-9_]{2,12}$"#, options: .regularExpression) != nil
          else { throw ViewInputError(L10n.text("Gib einen gültigen Eurostat-Regionscode ein.")) }
          row.ticker = region
        }
        if usesFeed("MFAPI") {
          var properties = row.feedProperties ?? [:]
          let code = optional(schemeCode)
          if current?.feed != feed || latestQuote.feed != (current?.latestFeed ?? "")
            || currency != current?.currency
            || code != properties["SCHEMECODE"]
          {
            guard currency == "INR" else {
              throw ViewInputError(L10n.text("Für MFAPI muss die Wertpapierwährung INR sein."))
            }
            guard let code, code.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil
            else { throw ViewInputError(L10n.text("Gib den numerischen MFAPI-Scheme-Code ein.")) }
            properties["SCHEMECODE"] = code
            row.feedProperties = properties
          }
        }
        if usesFeed("AMFIINDIA"),
          current?.feed != feed || latestQuote.feed != (current?.latestFeed ?? "")
            || currency != current?.currency || row.isin != current?.isin
        {
          guard currency == "INR" else {
            throw ViewInputError(L10n.text("Für AMFI India muss die Wertpapierwährung INR sein."))
          }
          guard row.isin != nil else { throw ViewInputError(L10n.text("Gib die ISIN des AMFI-Fonds ein.")) }
        }
        if usesFeed("COINGECKO") {
          var properties = row.feedProperties ?? [:]
          properties["COINGECKOCOINID"] = optional(coinID)
          row.feedProperties = properties.isEmpty ? nil : properties
        }
        if usesFeed("SIFTING") {
          let key = "SIFTINGASSETCLASS"
          var properties = row.feedProperties ?? [:]
          if siftingAssetClass != (properties[key] ?? "stocks") {
            guard siftingAssetClasses.contains(where: { $0.0 == siftingAssetClass }) else {
              throw ViewInputError(L10n.text("Wähle eine gültige Sifting-Anlageklasse."))
            }
            properties[key] = siftingAssetClass
            row.feedProperties = properties
          }
        }
        if usesFeed(QuandlQuoteDraft.feed) { try quandl.apply(to: &row, original: current) }
        if quoteURLFeeds.contains(feed) {
          let url = optional(feedURL)
          if current?.feed != feed || url != current?.feedUrl {
            guard let url, let address = URLComponents(string: url), address.scheme == "https",
              address.host != nil, address.user == nil, address.password == nil
            else {
              throw ViewInputError(L10n.text("Gib eine HTTPS-Adresse ohne Zugangsdaten ein."))
            }
          }
          row.feedUrl = url
        }
        if usesFeed("GENERIC_HTML_TABLE") {
          var properties = row.feedProperties ?? [:]
          if dateColumn != displayedColumn(properties["DATE_COLUMN"]) {
            properties["DATE_COLUMN"] = try storedColumn(dateColumn, label: L10n.text("Datumsspalte"))
          }
          if priceColumn != displayedColumn(properties["PRICE_COLUMN"]) {
            properties["PRICE_COLUMN"] = try storedColumn(priceColumn, label: L10n.text("Kursspalte"))
          }
          properties["DATE_FORMAT"] = optional(dateFormat)
          row.feedProperties = properties.isEmpty ? nil : properties
        }
        if feed == "GENERIC-JSON" {
          try HistoricalJSONQuoteDraft.apply(jsonSettings, to: &row, original: current)
        }
        try latestQuote.apply(to: &row, original: current)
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
          throw ViewInputError(L10n.text("Bei vorhandenen Buchungen ist die Kontowährung festgelegt."))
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
    let success = updateDocument("\(entity.0) gelöscht") { document in
      switch editor {
      case .security:
        guard !document.transactions.contains(where: { $0.securityId == id }),
          !document.plans.contains(where: { $0.securityId == id })
        else {
          throw ViewInputError(L10n.text("Das Wertpapier wird in Buchungen oder Sparplänen verwendet."))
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
          throw ViewInputError(L10n.text("Das Konto wird in Buchungen, Depots oder Sparplänen verwendet."))
        }
        if let group = document.portfolioGroups?.first(where: { $0.accountIds.contains(id) }) {
          throw ViewInputError(L10n.text("Das Konto gehört zur Kontengruppe „%@“.", group.name))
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
          throw ViewInputError(L10n.text("Das Depot wird in Buchungen oder Sparplänen verwendet."))
        }
        if let group = document.portfolioGroups?.first(where: { $0.portfolioIds.contains(id) }) {
          throw ViewInputError(L10n.text("Das Depot gehört zur Kontengruppe „%@“.", group.name))
        }
        document.portfolios.removeAll { $0.id == id }
      default: break
      }
    }
    complete(success)
  }

  private func updateDocument(
    _ description: String, _ edit: (inout PortfolioDocument) throws -> Void
  ) -> Bool {
    session.commit(in: model) { model.updateDocument(description, edit) }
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
  let target: PriceEditTarget
  @ObservedObject var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var date: Date
  @State private var amount: String
  @State private var error: String?
  @State private var confirmation: Confirmation?
  @State private var confirming = false

  private enum Confirmation {
    case delete
    case replace(Price, previous: Price)

    var title: String {
      switch self {
      case .delete: L10n.text("Kurs löschen?")
      case .replace: L10n.text("Vorhandenen historischen Kurs ersetzen?")
      }
    }
  }

  init(security: Security, price: Price?, target: PriceEditTarget, model: AppModel) {
    self.security = security
    self.price = price
    self.target = target
    self.model = model
    _date = State(initialValue: WorkbenchFormat.day(price?.date) ?? Date())
    _amount = State(initialValue: price?.value ?? "")
  }

  var body: some View {
    let title = switch (target, price == nil) {
    case (.latest, true): L10n.text("Letzten Kurs erfassen")
    case (.latest, false): L10n.text("Letzten Kurs bearbeiten")
    case (.history, true): L10n.text("Historischen Kurs erfassen")
    case (.history, false): L10n.text("Historischen Kurs bearbeiten")
    }
    SheetLayout(
      title: title, subtitle: security.name,
      error: error, actionTitle: L10n.text("Speichern"), cancel: { dismiss() }, submit: submit
    ) {
      DatePicker(L10n.text("Datum"), selection: $date, displayedComponents: .date)
      TextField(L10n.text("Kurs in %@", security.currency), text: $amount)
      if target == .latest, let details = security.latestDetails,
        details.high != nil || details.low != nil || details.volume != nil
      {
        Text(L10n.text("Tageshoch, Tagestief und Volumen bleiben bei einer Kursänderung erhalten."))
          .font(.caption).foregroundStyle(.secondary)
      }
      if price != nil { Button(L10n.text("Kurs löschen …"), role: .destructive) { ask(.delete) } }
    }
    .onChange(of: hidesFinancialValues) { _, hidden in
      if hidden {
        confirming = false
        confirmation = nil
      }
    }
    .confirmationDialog(
      confirmation?.title ?? L10n.text("Kurs ändern"), isPresented: $confirming, titleVisibility: .visible,
      presenting: confirmation
    ) { action in
      switch action {
      case .delete:
        Button(L10n.text("Löschen"), role: .destructive) { save(nil) }
      case .replace(let replacement, let previous):
        Button(L10n.text("Kurs ersetzen"), role: .destructive) { save(replacement, replacing: previous) }
      }
      Button(L10n.text("Abbrechen"), role: .cancel) {}
    } message: { action in
      switch action {
      case .delete:
        Text(
          target == .latest
            ? L10n.text("Der separat gespeicherte letzte Kurs wird gelöscht.")
            : L10n.text("Der historische Kurs vom %@ wird gelöscht.", WorkbenchFormat.dayLabel(price?.date)))
      case .replace(let replacement, let previous):
        if hidesFinancialValues {
          Text(FinancialVisibility.hiddenLabel)
        } else {
          Text(
            L10n.text(
              "Am %@ wird %@ durch %@ ersetzt.", WorkbenchFormat.dayLabel(previous.date),
              WorkbenchFormat.quote(previous.value, security.currency),
              WorkbenchFormat.quote(replacement.value, security.currency))
          )
        }
      }
    }
  }

  private func ask(_ action: Confirmation) {
    error = nil
    confirmation = action
    confirming = true
  }

  private func submit() {
    do {
      let amount = try WorkbenchFormat.localizedDecimal(amount, label: L10n.text("Kurs"))
      guard (WorkbenchFormat.decimal(amount) ?? 0) > 0 else {
        throw ViewInputError(L10n.text("Der Kurs muss größer als null sein."))
      }
      save(Price(date: WorkbenchFormat.iso(date), value: amount))
    } catch { self.error = error.localizedDescription }
  }

  private func save(_ replacement: Price?, replacing confirmed: Price? = nil) {
    var collision: Price?
    let kind = target == .latest ? "Letzter Kurs" : "Historischer Kurs"
    if model.updateDocument(
      "\(kind) \(replacement == nil ? "gelöscht" : "gespeichert")",
      { document in
        guard let i = document.securities.firstIndex(where: { $0.id == security.id }) else {
          throw ViewInputError(L10n.text("Das Wertpapier fehlt."))
        }
        do {
          try applyManualPrice(
            replacement, original: price, target: target, replacing: confirmed,
            originalDetails: security.latestDetails,
            to: &document.securities[i])
        } catch PriceEditError.dateOccupied(let previous) {
          collision = previous
          throw PriceEditError.dateOccupied(previous)
        }
      })
    {
      dismiss()
    } else if let collision, let replacement {
      model.error = nil
      ask(.replace(replacement, previous: collision))
    } else {
      error = model.error
      model.error = nil
    }
  }
}

private struct TransactionEditor: View {
  let row: PortfolioCore.Transaction?
  private let copyDraft: BookingCopyDraft?
  private let linkedTransfer: PortfolioCore.Transaction?
  @ObservedObject var model: AppModel
  let session: EditorSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.assetVisibility) private var visibility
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
  @State private var foreignGross: ForeignGrossDraft
  @State private var exDate: DividendExDateDraft
  @State private var error: String?
  @State private var deleting = false

  init(
    row: PortfolioCore.Transaction?, context: BookingContext?, session: EditorSession,
    model: AppModel,
    copyDraft: BookingCopyDraft? = nil
  ) {
    self.row = row
    self.model = model
    self.session = session
    self.copyDraft = copyDraft
    let linkedTransfer: PortfolioCore.Transaction? =
      if let row, row.ownerType == "account", let group = row.crossEntryId,
        ["TRANSFER_IN", "TRANSFER_OUT"].contains(row.type)
      {
        model.document.transactions.first {
          $0.crossEntryId == group && $0.id != row.id && $0.ownerType == "account"
        }
      } else { nil }
    self.linkedTransfer = linkedTransfer
    let defaults = BookingDefaults(model.document, context: context)
    let seed = row ?? copyDraft?.source
    _ownerType = State(initialValue: seed?.ownerType ?? defaults.ownerType)
    _ownerId = State(initialValue: seed?.ownerId ?? defaults.ownerId)
    _type = State(initialValue: seed?.type ?? defaults.type)
    _date = State(initialValue: WorkbenchFormat.day(seed?.date) ?? Date())
    _exDate = State(initialValue: DividendExDateDraft(row?.exDate))
    _time = State(initialValue: WorkbenchFormat.transactionTime(seed?.date))
    _amount = State(initialValue: seed?.amount ?? "")
    _currency = State(initialValue: seed?.currency ?? defaults.currency)
    _shares = State(initialValue: row?.shares ?? "")
    _securityId = State(initialValue: row?.securityId ?? defaults.securityId)
    _note = State(initialValue: seed?.note ?? "")
    _peer = State(initialValue: defaults.peerAccountId)
    _targetAmount = State(initialValue: linkedTransfer?.amount ?? "")
    _fee = State(initialValue: row?.units.first(where: { $0.type == "FEE" })?.amount ?? "")
    _tax = State(initialValue: row?.units.first(where: { $0.type == "TAX" })?.amount ?? "")
    let originalSecurity = model.document.securities.first { $0.id == row?.securityId }
    let originalPair = row.flatMap {
      ForeignGrossDraft.pair(
        type: $0.type, securityCurrency: originalSecurity?.currency, bookingCurrency: $0.currency)
    }
    _foreignGross = State(initialValue: ForeignGrossDraft(original: row, pair: originalPair))
  }

  private var document: PortfolioDocument { model.document }
  private var isPortfolio: Bool { ownerType == "portfolio" }
  private var isTrade: Bool { isPortfolio && ["BUY", "SELL"].contains(type) }
  private var includesSecurity: Bool {
    isPortfolio || type == "DIVIDENDS" || row?.securityId != nil
  }
  private var showUnits: Bool {
    isTrade || type == "DIVIDENDS"
      || row?.units.contains(where: { $0.type == "FEE" || $0.type == "TAX" }) == true
  }
  private var editableUnits: Bool {
    let units = row?.units.filter { $0.type == "FEE" || $0.type == "TAX" } ?? []
    return Set(units.map(\.type)).count == units.count
      && units.allSatisfy {
        $0.forexCurrency == nil && $0.forexAmount == nil && $0.exchangeRate == nil
          && $0.currency == row?.currency
      }
  }
  private var foreignPair: CurrencyPair? {
    ForeignGrossDraft.pair(
      type: type, securityCurrency: document.securities.first { $0.id == securityId }?.currency,
      bookingCurrency: currency)
  }
  private var targetCurrency: String? {
    linkedTransfer?.currency ?? document.accounts.first { $0.id == target }?.currency
  }

  var body: some View {
    let labels = BookingImportLabels(document)
    SheetLayout(
      title: copyDraft != nil
        ? L10n.text("Buchung duplizieren") : row == nil ? L10n.text("Buchung erfassen") : L10n.text("Buchung bearbeiten"),
      subtitle: copyDraft != nil
        ? L10n.text("Bearbeite die Angaben für die neue Kontobuchung.")
        : row?.crossEntryId == nil ? nil : L10n.text("Mit Gegenbuchung verknüpft"),
      error: error,
      actionTitle: copyDraft == nil ? L10n.text("Speichern") : L10n.text("Als neue Buchung speichern"),
      cancel: { dismiss() }, submit: save
    ) {
      Picker(L10n.text("Bereich"), selection: $ownerType) {
        Text(L10n.text("Konto")).tag("account")
        Text(L10n.text("Depot")).tag("portfolio")
      }.disabled(row != nil || copyDraft != nil)
      Picker(isPortfolio ? L10n.text("Depot") : L10n.text("Konto"), selection: $ownerId) {
        Text(L10n.text("Bitte wählen")).tag("")
        if isPortfolio {
          ForEach(visibility.portfolios(in: document, retaining: [ownerId])) { value in
            Text(assetStatusLabel(labels.portfolio(value.id), retired: value.retired)).tag(value.id)
          }
        } else {
          let accounts =
            copyDraft.map { draft in
              document.accounts.filter { $0.currency == draft.source.currency }
            } ?? document.accounts
          ForEach(accounts) { value in
            Text(labels.account(value.id)).tag(value.id)
          }
        }
      }.disabled(row != nil)
      Picker(L10n.text("Buchungsart"), selection: $type) {
        let choices =
          copyDraft != nil
          ? BookingCopyDraft.types
          : isPortfolio ? portfolioBookingTypes : accountBookingTypes
        if !choices.contains(type) { Text(bookingLabel(type)).tag(type) }
        ForEach(choices, id: \.self) { Text(bookingLabel($0)).tag($0) }
      }.disabled(row != nil)
      DatePicker(L10n.text("Datum"), selection: $date, displayedComponents: .date)
      TextField(L10n.text("Uhrzeit"), text: $time, prompt: Text("HH:MM:SS · optional"))
        .help(L10n.text("Stunden und Minuten eingeben, bei Bedarf mit Sekunden."))
      if row == nil && isTrade {
        Picker(L10n.text("Verrechnungskonto"), selection: $peer) {
          Text(L10n.text("Bitte wählen")).tag("")
          ForEach(document.accounts) { value in
            Text(labels.account(value.id)).tag(value.id)
          }
        }
      }
      if row == nil && type == "TRANSFER_OUT" {
        targetFields(labels)
      } else if let linkedTransfer {
        let accountName = document.accounts.first { $0.id == linkedTransfer.ownerId }?.name ?? "—"
        LabeledContent(L10n.text("Gegenkonto"), value: "\(accountName) · \(linkedTransfer.currency)")
        if linkedTransfer.currency != row?.currency {
          TextField(L10n.text("Gegenbetrag in %@", linkedTransfer.currency), text: $targetAmount)
        }
      }
      if includesSecurity {
        Picker(L10n.text("Wertpapier"), selection: $securityId) {
          Text(L10n.text("Bitte wählen")).tag("")
          ForEach(visibility.securities(in: document, retaining: [securityId])) { value in
            Text(assetStatusLabel(value.name, retired: value.retired)).tag(value.id)
          }
        }
      }
      if !isPortfolio && type == "DIVIDENDS" {
        DividendExDateFields(
          draft: $exDate, bookingDate: date,
          security: document.securities.first { $0.id == securityId })
      }
      TextField(L10n.text("Betrag"), text: $amount)
      if linkedTransfer != nil || copyDraft != nil {
        LabeledContent(L10n.text("Währung"), value: currency)
      } else {
        TextField(L10n.text("Währung"), text: $currency)
      }
      if isPortfolio || type == "DIVIDENDS" { TextField(L10n.text("Stück"), text: $shares) }
      if showUnits {
        if editableUnits {
          TextField(L10n.text("Gebühren"), text: $fee)
          TextField(L10n.text("Steuern"), text: $tax)
        } else {
          Text(L10n.text("Die importierten Gebühren und Steuereinheiten bleiben erhalten.")).font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      if let foreignPair { foreignFields(foreignPair) }
      TextField(L10n.text("Notiz"), text: $note, axis: .vertical).lineLimit(2...4)
      if row != nil { Button(L10n.text("Buchung löschen …"), role: .destructive) { deleting = true } }
    }
    .onChange(of: ownerType) { _, value in
      type = value == "portfolio" ? "BUY" : "DEPOSIT"
      let selected =
        (value == "portfolio"
          ? document.portfolios.first { $0.retired != true }?.id : document.accounts.first?.id) ?? ""
      if ownerId == selected { updateOwnerDefaults(selected) }
      ownerId = selected
    }
    .onChange(of: ownerId) { _, value in
      updateOwnerDefaults(value)
    }
    .onChange(of: peer) { _, value in
      if let account = document.accounts.first(where: { $0.id == value }) {
        currency = account.currency
      }
    }
    .onChange(of: foreignPair) { _, value in
      foreignGross = ForeignGrossDraft(original: row, pair: value)
    }
    .confirmationDialog(L10n.text("Buchung löschen?"), isPresented: $deleting, titleVisibility: .visible) {
      Button(L10n.text("Endgültig löschen"), role: .destructive, action: remove)
      Button(L10n.text("Abbrechen"), role: .cancel) {}
    } message: {
      Text(
        row?.crossEntryId == nil
          ? L10n.text("Die Buchung wird aus dem Portfolio entfernt.")
          : L10n.text("Die Buchung und ihre Gegenbuchung werden entfernt."))
    }
  }

  private func updateOwnerDefaults(_ id: String) {
    if isPortfolio {
      peer = document.portfolios.first(where: { $0.id == id })?.referenceAccountId ?? ""
    } else {
      peer = ""
    }
    let accountId = isPortfolio ? peer : id
    currency = document.accounts.first(where: { $0.id == accountId })?.currency
      ?? document.baseCurrency
    target = ""
  }

  private func targetFields(_ labels: BookingImportLabels) -> some View {
    Group {
      Picker(isPortfolio ? L10n.text("Zieldepot") : L10n.text("Zielkonto"), selection: $target) {
        Text(L10n.text("Bitte wählen")).tag("")
        if isPortfolio {
          let portfolios = visibility.portfolios(in: document, retaining: [target])
          ForEach(portfolios.filter { $0.id != ownerId }) { value in
            Text(assetStatusLabel(labels.portfolio(value.id), retired: value.retired)).tag(value.id)
          }
        } else {
          ForEach(document.accounts.filter { $0.id != ownerId }) { value in
            Text(labels.account(value.id)).tag(value.id)
          }
        }
      }.onChange(of: target) { _, _ in targetAmount = "" }
      if !isPortfolio, let targetCurrency,
        targetCurrency != WorkbenchFormat.trimmed(currency).uppercased()
      {
        TextField(L10n.text("Zielbetrag in %@", targetCurrency), text: $targetAmount)
      }
    }
  }

  @ViewBuilder private func foreignFields(_ pair: CurrencyPair) -> some View {
    Section(L10n.text("Fremdwährungsbeleg")) {
      if (row?.units.filter { $0.type == "GROSS_VALUE" }.count ?? 0) > 1 {
        Text(L10n.text("Die importierten Umrechnungseinheiten bleiben erhalten."))
          .font(.caption).foregroundStyle(.secondary)
      } else {
        TextField(L10n.text("Bruttobetrag in %@", pair.base), text: $foreignGross.amount)
        TextField(L10n.text("Wechselkurs (%@ je %@)", pair.quote, pair.base), text: $foreignGross.rate)
        Text(
          type == "BUY"
            ? L10n.text("Der Buchungsbetrag entspricht der Belastung einschließlich Gebühren und Steuern.")
            : L10n.text("Der Buchungsbetrag entspricht der Gutschrift nach Gebühren und Steuern.")
        ).font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func save() {
    do {
      if let copyDraft {
        let transaction = try copyDraft.transaction(
          ownerId: ownerId, type: type, date: date, time: time, amount: amount, note: note,
          in: document, stamp: DocumentStamp(model))
        finishSave(transaction)
        return
      }
      guard !ownerId.isEmpty else { throw ViewInputError(L10n.text("Wähle ein Konto oder Depot aus.")) }
      if isPortfolio || type == "DIVIDENDS" {
        guard !securityId.isEmpty else { throw ViewInputError(L10n.text("Wähle ein Wertpapier aus.")) }
      }
      if row == nil && isTrade && peer.isEmpty {
        throw ViewInputError(L10n.text("Wähle ein Verrechnungskonto aus."))
      }
      if row == nil && type == "TRANSFER_OUT" && target.isEmpty {
        throw ViewInputError(L10n.text("Wähle ein Ziel für die Umbuchung aus."))
      }
      let currency = try WorkbenchFormat.validatedCurrency(currency)
      let enteredAmount = try WorkbenchFormat.localizedDecimal(amount, label: L10n.text("Betrag"))
      let amount =
        if let row, WorkbenchFormat.decimal(row.amount) == WorkbenchFormat.decimal(enteredAmount) {
          row.amount
        } else { enteredAmount }
      let shares = try WorkbenchFormat.localizedDecimal(
        shares.isEmpty ? "0" : shares, label: L10n.text("Stück"))
      if isPortfolio && (WorkbenchFormat.decimal(shares) ?? 0) <= 0 {
        throw ViewInputError(L10n.text("Die Stückzahl muss größer als null sein."))
      }
      var units = row?.units ?? []
      if showUnits && editableUnits {
        units = try editedTransactionCharges(units, fee: fee, tax: tax, currency: currency)
      }
      let counterpartAmount: String?
      if let targetCurrency, targetCurrency != currency,
        linkedTransfer != nil || (row == nil && type == "TRANSFER_OUT" && !isPortfolio)
      {
        let label = linkedTransfer == nil ? L10n.text("Zielbetrag") : L10n.text("Gegenbetrag")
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
      var transaction = PortfolioCore.Transaction(
        id: row?.id ?? UUID().uuidString, ownerType: ownerType, ownerId: ownerId, type: type,
        date: date, amount: amount, currency: currency, shares: shares,
        securityId: includesSecurity ? optional(securityId) : nil, note: optional(note),
        crossEntryId: row?.crossEntryId,
        units: units, sourcePath: row?.sourcePath,
        exDate: !isPortfolio && type == "DIVIDENDS" ? exDate.value : row?.exDate)
      try foreignGross.apply(to: &transaction, original: row, pair: foreignPair)
      finishSave(
        transaction, peerAccountId: optional(peer), targetOwnerId: optional(target),
        targetAmount: counterpartAmount)
    } catch { self.error = error.localizedDescription }
  }

  private func finishSave(
    _ transaction: PortfolioCore.Transaction, peerAccountId: String? = nil,
    targetOwnerId: String? = nil, targetAmount: String? = nil
  ) {
    if session.commit(
      in: model,
      {
        model.saveTransaction(
          transaction, peerAccountId: peerAccountId, targetOwnerId: targetOwnerId,
          targetAmount: targetAmount)
      })
    {
      dismiss()
    } else {
      error = model.error
      model.error = nil
    }
  }

  private func remove() {
    guard let id = row?.id else { return }
    if session.commit(in: model, { model.deleteTransaction(id) }) {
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

let quoteProviders: [(String, String)] = [
  ("MANUAL", L10n.text("Manuell")), ("YAHOO", "Yahoo Finance"),
  ("YAHOO-ADJUSTEDCLOSE", L10n.text("Yahoo Finance (bereinigt)")),
  ("KRAKEN", "Kraken"), ("COINGECKO", "CoinGecko"), ("GENERIC_HTML_TABLE", L10n.text("HTML-Kurstabelle")),
  ("PP", "Portfolio Performance"), ("GENERIC-JSON", L10n.text("JSON-Kursquelle")),
  ("ALPHAVANTAGE", "Alpha Vantage"), ("EODHISTORICALDATA", "EOD Historical Data"),
  ("BINANCE", "Binance"), ("BINANCEUSDSMFUTURE", "Binance USD-M Futures"),
  ("BITFINEX", "Bitfinex"), ("MEXC", "MEXC"),
  ("MFAPI", L10n.text("MFAPI (indische Fonds)")), ("TWELVEDATA", "Twelve Data"),
  ("AMFIINDIA", "AMFI India"),
  ("ECBSDW", L10n.text("EZB-Datenportal")),
  ("EUROSTATHICP", L10n.text("Eurostat-Verbraucherpreisindex")),
  ("CREDITSUISSE_HTML_TABLE", "Credit Suisse NAV"), ("SIFTING", "Sifting"),
  ("LEEWAY", "Leeway"),
  ("FINNHUB-CANDLE", "Finnhub"), (QuandlQuoteDraft.feed, "Nasdaq Data Link (Quandl)"),
]

private let requiredQuoteKeys: Set<String> = [
  "ALPHAVANTAGE", "EODHISTORICALDATA", "TWELVEDATA", "SIFTING", "LEEWAY", "FINNHUB-CANDLE",
  QuandlQuoteDraft.feed,
]
private let siftingAssetClasses = [
  ("stocks", L10n.text("Aktien")), ("forex", L10n.text("Devisen")), ("crypto", L10n.text("Kryptowährungen")),
  ("commodities", L10n.text("Rohstoffe")),
]

private let quotePairExamples = [
  "BINANCE": "BTCUSDT", "BINANCEUSDSMFUTURE": "BTCUSDT", "BITFINEX": "BTCUSD", "MEXC": "BTCUSDT",
]

let latestQuoteProviders = quoteProviders.filter { !["ECBSDW", "EUROSTATHICP"].contains($0.0) }

private let latestJSONLabels: [(String, String)] = [
  ("HIGH", L10n.text("Pfad zum Tageshoch")), ("LOW", L10n.text("Pfad zum Tagestief")), ("VOLUME", L10n.text("Pfad zum Volumen")),
  ("DATE-FORMAT", L10n.text("Datumsformat")), ("DATE-TIMEZONE", L10n.text("Zeitzone")),
  ("DATE-LOCALE", L10n.text("Sprachregion")), ("FACTOR", L10n.text("Kursfaktor")),
]

let marketCalendars: [(String, String)] = [
  ("default", L10n.text("Standard")), ("minimum", L10n.text("Wochenenden")), ("TARGET2", "TARGET2"),
  ("de", L10n.text("Deutschland")), ("nyse", "New York Stock Exchange"), ("euronext", "Euronext"),
  ("six", "SIX Swiss Exchange"), ("asx", "Australian Securities Exchange"),
  ("lse", "London Stock Exchange"), ("sse", "Shanghai Stock Exchange"),
  ("tsx", "Toronto Stock Exchange"), ("empty", L10n.text("Alle Tage")),
  ("first-of-the-month", L10n.text("Erster Tag des Monats")),
]

private func displayedColumn(_ raw: String?) -> String {
  guard let raw, let index = Int(raw), index >= 0, index < Int.max else { return "" }
  return String(index + 1)
}

private func storedColumn(_ raw: String, label: String) throws -> String? {
  guard let value = optional(raw) else { return nil }
  guard let index = Int(value), (1...512).contains(index) else {
    throw ViewInputError(L10n.text("%@: Gib eine Spaltennummer zwischen 1 und 512 ein.", label))
  }
  return String(index - 1)
}
