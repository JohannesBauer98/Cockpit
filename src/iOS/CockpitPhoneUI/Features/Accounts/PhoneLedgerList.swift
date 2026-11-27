import AppCharts
import AppContracts
import AppPresentation
import SwiftUI

struct PhoneLedgerList: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.assetVisibility) private var visibility
  @Environment(\.previewsReportLoading) private var previewsReportLoading
  @State private var evaluation: Evaluation?
  let push: (PhoneRoute) -> Void

  private struct Key: Equatable {
    let stamp: DocumentStamp
    let date: String
  }

  private struct Evaluation {
    let key: Key
    let result: Result<LedgerBalancesReport, Error>
  }

  var body: some View {
    let key = Key(stamp: model.stamp, date: model.options.date)
    let result: Result<LedgerBalancesReport, Error>? = previewsReportLoading ? nil : model.isPreview
      ? Result { try calculateLedgerBalances(document: model.document, date: key.date) }
      : evaluation.flatMap { $0.key == key ? $0.result : nil }
    let report = try? result?.get()
    Group {
      PhoneAction(title: L10n.text("Record Transaction"), symbol: "plus") {
        push(.editBooking(nil))
      }
      .disabled(AssetVisibility.active.accounts(in: model.document).isEmpty
        && AssetVisibility.active.portfolios(in: model.document).isEmpty)
      .accessibilityIdentifier("phone.ledger.record-transaction")
      if case .failure(let error)? = result {
        DataWarnings(title: L10n.text("Valuation Notes"), messages: [error.localizedDescription])
      }

      PhoneMetricPair(first: PhoneMetric(title: L10n.text("Cash"),
        value: WorkbenchFormat.money(report?.cashValue, model.document.baseCurrency), isLoading: result == nil),
        second: PhoneMetric(title: L10n.text("Securities"),
          value: WorkbenchFormat.money(report?.portfolioTotal, model.document.baseCurrency), isLoading: result == nil))
      PhoneSection(L10n.text("Cash accounts")) {
        if visibility.accounts(in: model.document).isEmpty {
          PhoneEmpty(title: L10n.text(model.document.accounts.isEmpty ? "No accounts" : "No active accounts"),
            symbol: "building.columns")
        } else {
          PhoneCard {
            ForEach(visibility.accounts(in: model.document)) { account in
              let balance = report?.accountBalances[account.id]
              Button { push(.account(account.id)) } label: {
                PhoneRow(title: account.name, detail: account.currency, symbol: "building.columns",
                  value: WorkbenchFormat.money(balance, account.currency), next: true, isValueLoading: result == nil)
              }.buttonStyle(.plain)
            }
          }
        }
        if let report, report.cashValue == nil, !model.document.accounts.isEmpty {
          notice(L10n.text("Exchange rates for the total balance are missing on the valuation date."))
        }
        PhoneAction(title: L10n.text("Add account"), symbol: "plus", prominent: false) { push(.editEntity(.account, nil)) }
      }
      PhoneSection(L10n.text("Securities accounts")) {
        if visibility.portfolios(in: model.document).isEmpty {
          PhoneEmpty(title: L10n.text(model.document.portfolios.isEmpty ? "No securities accounts" : "No active portfolios"),
            symbol: "briefcase")
        } else {
          PhoneCard {
            ForEach(visibility.portfolios(in: model.document)) { portfolio in
              Button { push(.portfolio(portfolio.id)) } label: {
                PhoneRow(title: portfolio.name, detail: model.document.accounts.first { $0.id == portfolio.referenceAccountId }?.name,
                  symbol: "briefcase", value: WorkbenchFormat.money(report?.portfolioValues[portfolio.id], model.document.baseCurrency),
                  next: true, isValueLoading: result == nil)
              }.buttonStyle(.plain)
            }
          }
        }
        if let report, report.portfolioTotal == nil, !model.document.portfolios.isEmpty {
          notice(L10n.text("Quotes or exchange rates for the total balance are missing on the valuation date."))
        }
        PhoneAction(title: L10n.text("Add portfolio"), symbol: "plus", prominent: false) {
          push(.editEntity(.portfolio, nil))
        }.accessibilityIdentifier("phone.ledger.add-portfolio")
      }
      PhoneRecentLedgerBookings(push: push)
    }.task(id: key) {
      guard !model.isPreview else { return }
      let document = model.document
      let result: Result<LedgerBalancesReport, Error>
      do {
        result = .success(try await calculateReport {
          try calculateLedgerBalances(document: document, date: key.date)
        })
      } catch { result = .failure(error) }
      guard !Task.isCancelled, model.stamp == key.stamp, model.options.date == key.date else { return }
      evaluation = Evaluation(key: key, result: result)
    }
  }

  private func notice(_ message: String) -> some View {
    Label(message, systemImage: "info.circle")
      .font(.caption).foregroundStyle(.secondary)
  }
}
