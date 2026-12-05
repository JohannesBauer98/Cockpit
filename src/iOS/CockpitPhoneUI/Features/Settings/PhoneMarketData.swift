import AppContracts
import AppPresentation
import MarketDataState
import PortfolioCore
import PortfolioMarketData
import SwiftUI

struct PhoneMarketData: View {
  @EnvironmentObject private var model: PhoneModel
  let push: (PhoneRoute) -> Void

  private var hasQuoteSources: Bool {
    model.document.securities.contains {
      $0.retired != true && (canUpdateHistoricalQuotes($0) || canUpdateLatestQuote($0))
    }
  }

  var body: some View {
    let freshness = model.marketDataFreshness
    let warnings = Array(Set(model.quoteWarnings)).sorted()
    let active = model.document.securities.filter { $0.retired != true }
    let quoteActivity = quoteRetrievalActivity(model.marketDataActivity.quotes, for: model.document.securities)
    let failed = quoteActivity.failed || model.marketDataActivity.exchangeRates.failed
    PhoneCard {
      if model.reporting && freshness == nil {
        ProgressView(L10n.text("Checking data")).padding(13)
      } else {
        let needsAttention = failed || !warnings.isEmpty || freshness?.isCurrent == false
        let title = needsAttention ? L10n.text("Data needs attention")
          : freshness == nil ? L10n.text("Data status unavailable")
          : freshness?.isRequired == true ? L10n.text("Data up to date") : L10n.text("No market data required")
        PhoneRow(title: title,
          detail: L10n.text("Valuation date: %@", WorkbenchFormat.dayLabel(model.options.date)),
          symbol: needsAttention ? "exclamationmark.triangle" : "clock")
      }
      Text(L10n.text("Current means available through the last completed trading day at the valuation date."))
        .font(.caption).foregroundStyle(.secondary).padding(13)
    }
    if let freshness {
      items(L10n.text("Security quotes"), values: freshness.quotes,
        activity: quoteActivity, quotes: true)
      items(L10n.text("Exchange rates"), values: freshness.exchangeRates,
        activity: model.marketDataActivity.exchangeRates, quotes: false)
    }
    if !warnings.isEmpty {
      FinancialContent(minHeight: 48) {
        PhoneMessages(title: L10n.text("Quote data needs attention"), messages: warnings,
          symbol: "exclamationmark.triangle")
      }
      PhoneAction(title: L10n.text("Review quote sources"), symbol: "arrow.right", prominent: false) {
        push(.section(.securities))
      }
    }
    if model.document.securities.contains(where: { canRepairYahooIndexCurrency($0, in: model.document) }) {
      PhoneAction(title: L10n.text("Correct index currency …"), symbol: "dollarsign.arrow.circlepath",
        prominent: false) { push(.indexCurrencyRepair(nil)) }
    }
    PhoneQuoteRefresh(securities: active)
    PhoneAction(title: L10n.text("Refresh market data"), symbol: "arrow.clockwise") {
      model.refreshMarketData()
    }.disabled(model.quoteUpdating || model.updating || (!hasQuoteSources && freshness?.exchangeRates.isEmpty != false))
    if model.updating { ProgressView(L10n.text("Loading ECB rates")) }
    Text(L10n.text("Transactions are imported manually. Completeness is not checked."))
      .font(.caption).foregroundStyle(.secondary)
  }

  private func items(_ title: String, values: [MarketDataFreshness.Item],
                     activity: MarketDataActivity.Retrieval, quotes: Bool) -> some View {
    let current = values.filter { $0.state == .current }.count
    return PhoneSection(title) {
      PhoneCard {
        PhoneRow(title: values.isEmpty ? L10n.text("Not required") : L10n.text("%@ / %@ current", String(current), String(values.count)),
          symbol: "clock", sensitive: false)
        if !values.isEmpty {
          DisclosureGroup(L10n.text("Data dates")) {
            ForEach(values) { item in
              if quotes {
                Button { push(.security(item.id)) } label: { itemRow(item, next: true) }
                  .buttonStyle(.plain).accessibilityIdentifier("phone.market-data.quote.\(item.id)")
              } else {
                itemRow(item, next: false)
              }
            }
          }.padding(13)
        }
        timestamp(L10n.text("Last checked"), activity.lastChecked)
        timestamp(L10n.text("Last successful retrieval"), activity.lastSucceeded)
        timestamp(L10n.text("Last downloaded change"), activity.lastUpdated)
        if activity.failed {
          PhoneRow(title: L10n.text("The last retrieval did not complete successfully."), symbol: "exclamationmark.triangle")
        }
      }
    }
  }

  private func itemRow(_ item: MarketDataFreshness.Item, next: Bool) -> some View {
    let detail: String? = switch item.state {
    case .current: L10n.text("Current")
    case .unknownCalendar: L10n.text("The trading calendar is not supported.")
    default: item.expectedDate.map { L10n.text("Expected through %@", WorkbenchFormat.dayLabel($0)) }
    }
    return PhoneRow(title: item.name, detail: detail,
      symbol: item.state == .current ? "checkmark.circle" : "exclamationmark.triangle",
      value: item.date.map(WorkbenchFormat.dayLabel) ?? L10n.text("Missing"), sensitive: false, next: next)
  }

