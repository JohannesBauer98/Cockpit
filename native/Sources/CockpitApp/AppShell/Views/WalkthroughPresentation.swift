import AppContracts
import AppInterface
import DesignSystem
import FeatureAllocation
import FeatureAnalysis
import FeatureWalkthrough
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI

/// An in-memory, read-only adapter for existing views. No AppModel, database, file catalog,
/// preferences, credentials, timers or market-data coordinator is ever constructed.
@MainActor final class WalkthroughSample {
  let model: FeatureModel
  let allocation: TaxonomyAllocation
  private let document: PortfolioDocument
  private var currentOverview: Overview
  private var period: ReportPeriod = .year
  private var customStart = WorkbenchFormat.day("2025-01-01")!
  private let valuationDate = WorkbenchFormat.day("2025-06-30")!

  private var options: OverviewOptions {
    let start = period == .custom
      ? Calendar.current.date(byAdding: .day, value: -1, to: customStart)
      : period.startDate(ending: valuationDate)
    return OverviewOptions(date: "2025-06-30", from: start.map(ReportDate.day), costMethod: "fifo")
  }

  private func recalculatePreview() {
    model.objectWillChange.send()
    if let updated = try? calculateOverview(document, options: options) { currentOverview = updated }
  }

  init() throws {
    var document = try parsePortfolioXML(Self.xml)
    document.securities[0].name = L10n.text("Example Equity Fund")
    document.accounts[0].name = L10n.text("Example Account")
    document.portfolios[0].name = L10n.text("Example Portfolio")
    let taxonomy = Taxonomy(
      id: "walkthrough-allocation", name: L10n.text("Asset Classes"),
      root: Classification(id: "walkthrough-root", name: L10n.text("Portfolio"),
        weight: "10000", children: [
          Classification(id: "walkthrough-securities", name: L10n.text("Securities"), weight: "7000",
            assignments: document.securities.map {
              ClassificationAssignment(vehicleId: $0.id, weight: "10000")
            }),
          Classification(id: "walkthrough-cash", name: L10n.text("Cash"), weight: "3000",
            assignments: document.accounts.map {
              ClassificationAssignment(vehicleId: $0.id, weight: "10000")
            }),
        ]))
    document.taxonomies = [taxonomy]
    let options = OverviewOptions(date: "2025-06-30", from: ReportPeriod.year.startDate(ending: WorkbenchFormat.day("2025-06-30")!).map(ReportDate.day), costMethod: "fifo")
    let overview = try calculateOverview(document, options: options)
    allocation = try calculateTaxonomyAllocation(document, taxonomyId: taxonomy.id, options: options)
    let immutable = document
    self.document = immutable
    currentOverview = overview
    model = FeatureModel(session: ())
    model.readDocument = { immutable }
    model.readProjectName = { L10n.text("Sample portfolio") }
    model.readDatabaseReady = { true }
    model.readOverview = { [weak self] in self?.currentOverview }
    model.readOptions = { [weak self] in self?.options ?? options }
    model.readCostMethod = { "fifo" }
    model.readValuationDate = { WorkbenchFormat.day("2025-06-30")! }
    model.readCustomStartDate = { [weak self] in self?.customStart ?? WorkbenchFormat.day("2025-01-01")! }
    model.writeCustomStartDate = { [weak self] date in
      self?.customStart = date
      self?.recalculatePreview()
    }
    model.readPeriod = { [weak self] in self?.period ?? .year }
    model.writePeriod = { [weak self] period in
      self?.period = period
      self?.recalculatePreview()
    }
    // All write/import/file/provider callbacks intentionally remain unbound.
  }

  // Exact public reference/synthetic.xml input, embedded so installed apps never need a checkout.
  // Names are localized above, and the illustrative allocation is added only in memory.
  private static let xml = """
    <client>
      <version>70</version>
      <baseCurrency>EUR</baseCurrency>
      <securities>
        <security>
          <uuid>11111111-1111-4111-8111-111111111111</uuid><name>Synthetische Beispielaktie</name>
          <currencyCode>EUR</currencyCode><feed>MANUAL</feed>
          <prices><price t="2025-01-01" v="10000000000"/><price t="2025-06-30" v="12512500000"/></prices>
        </security>
      </securities>
      <accounts>
        <account>
          <uuid>22222222-2222-4222-8222-222222222222</uuid><name>Synthetisches Konto</name><currencyCode>EUR</currencyCode>
          <transactions>
            <account-transaction><uuid>aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1</uuid><date>2025-01-01T00:00</date><currencyCode>EUR</currencyCode><amount>200000</amount><type>DEPOSIT</type></account-transaction>
            <account-transaction><uuid>aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2</uuid><date>2025-01-02T10:00</date><currencyCode>EUR</currencyCode><amount>100500</amount><security reference="../../../../../securities/security"/><shares>1000000000</shares><type>BUY</type></account-transaction>
            <account-transaction><uuid>aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3</uuid><date>2025-05-01T10:00</date><currencyCode>EUR</currencyCode><amount>30000</amount><security reference="../../../../../securities/security"/><shares>250000000</shares><type>SELL</type></account-transaction>
            <account-transaction><uuid>aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa4</uuid><date>2025-06-01T10:00</date><currencyCode>EUR</currencyCode><amount>1234</amount><security reference="../../../../../securities/security"/><type>DIVIDENDS</type></account-transaction>
            <account-transaction><uuid>aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa5</uuid><date>2025-06-02T10:00</date><currencyCode>EUR</currencyCode><amount>123</amount><type>FEES</type></account-transaction>
            <account-transaction><uuid>aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa6</uuid><date>2026-01-01T00:00</date><currencyCode>EUR</currencyCode><amount>99999</amount><type>REMOVAL</type></account-transaction>
          </transactions>
        </account>
      </accounts>
      <portfolios>
        <portfolio>
          <uuid>33333333-3333-4333-8333-333333333333</uuid><name>Synthetisches Depot</name><referenceAccount reference="../../../accounts/account"/>
          <transactions>
            <portfolio-transaction><uuid>bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1</uuid><date>2025-01-02T10:00</date><currencyCode>EUR</currencyCode><amount>100500</amount><security reference="../../../../../securities/security"/><shares>1000000000</shares><type>BUY</type><units><unit type="FEE"><amount currency="EUR" amount="500"/></unit></units></portfolio-transaction>
            <portfolio-transaction><uuid>bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2</uuid><date>2025-05-01T10:00</date><currencyCode>EUR</currencyCode><amount>30000</amount><security reference="../../../../../securities/security"/><shares>250000000</shares><type>SELL</type></portfolio-transaction>
            <portfolio-transaction><uuid>bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb3</uuid><date>2026-01-01T10:00</date><currencyCode>EUR</currencyCode><amount>10000</amount><security reference="../../../../../securities/security"/><shares>100000000</shares><type>DELIVERY_INBOUND</type></portfolio-transaction>
          </transactions>
        </portfolio>
      </portfolios>
      <watchlists/><taxonomies/><plans/><dashboards/>
    </client>
    """
}

