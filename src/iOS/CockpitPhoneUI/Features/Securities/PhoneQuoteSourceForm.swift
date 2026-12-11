import AppContracts
import MarketDataState
import PortfolioMarketData
import SwiftUI

struct PhoneQuoteSourceForm: View {
  @Environment(\.phonePreviewSheet) private var previewSheet
  @State private var expanded = false
  @Binding var source: SecurityQuoteDraft

  private var pauseTitle: String { L10n.text("Pause online quotes") }
  private var pauseExplanation: String {
    L10n.text("You can still enter quotes manually. Freshness warnings are paused.")
  }

  var body: some View {
    PhoneCard {
      DisclosureGroup(L10n.text("Quote Source"), isExpanded: $expanded) {
        VStack(alignment: .leading, spacing: 8) {
          Toggle(isOn: $source.skipsQuoteUpdates) {
            VStack(alignment: .leading, spacing: 4) {
              Text(pauseTitle).fontWeight(.medium)
              if source.skipsQuoteUpdates {
                Text(pauseExplanation)
                  .font(.footnote).foregroundStyle(.secondary)
              }
            }
            .fixedSize(horizontal: false, vertical: true)
          }
          .toggleStyle(.switch)
          .frame(minHeight: PhoneControlMetrics.touchSize)
          .accessibilityLabel(source.skipsQuoteUpdates ? pauseTitle + ". " + pauseExplanation : pauseTitle)
          .accessibilityIdentifier("phone.security.skip-quote-updates")
          Divider()
          historical
          Divider()
          latest
          Divider()
          Picker(L10n.text("Trading Calendar"), selection: $source.calendar) {
            if !marketCalendars.contains(where: { $0.0 == source.calendar }) {
              Text(L10n.text("Imported: %@", source.calendar)).tag(source.calendar)
            }
            ForEach(marketCalendars, id: \.0) { Text($0.1).tag($0.0) }
          }
        }.padding(.top, 6)
      }.padding(.horizontal, 13).padding(.vertical, 7)
    }.onAppear { if previewSheet == .quoteSources { expanded = true } }
  }

  private var historical: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(L10n.text("Historical Quotes")).font(.subheadline.weight(.semibold))
      Picker(L10n.text("Quote Provider"), selection: $source.feed) {
        if !quoteProviders.contains(where: { $0.0 == source.feed }) {
          Text(quoteProviderTitle(source.feed)).tag(source.feed)
        }
        ForEach(quoteProviders, id: \.0) { Text($0.1).tag($0.0) }
      }.pickerStyle(.menu).accessibilityIdentifier("phone.security.historical-provider")
      keyHint(for: source.feed)
      if quoteURLFeeds.contains(source.feed) {
        PhoneField(label: L10n.text("HTTPS URL"), value: $source.feedURL)
      }
      if source.usesFeed("COINGECKO") {
        PhoneField(label: L10n.text("CoinGecko Coin ID"), value: $source.coinID)
      }
      if source.usesFeed("MFAPI") {
        PhoneField(label: L10n.text("MFAPI Scheme Code"), value: $source.schemeCode)
      }
      if source.usesFeed("SIFTING") {
        Picker(L10n.text("Sifting Asset Class"), selection: $source.siftingAssetClass) {
          if !siftingAssetClasses.contains(where: { $0.0 == source.siftingAssetClass }) {
            Text(L10n.text("Imported: %@", source.siftingAssetClass)).tag(source.siftingAssetClass)
          }
          ForEach(siftingAssetClasses, id: \.0) { Text($0.1).tag($0.0) }
        }
      }
      if source.usesFeed(QuandlQuoteDraft.feed) {
        PhoneField(label: L10n.text("Dataset Code"), value: $source.quandl.code)
        PhoneField(label: L10n.text("Optional Closing Price Column"), value: $source.quandl.close)
      }
      if source.usesFeed("GENERIC_HTML_TABLE") {
        DisclosureGroup(L10n.text("Optional Table Settings")) {
          PhoneField(label: L10n.text("Date Column (Starting at 1)"), value: $source.dateColumn)
          PhoneField(label: L10n.text("Price Column (Starting at 1)"), value: $source.priceColumn)
          PhoneField(label: L10n.text("Date Format"), value: $source.dateFormat)
        }
      }
      if source.feed == "GENERIC-JSON" {
        historicalJSON("DATE", "JSON Path to Date")
        historicalJSON("CLOSE", "JSON Path to Closing Price")
        DisclosureGroup(L10n.text("Optional JSON Settings")) {
          historicalJSON("DATE-FORMAT", "Date Format")
          historicalJSON("DATE-TIMEZONE", "Time Zone")
          historicalJSON("DATE-LOCALE", "Locale")
          historicalJSON("FACTOR", "Price Factor")
        }
      }
    }
  }

  private var latest: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(L10n.text("Latest Quote")).font(.subheadline.weight(.semibold))
      Picker(L10n.text("Quote Source"), selection: $source.latestQuote.feed) {
        Text(L10n.text("Same as Historical Quotes")).tag("")
        if !source.latestQuote.feed.isEmpty,
          !latestQuoteProviders.contains(where: { $0.0 == source.latestQuote.feed }) {
          Text(quoteProviderTitle(source.latestQuote.feed)).tag(source.latestQuote.feed)
        }
        ForEach(latestQuoteProviders, id: \.0) { Text($0.1).tag($0.0) }
      }.pickerStyle(.menu).accessibilityIdentifier("phone.security.latest-provider")
      if source.latestEffectiveFeed != "MANUAL" {
        PhoneField(label: L10n.text(quotePairExamples[source.latestEffectiveFeed] == nil
          ? "Alternate Ticker Symbol" : "Alternate Trading Pair"), value: $source.latestQuote.ticker)
        keyHint(for: source.latestEffectiveFeed)
      }
      if quoteURLFeeds.contains(source.latestQuote.feed) {
        PhoneField(label: L10n.text("HTTPS URL for Latest Quote"), value: $source.latestQuote.url)
      }
      if source.latestQuote.feed == "GENERIC-JSON" {
        latestJSON("DATE", L10n.text("Path to Date"))
        latestJSON("CLOSE", L10n.text("Path to Closing Price"))
        DisclosureGroup(L10n.text("Optional JSON Fields")) {
          ForEach(latestJSONLabels, id: \.0) { field, title in
            latestJSON(field, title)
          }
        }
      }
    }
  }

  @ViewBuilder private func keyHint(for feed: String) -> some View {
    if requiredQuoteKeys.contains(feed), let provider = QuoteAPIProvider(rawValue: feed),
      !QuoteAPIKeyStore.contains(provider) {
      Text(L10n.text("Add an API key for this source in Settings."))
        .font(.footnote).foregroundStyle(.secondary)
    }
  }

  private func historicalJSON(_ field: String, _ title: String) -> some View {
    let key = "GENERIC-JSON-" + field
    return PhoneField(label: L10n.text(title), value: Binding(
      get: { source.jsonSettings[key, default: ""] }, set: { source.jsonSettings[key] = $0 }))
  }

  private func latestJSON(_ field: String, _ title: String) -> some View {
    PhoneField(label: title, value: Binding(
      get: { source.latestQuote.json[field, default: ""] }, set: { source.latestQuote.json[field] = $0 }))
  }
}