  private func timestamp(_ title: String, _ date: Date?) -> some View {
    let format = Date.FormatStyle(date: .abbreviated, time: .shortened).locale(WorkbenchFormat.locale)
    return PhoneRow(title: title, value: date?.formatted(format) ?? L10n.text("Not recorded"), sensitive: false)
  }
}

struct PhoneIndexCurrencyRepair: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  let securityID: String?
  let close: () -> Void
  @State private var saving = false
  @State private var selected = ""
  @State private var treatment = IndexQuoteTreatment.reload
  @State private var preview: Preview?
  @State private var task: Task<Void, Never>?
  @State private var loading = false

  private struct Preview {
    let document: PortfolioDocument
    let stamp: DocumentStamp
  }

  var body: some View {
    let candidates = model.document.securities.filter { canRepairYahooIndexCurrency($0, in: model.document) }
    let security = candidates.first { $0.id == selected } ?? candidates.first { $0.id == securityID } ?? candidates.first
    Group {
      if let security {
        FinancialContent(minHeight: 80) {
          PhoneCard {
            Picker(L10n.text("Index"), selection: Binding(get: { security.id }, set: { selected = $0 })) {
              ForEach(candidates) { Text($0.name).tag($0.id) }
            }.phoneControlRow().disabled(loading)
            Text(L10n.text("Yahoo supplies these indices in USD. EUR reports use the exchange rate for each valuation date."))
              .font(.caption).padding(13)
            Picker(L10n.text("Existing quote values"), selection: $treatment) {
              Text(L10n.text("Reload original USD quotes")).tag(IndexQuoteTreatment.reload)
              Text(L10n.text("Values are already USD")).tag(IndexQuoteTreatment.alreadyUSD)
              Text(L10n.text("Convert from the configured currency")).tag(IndexQuoteTreatment.convert)
            }.phoneControlRow().disabled(loading).accessibilityIdentifier("phone.index.treatment")
            PhoneRow(title: L10n.text("Quote currency"), value: security.currency + " → USD")
            PhoneRow(title: L10n.text("Existing historical quotes"), value: String(security.prices.count))
          }
          if let preview, let corrected = preview.document.securities.first(where: { $0.id == security.id }) {
            PhoneSection(L10n.text("Correction preview")) {
              PhoneCard {
                PhoneRow(title: L10n.text("Historical quotes after correction"), value: String(corrected.prices.count))
                if let first = corrected.prices.first, let last = corrected.prices.last {
                  PhoneRow(title: L10n.text("History coverage"), value: first.date + " – " + last.date)
                }
                if let first = security.prices.first,
                   let revised = corrected.prices.first(where: { $0.date == first.date }) {
                  PhoneRow(title: WorkbenchFormat.dayLabel(first.date),
                    value: WorkbenchFormat.quote(first.value, security.currency) + " → " + WorkbenchFormat.quote(revised.value, "USD"))
                }
                if let latest = corrected.latest {
                  PhoneRow(title: L10n.text("Latest quote"), detail: WorkbenchFormat.dayLabel(latest.date),
                    value: WorkbenchFormat.quote(latest.value, "USD"))
                }
                Text(L10n.text("A database backup is saved next to the portfolio before applying. You can also undo the correction."))
                  .font(.caption).padding(13)
              }
            }
          }
          if loading || saving { ProgressView(L10n.text("Calculating…")) }
          PhoneAction(title: preview == nil ? L10n.text("Create preview") : L10n.text("Apply correction"),
            symbol: preview == nil ? "doc.text.magnifyingglass" : "checkmark") {
            guard !saving, !hidden else { return }
            if let preview {
              Task { await apply(preview) }
            } else { prepare(security) }
          }.disabled(loading).accessibilityIdentifier("phone.index.apply")
        }
      } else {
        PhoneEmpty(title: L10n.text("No securities found"), symbol: "magnifyingglass")
      }
    }.disabled(saving)
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      .disabled(saving)
      .interactiveDismissDisabled(saving)
      .onChange(of: selected) { preview = nil }
      .onChange(of: treatment) { preview = nil }
      .onDisappear { task?.cancel() }
  }

  private func apply(_ preview: Preview) async {
    guard !saving, !hidden else { return }
    saving = true
    defer { saving = false }
    do {
      if try await model.applyIndexCurrencyRepair(preview.document, expected: preview.stamp) { close() }
    } catch { model.error = error.localizedDescription }
  }

  private func prepare(_ security: Security) {
    let stamp = model.stamp
    let treatment = treatment
    loading = true
    task = Task {
      defer { loading = false }
      do {
        let document = try await model.previewIndexCurrencyRepair(security: security, treatment: treatment, expected: stamp)
        preview = Preview(document: document, stamp: stamp)
      } catch is CancellationError {
      } catch { model.error = error.localizedDescription }
    }
  }
}
