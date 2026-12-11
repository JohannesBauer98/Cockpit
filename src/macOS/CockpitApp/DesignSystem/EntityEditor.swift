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
  @State private var saving = false
  @State private var correctingCurrency = false
  @State private var attributeForm = SecurityAttributeEditor.FormState()
  @State private var showsDetails = false
  @State private var showsTableSettings = false
  @State private var showsHistoricalJSON = false
  @State private var showsLatestJSON = false
  @State private var reveal: SecurityEditorReveal?
  @State private var showsLatestTickerOverride = false

  package init(editor: NativeEditor, session: EditorSession, model: FeatureModel) {
    self.editor = editor
    self.session = session
    self.model = model
    switch editor {
    case .security(let existing, let suggested):
      let row = existing ?? suggested
      let sources = SecurityQuoteDraft(row)
      _name = State(initialValue: row?.name ?? "")
      _currency = State(initialValue: row?.currency ?? model.document.baseCurrency)
      _note = State(initialValue: row?.note ?? "")
      _isin = State(initialValue: row?.isin ?? "")
      _wkn = State(initialValue: row?.wkn ?? "")
      _ticker = State(initialValue: row?.ticker ?? "")
      _quoteSource = State(initialValue: sources)
      _showsLatestTickerOverride = State(initialValue: !sources.latestQuote.ticker.isEmpty)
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
          isEditing: entity.1 != nil, currencies: currencyChoices,
          currencyLocked: ledgerAccountCurrencyIsLocked(entity.1, in: model.document), error: error,
          cancel: { dismiss() }, submit: save, delete: { deleting = true })
      } else if case .security(let existing, let suggested) = editor {
        securityEditor(existing: existing, suggested: suggested)
      } else {
        portfolioEditor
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

  private var portfolioEditor: some View {
    let entityTitle = L10n.legacyText(entity.0)
    return SheetLayout(
      title: L10n.legacyText(entity.1 == nil ? "%@ hinzufügen" : "%@ bearbeiten", entityTitle),
      subtitle: nil,
      error: error, actionTitle: L10n.text("Save"), cancel: { dismiss() }, submit: save
    ) {
      TextField("Name", text: $name)
      Picker(L10n.text("Reference Account"), selection: $account) {
        Text(L10n.text("No Account")).tag("")
        ForEach(model.document.accounts) { row in
          Text("\(row.name) · \(row.currency)").tag(row.id)
        }
      }
      TextField(L10n.text("Note"), text: $note, axis: .vertical).lineLimit(2...4)
      Toggle(L10n.text("Inactive"), isOn: $retired)
      if entity.1 != nil {
        Button(L10n.text("Delete %@ …", entityTitle), role: .destructive) { deleting = true }
      }
    }
  }

  private func securityEditor(existing: Security?, suggested: Security?) -> some View {
    let subtitle = existing.map { security in
      [security.name, security.ticker].compactMap { $0 }.filter { !$0.isEmpty }
        .joined(separator: " · ")
    }
    return SecurityEditorLayout(
      title: existing == nil ? L10n.text("Add Security") : L10n.text("Edit security"),
      subtitle: subtitle, error: error, reveal: reveal, cancel: { dismiss() }, submit: save
    ) {
      VStack(alignment: .leading, spacing: 10) {
        securitySectionTitle(L10n.text("Security Details"))
          .id(SecurityEditorSection.identity)
        HStack(alignment: .top, spacing: 12) {
          securityField(L10n.text("Name"), $name)
          securityCurrencyField(offerBaseCurrency: existing == nil && suggested?.currency == "")
            .frame(width: 138)
        }
        HStack(alignment: .top, spacing: 12) {
          securityField("ISIN", $isin).frame(width: 224)
          securityField("WKN", $wkn)
          VStack(alignment: .leading, spacing: 8) { tickerFields }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        currencyContext(existing: existing, suggested: suggested)
        Divider()
        securitySectionTitle(L10n.text("Quote sources"))
          .id(SecurityEditorSection.sources)
        pauseOnlineQuotes
        HStack(alignment: .top, spacing: 12) {
          historicalFeedPicker.frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
          VStack(alignment: .leading, spacing: 6) {
            latestFeedPicker
            if quoteSource.latestQuote.feed.isEmpty {
              Text(L10n.text("Uses the same source as the price history."))
                .font(.caption).foregroundStyle(.secondary)
            }
          }
          .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
        }
        historicalFeedSettings
        VStack(alignment: .leading, spacing: 10) {
          latestFeedSettings
        }
        .id(SecurityEditorSection.latest)
        Divider()
        securityAdditionalDetails
      }
    }
  }

  private var pauseOnlineQuotes: some View {
    let title = L10n.text("Pause online quotes")
    let explanation = L10n.text("You can still enter quotes manually. Freshness warnings are paused.")
    return Toggle(isOn: $quoteSource.skipsQuoteUpdates) {
      HStack(spacing: 10) {
        if quoteSource.skipsQuoteUpdates {
          Image(systemName: "pause.fill")
            .foregroundStyle(WorkbenchStyle.teal)
            .frame(width: 26, height: 26)
            .background(WorkbenchStyle.teal.opacity(0.12), in: Circle())
            .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: 3) {
          Text(title).fontWeight(.medium)
          if quoteSource.skipsQuoteUpdates {
            Text(explanation)
              .font(.subheadline).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .toggleStyle(.switch)
    .accessibilityLabel(quoteSource.skipsQuoteUpdates ? title + ". " + explanation : title)
    .accessibilityIdentifier("security.skip-quote-updates")
    .padding(.horizontal, 12).padding(.vertical, 9)
    .background(WorkbenchStyle.teal.opacity(quoteSource.skipsQuoteUpdates ? 0.09 : 0.04),
      in: RoundedRectangle(cornerRadius: 9))
  }

  private func securitySectionTitle(_ title: String) -> some View {
    Text(title).font(.headline).accessibilityAddTraits(.isHeader)
  }

  private func securityField(_ title: String, _ value: Binding<String>, prompt: Text? = nil) -> some View {
    BookingField(title) {
      TextField("", text: value, prompt: prompt).accessibilityLabel(title)
    }
  }

  private func securityCurrencyField(offerBaseCurrency: Bool) -> some View {
    BookingField(L10n.text("Currency")) {
      HStack(spacing: 0) {
        TextField("", text: $currency, prompt: Text("EUR"))
          .textFieldStyle(.plain)
          .accessibilityLabel(L10n.text("Currency"))
        Menu {
          if offerBaseCurrency, let base = discoveryCurrency(model.document.baseCurrency) {
            Button(L10n.text("Use Base Currency %@", base)) { currency = base }
            Divider()
          }
          ForEach(currencyChoices, id: \.self) { code in
            Button(code) { currency = code }
          }
        } label: {
          Label(L10n.text("Choose Currency"), systemImage: "chevron.down")
            .labelStyle(.iconOnly)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(L10n.text("Choose Currency"))
      }
      .padding(.horizontal, 6)
      .frame(minHeight: 22)
      .background(.background, in: RoundedRectangle(cornerRadius: 5))
      .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(nsColor: .separatorColor)))
    }
  }

  @ViewBuilder private func currencyContext(existing: Security?, suggested: Security?) -> some View {
    if let existing,
      canRepairYahooIndexCurrency(existing, in: model.document) {
      Button(L10n.text("Correct index currency …")) { correctingCurrency = true }
      Text(L10n.text("Review existing values before changing the index quote currency."))
        .font(.caption).foregroundStyle(.secondary)
    }
    if existing == nil, suggested?.currency == "" {
      Text(L10n.text("Choose the quote currency for this listing or enter a currency code."))
        .font(.caption).foregroundStyle(.secondary)
    }
    if existing == nil, let suggested, let price = suggested.latest {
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

  private func tradingPairExample(_ feed: String) -> String? {
    feed == "KRAKEN" ? "XBTEUR" : quotePairExamples[feed]
  }

  @ViewBuilder private var tickerFields: some View {
    if quoteSource.feed == "ECBSDW" {
      BookingField(L10n.text("ECB Data Series")) {
        Picker(L10n.text("ECB Data Series"), selection: $ticker) {
          Text(L10n.text("Please select")).tag("")
          if !ticker.isEmpty && !ecbQuoteSeries.contains(where: { $0.id == ticker }) {
            Text(ticker).tag(ticker)
          }
          ForEach(ecbQuoteSeries) { series in Text(series.title).tag(series.id) }
        }
      }
      securityField(L10n.text("Data Series ID"), $ticker)
    } else if let pair = tradingPairExample(quoteSource.feed) {
      securityField(L10n.text("Trading Pair"), $ticker, prompt: Text(pair))
    } else if quoteSource.feed == "TWELVEDATA" {
      securityField("Ticker", $ticker, prompt: Text("AAPL.XNAS"))
    } else if quoteSource.feed == "LEEWAY" {
      securityField("Ticker", $ticker, prompt: Text("SYMBOL.EXCHANGE"))
    } else if quoteSource.feed == "EUROSTATHICP" {
      securityField(
        L10n.text("Region Code"), $ticker, prompt: Text(L10n.text("DE, EA or AT")))
    } else {
      securityField("Ticker", $ticker)
    }
  }

  private var historicalFeedPicker: some View {
    BookingField(L10n.text("Historical Quotes")) {
      Picker(L10n.text("Historical Quotes"), selection: $quoteSource.feed) {
        if !quoteProviders.contains(where: { $0.0 == quoteSource.feed }) {
          Text(quoteProviderTitle(quoteSource.feed)).tag(quoteSource.feed)
        }
        ForEach(quoteProviders, id: \.0) { Text($0.1).tag($0.0) }
      }
      .pickerStyle(.menu).labelsHidden()
      .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }
  }

  @ViewBuilder private var historicalFeedSettings: some View {
    if requiredQuoteKeys.contains(quoteSource.feed),
      !model.configuredQuoteProviders.contains(quoteSource.feed)
    {
      Text(L10n.text("Add the API key for quote updates in Settings."))
        .font(.caption).foregroundStyle(.secondary)
    }
    if usesFeed("COINGECKO") { securityField(L10n.text("CoinGecko Coin ID"), $quoteSource.coinID) }
    if usesFeed("MFAPI") {
      securityField(L10n.text("MFAPI Scheme Code"), $quoteSource.schemeCode)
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
      BookingField(L10n.text("Sifting Asset Class")) {
        Picker(L10n.text("Sifting Asset Class"), selection: $quoteSource.siftingAssetClass) {
          if !siftingAssetClasses.contains(where: { $0.0 == quoteSource.siftingAssetClass }) {
            Text(L10n.text("Imported: %@", quoteSource.siftingAssetClass)).tag(quoteSource.siftingAssetClass)
          }
          ForEach(siftingAssetClasses, id: \.0) { Text($0.1).tag($0.0) }
        }
      }
      Text(
        L10n.text(
          "The asset class applies to both historical quotes and the latest quote from Sifting."
        )
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    if usesFeed(QuandlQuoteDraft.feed) {
      securityField(L10n.text("Dataset Code"), $quoteSource.quandl.code, prompt: Text("DATABASE/DATASET"))
      securityField(
        L10n.text("Optional Closing Price Column"), $quoteSource.quandl.close, prompt: Text("Close"))
      Text(
        L10n.text(
          "The dataset code and column name apply to both historical quotes and the latest quote from Nasdaq Data Link."
        )
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    if quoteURLFeeds.contains(quoteSource.feed) {
      securityField(L10n.text("HTTPS URL"), $quoteSource.feedURL)
    }
    if usesFeed("GENERIC_HTML_TABLE") {
      DisclosureGroup(L10n.text("Optional Table Settings"), isExpanded: $showsTableSettings) {
        securityField(L10n.text("Date Column (Starting at 1)"), $quoteSource.dateColumn)
        securityField(L10n.text("Price Column (Starting at 1)"), $quoteSource.priceColumn)
        securityField(L10n.text("Date Format"), $quoteSource.dateFormat, prompt: Text("dd.MM.yyyy"))
      }
      .id(SecurityEditorSection.table)
    }
    if quoteSource.feed == "GENERIC-JSON" {
      securityField(
        L10n.text("JSON Path to Date"), jsonSetting("GENERIC-JSON-DATE"),
        prompt: Text("$.data[*].date"))
      securityField(
        L10n.text("JSON Path to Closing Price"), jsonSetting("GENERIC-JSON-CLOSE"),
        prompt: Text("$.data[*].close"))
      Text(
        L10n.text(
          "JSON paths support fields, array indices, wildcards and basic filters. Quote updates report unsupported expressions."
        )
      )
      .font(.caption).foregroundStyle(.secondary)
      DisclosureGroup(L10n.text("Optional JSON Settings"), isExpanded: $showsHistoricalJSON) {
        securityField(
          L10n.text("Date Format"), jsonSetting("GENERIC-JSON-DATE-FORMAT"),
          prompt: Text("yyyy-MM-dd"))
        securityField(
          L10n.text("Time Zone"), jsonSetting("GENERIC-JSON-DATE-TIMEZONE"),
          prompt: Text("Europe/Berlin"))
        securityField(
          L10n.text("Locale"), jsonSetting("GENERIC-JSON-DATE-LOCALE"),
          prompt: Text("de_DE"))
        securityField(
          L10n.text("Price Factor"), jsonSetting("GENERIC-JSON-FACTOR"), prompt: Text("1")
        )
        jsonFactorHint
      }
      .id(SecurityEditorSection.historicalJSON)
    }
  }

  private var securityAdditionalDetails: some View {
    DisclosureGroup(isExpanded: $showsDetails) {
      VStack(alignment: .leading, spacing: 12) {
        Picker(L10n.text("Trading Calendar"), selection: $quoteSource.calendar) {
          if !marketCalendars.contains(where: { $0.0 == quoteSource.calendar }) {
            Text(L10n.text("Imported: %@", quoteSource.calendar)).tag(quoteSource.calendar)
          }
          ForEach(marketCalendars, id: \.0) { Text($0.1).tag($0.0) }
        }
        SecurityAttributeEditor(draft: $securityAttributes, currency: currency, form: $attributeForm)
          .id(SecurityEditorSection.attributes)
        BookingField(L10n.text("Note")) {
          TextField("", text: $note, axis: .vertical).lineLimit(2...4)
            .accessibilityLabel(L10n.text("Note"))
        }
        Toggle(L10n.text("Inactive"), isOn: $retired)
        if entity.1 != nil {
          Button(L10n.text("Delete %@ …", L10n.text("Security")), role: .destructive) {
            deleting = true
          }
        }
      }
      .padding(.top, 10)
    } label: {
      HStack {
        Text(L10n.text("Additional details")).fontWeight(.medium)
        Spacer()
        if !showsDetails {
          Text(L10n.text("Trading calendar, limits, reminders, note …"))
            .font(.subheadline).foregroundStyle(.secondary)
        }
      }
    }
    .id(SecurityEditorSection.details)
    .onChange(of: showsDetails) { _, expanded in
      if expanded && reveal?.section != .attributes {
        reveal = SecurityEditorReveal(section: .details)
      } else if !expanded {
        reveal = nil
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

  private var latestFeedPicker: some View {
    BookingField(L10n.text("Latest Quote")) {
      Picker(L10n.text("Latest Quote"), selection: $quoteSource.latestQuote.feed) {
        Text(L10n.text("Same as Historical Quotes")).tag("")
        if !quoteSource.latestQuote.feed.isEmpty
          && !latestQuoteProviders.contains(where: { $0.0 == quoteSource.latestQuote.feed })
        {
          Text(quoteProviderTitle(quoteSource.latestQuote.feed)).tag(quoteSource.latestQuote.feed)
        }
        ForEach(latestQuoteProviders, id: \.0) { Text($0.1).tag($0.0) }
      }
      .pickerStyle(.menu).labelsHidden()
      .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }
  }

  @ViewBuilder private var latestFeedSettings: some View {
    if latestEffectiveFeed != "MANUAL" {
      if requiredQuoteKeys.contains(latestEffectiveFeed),
        !model.configuredQuoteProviders.contains(latestEffectiveFeed)
      {
        Text(L10n.text("Add an API key for this source in Settings."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    if quoteURLFeeds.contains(quoteSource.latestQuote.feed) {
      securityField(L10n.text("HTTPS URL for Latest Quote"), $quoteSource.latestQuote.url)
    }
    if quoteSource.latestQuote.feed == "GENERIC-JSON" { latestJSONFields }
    if latestEffectiveFeed != "MANUAL" {
      if !quoteSource.latestQuote.feed.isEmpty {
        latestTickerField
      } else {
        DisclosureGroup(
          L10n.text("Optional ticker override"), isExpanded: $showsLatestTickerOverride
        ) {
          latestTickerField.padding(.top, 8)
        }
      }
    }
  }

  private var latestTickerField: some View {
    if let pair = tradingPairExample(latestEffectiveFeed) {
      return securityField(
        L10n.text("Alternate Trading Pair"), $quoteSource.latestQuote.ticker, prompt: Text(pair))
    }
    return securityField(L10n.text("Alternate Ticker Symbol"), $quoteSource.latestQuote.ticker)
  }

  @ViewBuilder private var latestJSONFields: some View {
    latestJSONField("DATE", label: L10n.text("Path to Date"))
    latestJSONField("CLOSE", label: L10n.text("Path to Closing Price"))
    DisclosureGroup(L10n.text("Optional JSON Fields"), isExpanded: $showsLatestJSON) {
      ForEach(latestJSONLabels, id: \.0) { field, label in
        latestJSONField(field, label: label)
      }
      jsonFactorHint
    }
    .id(SecurityEditorSection.latestJSON)
  }

  private var jsonFactorHint: some View {
    Text(L10n.text("Enter a positive price factor with up to eight decimal places."))
      .font(.caption).foregroundStyle(.secondary)
  }

  private func latestJSONField(_ field: String, label: String) -> some View {
    securityField(
      label,
      Binding(
        get: { quoteSource.latestQuote.json[field, default: ""] },
        set: { quoteSource.latestQuote.json[field] = $0 }))
  }

  // The shared drafts still decide whether Save succeeds. Only locate controls after a failure.
  private func revealAttributeError() {
    showsDetails = true
    if let invalid = securityAttributes.definitions.first(where: { definition in
      let entry = securityAttributes.entry(definition.id)
      guard definition.kind == "limit", entry.changed, entry.enabled else { return false }
      guard let limit = try? WorkbenchFormat.localizedDecimal(entry.limit, label: definition.name)
      else { return true }
      return (WorkbenchFormat.decimal(limit) ?? 0) <= 0
    }) {
      attributeForm.selected = invalid.id
    }
    reveal = SecurityEditorReveal(section: .attributes)
  }

  private func revealQuoteError(in row: Security, original: Security?) {
    var section: SecurityEditorSection = .sources
    var copy = row
    func invalidColumn(_ column: String) -> Bool {
      do {
        _ = try storedColumn(column, label: "")
        return false
      } catch { return true }
    }
    if usesFeed("GENERIC_HTML_TABLE"),
      invalidColumn(quoteSource.dateColumn) || invalidColumn(quoteSource.priceColumn) {
      showsTableSettings = true
      section = .table
    } else if quoteSource.feed == "GENERIC-JSON",
      (try? HistoricalJSONQuoteDraft.apply(quoteSource.jsonSettings, to: &copy, original: original)) == nil
    {
      if nonemptyJSONSetting(quoteSource.jsonSettings["GENERIC-JSON-DATE"]) != nil,
        nonemptyJSONSetting(quoteSource.jsonSettings["GENERIC-JSON-CLOSE"]) != nil {
        showsHistoricalJSON = true
        section = .historicalJSON
      }
    } else if (try? quoteSource.latestQuote.apply(to: &copy, original: original)) == nil {
      section = .latest
      var latest = quoteSource.latestQuote
      // Reveal optional fields only if the required URL and paths are valid.
      latest.json = latest.json.filter { $0.key == "DATE" || $0.key == "CLOSE" }
      if latest.feed == "GENERIC-JSON", (try? latest.apply(to: &copy, original: original)) != nil {
        showsLatestJSON = true
        section = .latestJSON
      }
    } else if quotePairExamples[quoteSource.feed] != nil
      || ["ECBSDW", "EUROSTATHICP", "AMFIINDIA"].contains(quoteSource.feed) {
      section = .identity
    }
    reveal = SecurityEditorReveal(section: section)
  }

  private func save() {
    Task { await saveChanges() }
  }

  private func saveChanges() async {
    await updateDocument("\(entity.0) gespeichert") { document in
      var validatingIdentity = false
      if case .security = editor { validatingIdentity = true }
      defer {
        if validatingIdentity { reveal = SecurityEditorReveal(section: .identity) }
      }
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
        validatingIdentity = false
        do {
          try quoteSource.apply(to: &row, original: current)
        } catch {
          revealQuoteError(in: row, original: current)
          throw error
        }
        do {
          try securityAttributes.apply(to: &row, definitions: &document.securityAttributeDefinitions)
        } catch {
          revealAttributeError()
          throw error
        }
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
  }

  private func remove() {
    guard let id = entity.1 else { return }
    Task {
      await updateDocument("\(entity.0) gelöscht") { document in
        switch editor {
        case .security: try removeSecurity(id, from: &document)
        case .account:
          try removeLedgerOwner(.account(id), from: &document)
        case .portfolio:
          try removeLedgerOwner(.portfolio(id), from: &document)
        default: break
        }
      }
    }
  }

  private func updateDocument(
    _ description: String, _ edit: (inout PortfolioDocument) throws -> Void
  ) async {
    guard !saving else { return }
    saving = true
    defer { saving = false }
    guard session.isCurrent(in: model) else { complete(false); return }
    complete(await model.saveEditorChangesInBackground(description, edit))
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
