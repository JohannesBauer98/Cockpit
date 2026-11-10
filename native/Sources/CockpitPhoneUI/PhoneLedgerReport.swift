import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

/// The account detail always uses its own scope. Only the date and report
/// options come from the current workspace settings.
struct PhoneLedgerReport: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.hidesFinancialValues) private var hidden
  let owner: LedgerDetailOwner
  let push: (PhoneRoute) -> Void

  @State private var evaluation: Evaluation?

  private struct Request: Equatable {
    let stamp: DocumentStamp
    let target: LedgerDetailTarget
    let options: OverviewOptions
  }

  private struct Evaluation {
    let request: Request
    let result: Result<LedgerDetailReport, Error>
  }

  private var request: Request {
    var options = model.options
    if case .portfolio = owner { options.from = options.date }
    return Request(stamp: model.stamp, target: owner.target, options: options)
  }

  var body: some View {
    let request = request
    let result = model.isPreview
      ? Result { try calculateLedgerDetail(request.target, document: model.document, options: request.options) }
      : evaluation.flatMap { $0.request == request ? $0.result : nil }

    Group {
      PhoneAction(title: L10n.text("Report settings"), symbol: "calendar", prominent: false) {
        push(.ledgerReportSettings)
      }
      if let result {
        switch result {
        case .success(let report):
          switch owner {
          case .account(let account): accountDetail(account, overview: report.overview)
          case .portfolio(let portfolio): portfolioDetail(portfolio, report: report)
          }
        case .failure(let error):
          DataWarnings(title: errorTitle, messages: [error.localizedDescription])
        }
      } else {
        ProgressView(L10n.text("Calculating values")).frame(maxWidth: .infinity, minHeight: 100)
      }
    }
    .task(id: request) {
      guard !model.isPreview else { return }
      let document = model.document
      let result: Result<LedgerDetailReport, Error>
      do {
        result = .success(try await calculateReport {
          try calculateLedgerDetail(request.target, document: document, options: request.options)
        })
      } catch { result = .failure(error) }
      guard !Task.isCancelled, self.request == request else { return }
      evaluation = Evaluation(request: request, result: result)
    }
  }

  private var errorTitle: String {
    switch owner {
    case .account: L10n.text("Could not calculate account values")
    case .portfolio: L10n.text("Could not calculate portfolio values")
    }
  }

  @ViewBuilder private func accountDetail(_ account: Account, overview: Overview) -> some View {
    PhoneCard {
      PhoneRow(title: L10n.text("Account Balance"),
        detail: L10n.text("As of %@", WorkbenchFormat.dayLabel(overview.date)), symbol: "wallet.bifold",
        value: WorkbenchFormat.money(overview.balances.first { $0.accountId == account.id }?.balance, account.currency))
        .accessibilityIdentifier("phone.ledger.balance")
    }
    PhoneSection(L10n.text("Balance History")) {
      PhoneCard {
        WealthChart(points: overview.timeline, currency: account.currency, showCapital: false,
          valueLabel: L10n.text("Balance"), chartLabel: L10n.text("Balance History"), chartHeight: 218)
          .padding(13)
      }
    }
    DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
  }

  @ViewBuilder private func portfolioDetail(_ portfolio: Portfolio, report: LedgerDetailReport) -> some View {
    let overview = report.overview
    let currency = overview.baseCurrency
    let visible = visibility.visibleSecurityIDs(in: model.document)
    let eligible = report.positions.filter { visible.contains($0.id) }
    let positions = hidden ? eligible.sorted { $0.holding.name.localizedStandardCompare($1.holding.name) == .orderedAscending }
      : eligible
    PhoneCard {
      PhoneRow(title: L10n.text("Portfolio value"),
        detail: L10n.text("As of %@ · Excludes reference account", WorkbenchFormat.dayLabel(overview.date)),
        symbol: "tray.full", value: WorkbenchFormat.money(overview.securitiesValue, currency))
        .accessibilityIdentifier("phone.ledger.portfolio-value")
    }
    PhoneSection(L10n.text("Open Positions")) {
      if positions.isEmpty {
        PhoneEmpty(title: L10n.text("No visible positions"), symbol: "briefcase")
      } else {
        PhoneCard {
          ForEach(positions) { position in
            DisclosureGroup {
              FinancialContent(minHeight: 48) {
                PhoneRow(title: L10n.text("Shares"), value: WorkbenchFormat.number(position.holding.shares))
                PhoneRow(title: L10n.text("Cost Basis"), value: WorkbenchFormat.money(position.metrics.costBasis, currency))
                PhoneRow(title: L10n.text("Absolute gain"), value: WorkbenchFormat.money(position.metrics.gain, currency))
                PhoneRow(title: L10n.text("Gain (%)"), detail: position.gainPercentHelp, value: position.gainPercentText)
              }
              Button { push(.security(position.id)) } label: {
                PhoneRow(title: L10n.text("Security Details"), symbol: "chart.line.uptrend.xyaxis", next: true)
              }.buttonStyle(.plain)
            } label: {
              PhoneRow(title: position.holding.name, value: WorkbenchFormat.money(position.metrics.value, currency))
            }
            .padding(.trailing, 13)
            .accessibilityIdentifier("phone.ledger.position.\(position.id)")
          }
        }
      }
    }
    PhoneSection(L10n.text("Reference Account")) {
      if let account = model.document.accounts.first(where: { $0.id == portfolio.referenceAccountId }) {
        PhoneCard {
          Button { push(.account(account.id)) } label: {
            PhoneRow(title: account.name, detail: L10n.text("Separate balance as of the valuation date"),
              symbol: "building.columns", value: WorkbenchFormat.money(report.referenceBalance?.balance, account.currency),
              next: true)
          }.buttonStyle(.plain).accessibilityIdentifier("phone.ledger.reference-account")
        }
      } else {
        PhoneEmpty(title: portfolio.referenceAccountId == nil ? L10n.text("No reference account assigned")
          : L10n.text("The linked account is unavailable"), symbol: "building.columns")
      }
    }
    DataWarnings(title: L10n.text("Valuation Notes"), messages: valuationWarnings(overview))
    DataWarnings(title: L10n.text("Reference Account"), messages: report.referenceWarnings)
  }
}
