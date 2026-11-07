import AppContracts
import AppInterface
import DesignSystem
import FeatureAccounts
import FeatureAllocation
import FeatureAnalysis
import FeatureBookings
import FeatureCurrencies
import FeatureDashboards
import FeatureImports
import FeaturePayments
import FeaturePlanning
import FeatureSecurities
import FeatureSettings
import PortfolioCore
import SwiftUI

enum DataFreshnessStatus: Equatable {
  case checking, updating, current, attention, notRequired, unavailable

  init(snapshot: MarketDataFreshness?, busy: Bool, updating: Bool, failed: Bool) {
    if updating {
      self = .updating
    } else if busy {
      self = .checking
    } else if let snapshot {
      if failed {
        self = .attention
      } else if !snapshot.isRequired {
        self = .notRequired
      } else {
        self = snapshot.isCurrent ? .current : .attention
      }
    } else {
      self = .unavailable
    }
  }

  var title: String {
    switch self {
    case .checking: L10n.text("Checking data")
    case .updating: L10n.text("Updating data")
    case .current: L10n.text("Data up to date")
    case .attention: L10n.text("Data needs attention")
    case .notRequired: L10n.text("No market data required")
    case .unavailable: L10n.text("Data status unavailable")
    }
  }

  var symbol: String {
    switch self {
    case .current: "checkmark.circle.fill"
    case .attention: "exclamationmark.triangle"
    case .checking, .updating: "arrow.triangle.2.circlepath"
    case .notRequired, .unavailable: "info.circle"
    }
  }

  var color: Color {
    switch self {
    case .current: .green
    case .attention: .orange
    default: .secondary
    }
  }
}

struct DataFreshnessControl: View {
  @ObservedObject var model: FeatureModel
  @State private var showingDetails = false

  private var status: DataFreshnessStatus {
    DataFreshnessStatus(
      snapshot: model.marketDataFreshness, busy: model.busy,
      updating: model.quoteUpdating || model.exchangeRatesUpdating,
      failed: model.marketDataActivity.quotes.failed
        || model.marketDataActivity.exchangeRates.failed)
  }

  var body: some View {
    TimelineView(.periodic(from: .now, by: 60)) { context in
      Button {
        showingDetails.toggle()
      } label: {
        Label(status.title, systemImage: status.symbol)
          .labelStyle(.titleAndIcon)
          .font(.system(size: 11, weight: .medium))
          .foregroundStyle(status.color)
          .padding(.horizontal, 8).padding(.vertical, 4)
          .background(status.color.opacity(0.07), in: Capsule())
          .overlay(Capsule().strokeBorder(status.color.opacity(0.28), lineWidth: 0.5))
      }
      .buttonStyle(.plain)
      .fixedSize()
      .help(L10n.text("Show data freshness and update times"))
      .accessibilityIdentifier("data-freshness-status")
      .popover(isPresented: $showingDetails, arrowEdge: .bottom) { details }
      .onChange(of: FeatureModel.day(context.date)) { _, _ in model.refresh() }
    }
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(L10n.text("Data freshness")).font(.headline)
      Text(
        L10n.text(
          "Valuation date: %@", WorkbenchFormat.dayLabel(FeatureModel.day(model.valuationDate)))
      )
      .font(.subheadline).foregroundStyle(.secondary)
      Text(
        L10n.text(
          "Current means available through the last completed trading day at the valuation date.")
      )
      .font(.caption).foregroundStyle(.secondary)
      Text(L10n.text("Retrieval times refer to the latest requested update."))
        .font(.caption).foregroundStyle(.secondary)
      Divider()
      if let snapshot = model.marketDataFreshness {
        group(
          L10n.text("Security quotes"), items: snapshot.quotes,
          activity: model.marketDataActivity.quotes)
        Divider()
        group(
          L10n.text("Exchange rates"), items: snapshot.exchangeRates,
          activity: model.marketDataActivity.exchangeRates)
      } else {
        Label(status.title, systemImage: status.symbol).foregroundStyle(.secondary)
      }
      Divider()
      Label(
        L10n.text("Transactions are imported manually. Completeness is not checked."),
        systemImage: "square.and.arrow.down"
      )
      .font(.caption).foregroundStyle(.secondary)
      HStack {
        Spacer()
        Button(L10n.text("Refresh market data")) { refresh() }
          .disabled(model.busy || model.quoteUpdating || model.exchangeRatesUpdating || !canRefresh)
      }
    }
    .padding(18).frame(width: 390)
    .accessibilityIdentifier("data-freshness-details")
  }

  private func group(
    _ title: String, items: [MarketDataFreshness.Item],
    activity: MarketDataActivity.Retrieval
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(title).font(.subheadline.weight(.semibold))
        Spacer()
        Text(
          items.isEmpty
            ? L10n.text("Not required")
            : L10n.text(
              "%@ / %@ current", String(items.filter { $0.state == .current }.count),
              String(items.count))
        )
        .font(.caption).foregroundStyle(.secondary)
      }
      if !items.isEmpty {
        DisclosureGroup(L10n.text("Data dates")) {
          ScrollView {
            VStack(alignment: .leading, spacing: 8) {
              ForEach(items) { item in
                HStack(alignment: .top) {
                  Image(
                    systemName: item.state == .current
                      ? "checkmark.circle" : "exclamationmark.triangle"
                  )
                  .foregroundStyle(item.state == .current ? Color.green : .orange)
                  .accessibilityLabel(
                    item.state == .current ? L10n.text("Current") : L10n.text("Needs attention"))
                  Text(item.name).lineLimit(2)
                  Spacer()
                  Text(item.date.map(WorkbenchFormat.dayLabel) ?? L10n.text("Missing"))
                    .foregroundStyle(.secondary)
                }
                if item.state == .unknownCalendar {
                  Text(L10n.text("The trading calendar is not supported.")).foregroundStyle(
                    .secondary)
                } else if item.state != .current, let date = item.expectedDate {
                  Text(L10n.text("Expected through %@", WorkbenchFormat.dayLabel(date)))
                    .foregroundStyle(.secondary)
                }
              }
            }.padding(.top, 6)
          }.frame(maxHeight: 180)
        }.font(.caption)
      }
      timestamp(L10n.text("Last checked"), activity.lastChecked)
      timestamp(L10n.text("Last successful retrieval"), activity.lastSucceeded)
      timestamp(L10n.text("Last downloaded change"), activity.lastUpdated)
      if activity.failed {
        Label(
          L10n.text("The last retrieval did not complete successfully."),
          systemImage: "exclamationmark.triangle"
        )
        .font(.caption).foregroundStyle(.orange)
      }
    }
  }

  private func timestamp(_ title: String, _ date: Date?) -> some View {
    HStack {
      Text(title)
      Spacer()
      Text(
        date.map {
          $0.formatted(
            .dateTime.day().month().year().hour().minute().locale(AppLanguage.current.locale))
        }
          ?? L10n.text("Not recorded"))
    }.font(.caption).foregroundStyle(.secondary)
  }

  private var hasQuoteSource: Bool {
    model.document.securities.contains {
      $0.retired != true && (canUpdateHistoricalQuotes($0) || canUpdateLatestQuote($0))
    }
  }
  private var needsRates: Bool { model.marketDataFreshness?.exchangeRates.isEmpty == false }
  private var canRefresh: Bool { hasQuoteSource || needsRates }

  private func refresh() {
    if hasQuoteSource { model.updateAllQuotes() }
    if needsRates { model.updateExchangeRates() }
  }
}