struct WalkthroughPresentation: View {
  @ObservedObject var state: WalkthroughState
  let sample: WalkthroughSample?
  var onSkip: () -> Void = {}
  var onFinish: () -> Void = {}
  var onNewFile: () -> Void = {}
  var onOpenFile: () -> Void = {}

  var body: some View {
    WalkthroughView(
      state: state, onSkip: onSkip, onFinish: onFinish,
      onNewFile: onNewFile, onOpenFile: onOpenFile
    ) { step in
      if let sample {
        WalkthroughSamplePreview(model: sample.model, allocation: sample.allocation, step: step)
      } else {
        EmptyPanel(
          L10n.text("Sample preview unavailable"),
          L10n.text("You can continue the tour or skip it and open your own portfolio."))
      }
    }
    .environment(\.hidesFinancialValues, false)
  }
}

/// Re-read the injected report when a native chart control changes the sample model.
/// Observing only the tour step leaves OverviewHistoryPanel's overview argument stale.
struct WalkthroughSamplePreview: View {
  @ObservedObject var model: FeatureModel
  let allocation: TaxonomyAllocation
  let step: WalkthroughStep

  var body: some View {
    if step == .welcome {
      Panel {
        VStack(alignment: .leading, spacing: 8) {
          Text(L10n.text("Overview")).font(.headline)
          WealthChart(
            points: model.overview?.timeline ?? [], currency: "EUR", returnSeries: true,
            valueLabel: L10n.text("Total Assets"),
            chartLabel: L10n.text("Portfolio Value Over Time"), chartHeight: 150)
        }.padding(18)
      }
    } else if step == .overview {
      VStack(spacing: 12) {
        OverviewHistoryPanel(model: model, overview: model.overview, currency: "EUR")
          .overlay(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 9).strokeBorder(WorkbenchStyle.teal, lineWidth: 2)
              .frame(width: 345, height: 68).padding(10).allowsHitTesting(false)
          }
        HStack(spacing: 12) {
          MetricCard(title: L10n.text("Securities"),
            value: WorkbenchFormat.money(model.overview?.securitiesValue, "EUR"),
            detail: L10n.text("Market Value of Holdings"), symbol: "chart.xyaxis.line")
          MetricCard(title: L10n.text("Accounts"),
            value: WorkbenchFormat.money(model.overview?.cashValue, "EUR"),
            detail: L10n.text("Account Balance", key: "dashboard.accountBalance"), symbol: "wallet.bifold")
        }
      }
    } else if step == .analysis {
      Panel {
        VStack(alignment: .leading, spacing: 8) {
          PanelTitle(L10n.text("Actual and Target Allocation"),
            L10n.text("Weights and deviations at a glance."))
          TaxonomyComparison(allocation: allocation)
        }.padding(18)
      }
    }
  }
}


/// Keep the real workbench mounted so replay preserves its document and view selection.
struct WalkthroughWindow: View {
  @ObservedObject var model: AppModel
  @ObservedObject var walkthrough: WalkthroughCoordinator
  @Binding var hidesFinancialValues: Bool
  @State private var sample: WalkthroughSample?

  var body: some View {
    ZStack {
      RootView(model: model, hidesFinancialValues: $hidesFinancialValues)
        .disabled(walkthrough.isPresented)
        .opacity(walkthrough.isPresented ? 0 : 1)
        .accessibilityHidden(walkthrough.isPresented)
      if walkthrough.isPresented {
        WalkthroughPresentation(
          state: walkthrough.state, sample: sample,
          onSkip: { walkthrough.dismiss(.skipped) },
          onFinish: { walkthrough.dismiss(.finished) },
          onNewFile: {
            walkthrough.dismiss(.finished)
            Task { @MainActor in
              await Task.yield()
              model.chooseNewDatabase()
            }
          },
          onOpenFile: {
            walkthrough.dismiss(.finished)
            Task { @MainActor in
              await Task.yield()
              model.chooseOpenDatabase()
            }
          })
      }
    }
    .task {
      // Give the app delegate's initial Finder URL precedence over first-run routing.
      await Task.yield()
      walkthrough.offerIfNeeded(hasOpenDocument: model.databaseReady)
    }
    .onChange(of: walkthrough.isPresented, initial: true) { _, presented in
      sample = presented ? try? WalkthroughSample() : nil
    }
    .onChange(of: model.databaseReady) { _, ready in
      if ready { walkthrough.openedDocument() }
    }
  }
}
