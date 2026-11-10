import AppContracts
import AppInterface
import Foundation
import MarketDataState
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
  @State private var quoteSource = SecurityQuoteDraft()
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
      _quoteSource = State(initialValue: SecurityQuoteDraft(row))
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

  private var latestEffectiveFeed: String { quoteSource.latestEffectiveFeed }
  private func usesFeed(_ id: String) -> Bool { quoteSource.usesFeed(id) }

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
        if quoteSource.feed == "ECBSDW" {
          Picker(L10n.text("ECB Data Series"), selection: $ticker) {
            Text(L10n.text("Please select")).tag("")
            if !ticker.isEmpty && !ecbQuoteSeries.contains(where: { $0.id == ticker }) {
              Text(ticker).tag(ticker)
            }
            ForEach(ecbQuoteSeries) { series in Text(series.title).tag(series.id) }
          }
          TextField(L10n.text("Data Series ID"), text: $ticker)
        } else if let pair = quotePairExamples[quoteSource.feed] {
          TextField(L10n.text("Trading Pair"), text: $ticker, prompt: Text(pair))
        } else if quoteSource.feed == "TWELVEDATA" {
          TextField("Ticker", text: $ticker, prompt: Text("AAPL.XNAS"))
        } else if quoteSource.feed == "LEEWAY" {
          TextField("Ticker", text: $ticker, prompt: Text("SYMBOL.EXCHANGE"))
        } else if quoteSource.feed == "EUROSTATHICP" {
          TextField(
            L10n.text("Region Code"), text: $ticker, prompt: Text(L10n.text("DE, EA or AT")))
        } else {
          TextField("Ticker", text: $ticker)
        }
        Picker(L10n.text("Quote Provider"), selection: $quoteSource.feed) {
          if !quoteProviders.contains(where: { $0.0 == quoteSource.feed }) {
            Text(quoteProviderTitle(quoteSource.feed)).tag(quoteSource.feed)
          }
          ForEach(quoteProviders, id: \.0) { Text($0.1).tag($0.0) }
        }
        if requiredQuoteKeys.contains(quoteSource.feed),
          !model.configuredQuoteProviders.contains(quoteSource.feed)
        {
          Text(L10n.text("Add the API key for quote updates in Settings."))
            .font(.caption).foregroundStyle(.secondary)
        }
        if usesFeed("COINGECKO") { TextField(L10n.text("CoinGecko Coin ID"), text: $quoteSource.coinID) }
        if usesFeed("MFAPI") {
          TextField(L10n.text("MFAPI Scheme Code"), text: $quoteSource.schemeCode)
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
          Picker(L10n.text("Sifting Asset Class"), selection: $quoteSource.siftingAssetClass) {
            if !siftingAssetClasses.contains(where: { $0.0 == quoteSource.siftingAssetClass }) {
              Text(L10n.text("Imported: %@", quoteSource.siftingAssetClass)).tag(quoteSource.siftingAssetClass)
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
          TextField(L10n.text("Dataset Code"), text: $quoteSource.quandl.code, prompt: Text("DATABASE/DATASET"))
          TextField(
            L10n.text("Optional Closing Price Column"), text: $quoteSource.quandl.close, prompt: Text("Close"))
          Text(
            L10n.text(
              "The dataset code and column name apply to both historical quotes and the latest quote from Nasdaq Data Link."
            )
          )
          .font(.caption).foregroundStyle(.secondary)
        }
        if quoteURLFeeds.contains(quoteSource.feed) {
          TextField(L10n.text("HTTPS URL"), text: $quoteSource.feedURL)
        }
        if usesFeed("GENERIC_HTML_TABLE") {
          Section(L10n.text("Optional Table Settings")) {
            TextField(L10n.text("Date Column (Starting at 1)"), text: $quoteSource.dateColumn)
            TextField(L10n.text("Price Column (Starting at 1)"), text: $quoteSource.priceColumn)
            TextField(L10n.text("Date Format"), text: $quoteSource.dateFormat, prompt: Text("dd.MM.yyyy"))
          }
        }
        if quoteSource.feed == "GENERIC-JSON" {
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
        Picker(L10n.text("Trading Calendar"), selection: $quoteSource.calendar) {
          if !marketCalendars.contains(where: { $0.0 == quoteSource.calendar }) {
            Text(L10n.text("Imported: %@", quoteSource.calendar)).tag(quoteSource.calendar)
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
    Binding(get: { quoteSource.jsonSettings[key] ?? "" }, set: { quoteSource.jsonSettings[key] = $0 })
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
      Picker(L10n.text("Quote Source"), selection: $quoteSource.latestQuote.feed) {
        Text(L10n.text("Same as Historical Quotes")).tag("")
        if !quoteSource.latestQuote.feed.isEmpty
          && !latestQuoteProviders.contains(where: { $0.0 == quoteSource.latestQuote.feed })
        {
          Text(quoteProviderTitle(quoteSource.latestQuote.feed)).tag(quoteSource.latestQuote.feed)
        }
        ForEach(latestQuoteProviders, id: \.0) { Text($0.1).tag($0.0) }
      }
      if latestEffectiveFeed != "MANUAL" {
        if let pair = quotePairExamples[latestEffectiveFeed] {
          TextField(
            L10n.text("Alternate Trading Pair"), text: $quoteSource.latestQuote.ticker, prompt: Text(pair))
        } else {
          TextField(L10n.text("Alternate Ticker Symbol"), text: $quoteSource.latestQuote.ticker)
        }
        if requiredQuoteKeys.contains(latestEffectiveFeed),
          !model.configuredQuoteProviders.contains(latestEffectiveFeed)
        {
          Text(L10n.text("Add an API key for this source in Settings."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      if quoteURLFeeds.contains(quoteSource.latestQuote.feed) {
        TextField(L10n.text("HTTPS URL for Latest Quote"), text: $quoteSource.latestQuote.url)
      }
      if quoteSource.latestQuote.feed == "GENERIC-JSON" { latestJSONFields }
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
        get: { quoteSource.latestQuote.json[field, default: ""] },
        set: { quoteSource.latestQuote.json[field] = $0 }))
  }

  private func save() {
    let success = updateDocument("\(entity.0) gespeichert") { document in
      let name = try WorkbenchFormat.validatedName(name)
      switch editor {
      case .security(let original, let suggested):
        let currency = try WorkbenchFormat.validatedCurrency(currency)
        let isin = try validatedSecurityISIN(isin, previous: (original ?? suggested)?.isin)
        let current = original.flatMap { old in document.securities.first { $0.id == old.id } }
        if original != nil && current == nil {
          throw ViewInputError(L10n.text("This security has been removed."))
        }
        var row =
          current ?? suggested ?? Security(id: UUID().uuidString, name: name, currency: currency)
        try validateSecurityQuoteCurrency(currency, previous: row, current: current,
          ticker: ticker, feed: quoteSource.feed, document: document)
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
        try quoteSource.apply(to: &row, original: current)
        try securityAttributes.apply(to: &row, definitions: &document.securityAttributeDefinitions)
        upsert(row, in: &document.securities)
      case .account(let current):
        try saveLedgerAccount(id: current?.id, name: name, currency: currency, note: optional(note),
          retired: retired, in: &document)
      case .portfolio(let current):
        try saveLedgerPortfolio(id: current?.id, name: name, reference: optional(account),
          note: optional(note), retired: retired, in: &document)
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
        try removeLedgerOwner(.account(id), from: &document)
      case .portfolio:
        try removeLedgerOwner(.portfolio(id), from: &document)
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
