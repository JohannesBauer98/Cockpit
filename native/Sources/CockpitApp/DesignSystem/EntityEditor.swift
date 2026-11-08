import AppContracts
import AppInterface
import Foundation
import PortfolioCore
import PortfolioMarketData
import SwiftUI

package struct EntityEditor: View {
  package let editor: NativeEditor
  package let session: EditorSession
  @ObservedObject package var model: FeatureModel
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
  @State private var correctingCurrency = false

  package init(editor: NativeEditor, session: EditorSession, model: FeatureModel) {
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
      _dateColumn = State(
        initialValue: displayedColumn(row?.feedProperties?["DATE_COLUMN"]))
      _priceColumn = State(
        initialValue: displayedColumn(row?.feedProperties?["PRICE_COLUMN"]))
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

  package var body: some View {
    Group {
      if case .account = editor {
        AccountEditorForm(
          name: $name, currency: $currency, note: $note, retired: $retired,
          isEditing: entity.1 != nil, currencies: currencyChoices, error: error,
          cancel: { dismiss() }, submit: save, delete: { deleting = true })
      } else {
        standardEditor
      }
    }
    .sheet(isPresented: $correctingCurrency) {
      IndexCurrencyRepairSheet(model: model, securityId: entity.1, onSaved: { dismiss() })
    }
    .confirmationDialog(
      L10n.text("Delete %@?", L10n.legacyText(entity.0)), isPresented: $deleting,
      titleVisibility: .visible
    ) {
      Button(L10n.text("Delete Permanently"), role: .destructive, action: remove)
      Button(L10n.text("Cancel"), role: .cancel) {}
    } message: {
      Text(L10n.text("The entry will be removed from the current portfolio."))
    }
  }

  private var standardEditor: some View {
    let entityTitle = L10n.legacyText(entity.0)
    return SheetLayout(
      title: L10n.legacyText(entity.1 == nil ? "%@ hinzufügen" : "%@ bearbeiten", entityTitle),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      if case .portfolio = editor {
        Picker(L10n.text("Reference Account"), selection: $account) {
          Text(L10n.text("No Account")).tag("")
          ForEach(model.document.accounts) { row in
            Text("\(row.name) · \(row.currency)").tag(row.id)
          }
        }
      } else {
        TextField(L10n.text("Currency"), text: $currency)
        if case .security(let existing?, _) = editor,
          canRepairYahooIndexCurrency(existing, in: model.document) {
          Button(L10n.text("Correct index currency …")) { correctingCurrency = true }
          Text(L10n.text("Review existing values before changing the index quote currency."))
            .font(.caption).foregroundStyle(.secondary)
        }
        if case .security(nil, let suggested?) = editor, suggested.currency.isEmpty {
          Menu(L10n.text("Choose Currency")) {
            if let base = discoveryCurrency(model.document.baseCurrency) {
              Button(L10n.text("Use Base Currency %@", base)) { currency = base }
              Divider()
            }
            ForEach(currencyChoices, id: \.self) { code in
              Button(code) { currency = code }
            }
          }
          Text(L10n.text("Choose the quote currency for this listing or enter a currency code."))
            .font(.caption).foregroundStyle(.secondary)
        }
        if case .security(nil, let suggested?) = editor, let price = suggested.latest {
          if WorkbenchFormat.trimmed(currency).uppercased() == suggested.currency {
            LabeledContent(L10n.text("Provided Latest Quote")) {
              Text(
                "\(WorkbenchFormat.quote(price.value, suggested.currency)) · \(WorkbenchFormat.dayLabel(price.date))"
              )
              .monospacedDigit()
            }
          } else {
            Text(
              L10n.text(
                "The provided quote is in %@. Select that currency to use the quote.",
                suggested.currency)
            )
            .font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      if case .security = editor {
        TextField("ISIN", text: $isin)
        TextField("WKN", text: $wkn)
        if feed == "ECBSDW" {
          Picker(L10n.text("ECB Data Series"), selection: $ticker) {
            Text(L10n.text("Please select")).tag("")
            if !ticker.isEmpty && !ecbQuoteSeries.contains(where: { $0.id == ticker }) {
              Text(ticker).tag(ticker)
            }
            ForEach(ecbQuoteSeries) { series in Text(series.title).tag(series.id) }
          }
          TextField(L10n.text("Data Series ID"), text: $ticker)
        } else if let pair = quotePairExamples[feed] {
          TextField(L10n.text("Trading Pair"), text: $ticker, prompt: Text(pair))
        } else if feed == "TWELVEDATA" {
          TextField("Ticker", text: $ticker, prompt: Text("AAPL.XNAS"))
        } else if feed == "LEEWAY" {
          TextField("Ticker", text: $ticker, prompt: Text("SYMBOL.EXCHANGE"))
        } else if feed == "EUROSTATHICP" {
          TextField(
            L10n.text("Region Code"), text: $ticker, prompt: Text(L10n.text("DE, EA or AT")))
        } else {
          TextField("Ticker", text: $ticker)
        }
        Picker(L10n.text("Quote Provider"), selection: $feed) {
          if !quoteProviders.contains(where: { $0.0 == feed }) {
            Text(quoteProviderTitle(feed)).tag(feed)
          }
          ForEach(quoteProviders, id: \.0) { Text($0.1).tag($0.0) }
        }
        if requiredQuoteKeys.contains(feed),
          !model.configuredQuoteProviders.contains(feed)
        {
          Text(L10n.text("Add the API key for quote updates in Settings."))
            .font(.caption).foregroundStyle(.secondary)
        }
        if usesFeed("COINGECKO") { TextField(L10n.text("CoinGecko Coin ID"), text: $coinID) }
        if usesFeed("MFAPI") {
          TextField(L10n.text("MFAPI Scheme Code"), text: $schemeCode)
          Text(L10n.text("MFAPI quotes are published in Indian rupees (INR)."))
            .font(.caption).foregroundStyle(.secondary)
        }
        if usesFeed("AMFIINDIA") {
          Text(
            L10n.text(
              "AMFI provides the latest published fund price in INR for the ISIN. Repeated updates build a quote history."
            )
          )
          .font(.caption).foregroundStyle(.secondary)
        }
        if usesFeed("SIFTING") {
          Picker(L10n.text("Sifting Asset Class"), selection: $siftingAssetClass) {
            if !siftingAssetClasses.contains(where: { $0.0 == siftingAssetClass }) {
              Text(L10n.text("Imported: %@", siftingAssetClass)).tag(siftingAssetClass)
            }
            ForEach(siftingAssetClasses, id: \.0) { Text($0.1).tag($0.0) }
          }
          Text(
            L10n.text(
              "The asset class applies to both historical quotes and the latest quote from Sifting."
            )
          )
          .font(.caption).foregroundStyle(.secondary)
        }
        if usesFeed(QuandlQuoteDraft.feed) {
          TextField(L10n.text("Dataset Code"), text: $quandl.code, prompt: Text("DATABASE/DATASET"))
          TextField(
            L10n.text("Optional Closing Price Column"), text: $quandl.close, prompt: Text("Close"))
          Text(
            L10n.text(
              "The dataset code and column name apply to both historical quotes and the latest quote from Nasdaq Data Link."
            )
          )
          .font(.caption).foregroundStyle(.secondary)
        }
        if quoteURLFeeds.contains(feed) {
          TextField(L10n.text("HTTPS URL"), text: $feedURL)
        }
        if usesFeed("GENERIC_HTML_TABLE") {
          Section(L10n.text("Optional Table Settings")) {
            TextField(L10n.text("Date Column (Starting at 1)"), text: $dateColumn)
            TextField(L10n.text("Price Column (Starting at 1)"), text: $priceColumn)
            TextField(L10n.text("Date Format"), text: $dateFormat, prompt: Text("dd.MM.yyyy"))
          }
        }
        if feed == "GENERIC-JSON" {
          TextField(
            L10n.text("JSON Path to Date"), text: jsonSetting("GENERIC-JSON-DATE"),
            prompt: Text("$.data[*].date"))
          TextField(
            L10n.text("JSON Path to Closing Price"), text: jsonSetting("GENERIC-JSON-CLOSE"),
            prompt: Text("$.data[*].close"))
          Text(
            L10n.text(
              "JSON paths support fields, array indices, wildcards and basic filters. Quote updates report unsupported expressions."
            )
          )
          .font(.caption).foregroundStyle(.secondary)
          Section(L10n.text("Optional JSON Settings")) {
            TextField(
              L10n.text("Date Format"), text: jsonSetting("GENERIC-JSON-DATE-FORMAT"),
              prompt: Text("yyyy-MM-dd"))
            TextField(
              L10n.text("Time Zone"), text: jsonSetting("GENERIC-JSON-DATE-TIMEZONE"),
              prompt: Text("Europe/Berlin"))
            TextField(
              L10n.text("Locale"), text: jsonSetting("GENERIC-JSON-DATE-LOCALE"),
              prompt: Text("de_DE"))
            TextField(
              L10n.text("Price Factor"), text: jsonSetting("GENERIC-JSON-FACTOR"), prompt: Text("1")
            )
            jsonFactorHint
          }
        }
        latestFeedFields
        Picker(L10n.text("Trading Calendar"), selection: $calendar) {
          if !marketCalendars.contains(where: { $0.0 == calendar }) {
            Text(L10n.text("Imported: %@", calendar)).tag(calendar)
          }
          ForEach(marketCalendars, id: \.0) { Text($0.1).tag($0.0) }
        }
        SecurityAttributeEditor(draft: $securityAttributes, currency: currency)
      }
      TextField(L10n.text("Note"), text: $note, axis: .vertical).lineLimit(2...4)
      Toggle(L10n.text("Inactive"), isOn: $retired)
      if entity.1 != nil {
        Button(L10n.text("Delete %@ …", entityTitle), role: .destructive) { deleting = true }
      }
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
    Section(L10n.text("Latest Quote")) {
      Picker(L10n.text("Quote Source"), selection: $latestQuote.feed) {
        Text(L10n.text("Same as Historical Quotes")).tag("")
        if !latestQuote.feed.isEmpty
          && !latestQuoteProviders.contains(where: { $0.0 == latestQuote.feed })
        {
          Text(quoteProviderTitle(latestQuote.feed)).tag(latestQuote.feed)
        }
        ForEach(latestQuoteProviders, id: \.0) { Text($0.1).tag($0.0) }
      }
      if latestEffectiveFeed != "MANUAL" {
        if let pair = quotePairExamples[latestEffectiveFeed] {
          TextField(
            L10n.text("Alternate Trading Pair"), text: $latestQuote.ticker, prompt: Text(pair))
        } else {
          TextField(L10n.text("Alternate Ticker Symbol"), text: $latestQuote.ticker)
        }
        if requiredQuoteKeys.contains(latestEffectiveFeed),
          !model.configuredQuoteProviders.contains(latestEffectiveFeed)
        {
          Text(L10n.text("Add an API key for this source in Settings."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      if quoteURLFeeds.contains(latestQuote.feed) {
        TextField(L10n.text("HTTPS URL for Latest Quote"), text: $latestQuote.url)
      }
      if latestQuote.feed == "GENERIC-JSON" { latestJSONFields }
    }
  }

  @ViewBuilder private var latestJSONFields: some View {
    latestJSONField("DATE", label: L10n.text("Path to Date"))
    latestJSONField("CLOSE", label: L10n.text("Path to Closing Price"))
    DisclosureGroup(L10n.text("Optional JSON Fields")) {
      ForEach(latestJSONLabels, id: \.0) { field, label in
        latestJSONField(field, label: label)
      }
      jsonFactorHint
    }
  }

  private var jsonFactorHint: some View {
    Text(L10n.text("Enter a positive price factor with up to eight decimal places."))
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
          throw ViewInputError(L10n.text("The ISIN format is invalid."))
        }
        let current = original.flatMap { old in document.securities.first { $0.id == old.id } }
        if original != nil && current == nil {
          throw ViewInputError(L10n.text("This security has been removed."))
        }
        var row =
          current ?? suggested ?? Security(id: UUID().uuidString, name: name, currency: currency)
        if row.currency != currency
          && (document.transactions.contains { $0.securityId == row.id } || !row.prices.isEmpty
            || current?.latest != nil)
        {
          throw ViewInputError(
            L10n.text("The security currency is fixed once quotes or transactions exist."))
        }
        if current == nil, let suggested {
          let quote = discoveryInitialQuote(
            suggested.latest, details: suggested.latestDetails,
            sourceCurrency: suggested.currency, confirmedCurrency: currency)
          row.latest = quote.price
          row.latestDetails = quote.details
        }
        if let current, canRepairYahooIndexCurrency(current, in: document), currency != current.currency {
          throw ViewInputError(L10n.text("Use Correct index currency to review and migrate existing quotes."))
        }
        if current == nil, ["^GSPC", "^NDX"].contains(ticker),
          ["YAHOO", "YAHOO-ADJUSTEDCLOSE"].contains(feed), currency != "USD" {
          throw ViewInputError(L10n.text("These Yahoo indices require USD as the quote currency. EUR reports convert the values automatically."))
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
          else { throw ViewInputError(L10n.text("Enter a valid trading pair.")) }
          row.ticker = pair
        }
        if feed == "ECBSDW", current?.feed != feed || row.ticker != current?.ticker {
          guard let series = row.ticker,
            ecbQuoteSeries.contains(where: { $0.id == series })
              || (series.range(of: #"^[A-Za-z0-9,._/-]+$"#, options: .regularExpression) != nil
                && !series.contains("..") && series.contains("/"))
          else {
            throw ViewInputError(L10n.text("Select an ECB series or enter a valid ID."))
          }
        }
        if feed == "EUROSTATHICP", current?.feed != feed || row.ticker != current?.ticker {
          guard let region = row.ticker?.uppercased(),
            region.range(of: #"^[A-Z0-9_]{2,12}$"#, options: .regularExpression) != nil
          else { throw ViewInputError(L10n.text("Enter a valid Eurostat region code.")) }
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
              throw ViewInputError(L10n.text("MFAPI requires INR as the security currency."))
            }
            guard let code, code.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil
            else { throw ViewInputError(L10n.text("Enter the numeric MFAPI scheme code.")) }
            properties["SCHEMECODE"] = code
            row.feedProperties = properties
          }
        }
        if usesFeed("AMFIINDIA"),
          current?.feed != feed || latestQuote.feed != (current?.latestFeed ?? "")
            || currency != current?.currency || row.isin != current?.isin
        {
          guard currency == "INR" else {
            throw ViewInputError(L10n.text("AMFI India requires INR as the security currency."))
          }
          guard row.isin != nil else {
            throw ViewInputError(L10n.text("Enter the ISIN of the AMFI fund."))
          }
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
              throw ViewInputError(L10n.text("Select a valid Sifting asset class."))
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
              throw ViewInputError(L10n.text("Enter an HTTPS URL without credentials."))
            }
          }
          row.feedUrl = url
        }
        if usesFeed("GENERIC_HTML_TABLE") {
          var properties = row.feedProperties ?? [:]
          if dateColumn != displayedColumn(properties["DATE_COLUMN"]) {
            properties["DATE_COLUMN"] = try storedColumn(
              dateColumn, label: L10n.text("Date Column"))
          }
          if priceColumn != displayedColumn(properties["PRICE_COLUMN"]) {
            properties["PRICE_COLUMN"] = try storedColumn(
              priceColumn, label: L10n.text("Quote Column"))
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
          throw ViewInputError(L10n.text("The account currency is fixed once transactions exist."))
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
          throw ViewInputError(L10n.text("Transactions or investment plans use this security."))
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
          throw ViewInputError(
            L10n.text("Transactions, portfolios or investment plans use this account."))
        }
        if let group = document.portfolioGroups?.first(where: { $0.accountIds.contains(id) }) {
          throw ViewInputError(
            L10n.text("The account belongs to the “%@” account group.", group.name))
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
          throw ViewInputError(L10n.text("Transactions or investment plans use this portfolio."))
        }
        if let group = document.portfolioGroups?.first(where: { $0.portfolioIds.contains(id) }) {
          throw ViewInputError(
            L10n.text("The portfolio belongs to the “%@” account group.", group.name))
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

package func removeAssignments(_ id: String, in category: inout Classification) {
  category.assignments.removeAll { $0.vehicleId == id }
  for index in category.children.indices {
    removeAssignments(id, in: &category.children[index])
  }
}
