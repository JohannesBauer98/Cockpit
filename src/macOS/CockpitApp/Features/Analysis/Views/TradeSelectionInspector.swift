import AnalysisState
import AppContracts
import DesignSystem
import DesktopPortfolioControls
import Foundation
import PortfolioCore
import SwiftUI

struct TradeSelectionInspector: View {
  @Environment(\.hidesFinancialValues) private var hidden
  let trade: TradeReportRow
  let security: Security?
  let portfolio: String?
  let document: PortfolioDocument
  let openSecurity: () -> Void

  private var name: String { security?.name ?? L10n.text("Security") }

  var body: some View {
    let bookings = trade.originalTransactions(in: document)
    Panel {
      VStack(alignment: .leading, spacing: 0) {
        ScrollView {
          VStack(alignment: .leading, spacing: 14) {
            heading
            summary
            positionData
            Divider()
            originalBookings(bookings)
          }
          .padding(WorkbenchStyle.panelInset)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 115, maxHeight: .infinity)
        Divider()
        Button(action: openSecurity) {
          Text(L10n.text("Open details")).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .help(L10n.text("Open details for %@", name))
        .padding(WorkbenchStyle.panelInset)
      }
    }
    .accessibilityIdentifier("trade-selection-inspector")
  }

  private var heading: some View {
    HStack(alignment: .top, spacing: 10) {
      SymbolTile(name: name, code: security?.ticker)
      VStack(alignment: .leading, spacing: 7) {
        PanelTitle(name, portfolio)
        HStack(spacing: 5) {
          StatusPill(active: trade.end == nil, title: trade.statusTitle)
          StatusPill(active: false, title: trade.isLong ? L10n.text("Long") : L10n.text("Short"))
        }
      }
    }
  }

  private var summary: some View {
    let result = WorkbenchFormat.decimal(trade.profitLoss)
      .map { NSDecimalNumber(decimal: $0).doubleValue }
    return HStack(alignment: .top, spacing: 12) {
      metric(L10n.text("Result"), color: hidden ? .secondary : WorkbenchFormat.percentColor(result)) {
        FinancialValue(trade.resultText)
      }
      Divider()
      metric(L10n.text("Return"), color: WorkbenchFormat.percentColor(trade.returnPercent),
        detail: trade.irr.map { L10n.text("IRR %@", WorkbenchFormat.percent($0, signed: true)) }
      ) {
        Text(WorkbenchFormat.percent(trade.returnPercent, signed: true))
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(12)
    .background(WorkbenchStyle.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
  }

  private func metric<Value: View>(
    _ title: String, color: Color, detail: String? = nil, @ViewBuilder value: () -> Value
  ) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      value().font(.title3.weight(.semibold)).foregroundStyle(color)
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
      if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  private var positionData: some View {
    VStack(alignment: .leading, spacing: 7) {
      PanelTitle(L10n.text("Position details"))
      valueRow(L10n.text("Entry")) { FinancialValue(WorkbenchFormat.money(trade.entry, trade.currency)) }
      valueRow(trade.valueTitle) { FinancialValue(WorkbenchFormat.money(trade.currentOrExit, trade.currency)) }
      valueRow(L10n.text("Shares")) { FinancialValue(WorkbenchFormat.number(trade.shares)) }
      valueRow(L10n.text("Holding period")) { Text(L10n.text("%@ days", String(trade.holdingDays))) }
      if let end = trade.end {
        valueRow(L10n.text("End")) { Text(WorkbenchFormat.dayLabel(end)) }
      }
    }
  }

  private func valueRow<Value: View>(_ title: String, @ViewBuilder value: () -> Value) -> some View {
    LabeledContent {
      value().monospacedDigit().multilineTextAlignment(.trailing)
    } label: {
      Text(title).foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .combine)
  }

  private func originalBookings(_ bookings: [PortfolioCore.Transaction]) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      PanelTitle(title: L10n.text("Original transactions")) {
        if !bookings.isEmpty {
          Text(bookings.count, format: .number)
            .font(.caption.weight(.semibold)).monospacedDigit()
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(WorkbenchStyle.teal.opacity(0.10), in: Capsule())
        }
      }
      if bookings.isEmpty {
        Text(L10n.text("No transactions")).font(.subheadline).foregroundStyle(.secondary)
      } else {
        Text(L10n.text("These are the original amounts. They can differ from the values used for this position."))
          .font(.caption).foregroundStyle(.secondary)
        ForEach(bookings) { transaction in
          TradeOriginalBookingRow(transaction: transaction, document: document)
        }
      }
    }
  }
}

private struct TradeOriginalBookingRow: View {
  let transaction: PortfolioCore.Transaction
  let document: PortfolioDocument
  @State private var showsBooking = false

  private var symbol: String {
    switch transaction.type {
    case "BUY": "cart"
    case "SELL": "arrow.up.right"
    default: "list.bullet.rectangle"
    }
  }

  var body: some View {
    Button { showsBooking.toggle() } label: {
      HStack(spacing: 8) {
        Image(systemName: symbol)
          .foregroundStyle(WorkbenchStyle.teal)
          .frame(width: 27, height: 27)
          .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(bookingLabel(transaction.type)).fontWeight(.medium)
          Text(WorkbenchFormat.dayLabel(transaction.date))
            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        Spacer(minLength: 4)
        FinancialValue(WorkbenchFormat.money(transaction.amount, transaction.currency))
          .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        Image(systemName: "chevron.right")
          .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }
      .padding(7)
      .background(showsBooking ? WorkbenchStyle.teal.opacity(0.10) : WorkbenchStyle.panel,
        in: RoundedRectangle(cornerRadius: 7))
      .overlay {
        RoundedRectangle(cornerRadius: 7).strokeBorder(WorkbenchStyle.panelBorder)
          .allowsHitTesting(false).accessibilityHidden(true)
      }
      .contentShape(Rectangle())
      .accessibilityElement(children: .combine)
    }
    .buttonStyle(.plain)
    .popover(isPresented: $showsBooking, arrowEdge: .leading) {
      ViewThatFits(in: .vertical) {
        inspector.fixedSize(horizontal: false, vertical: true)
        ScrollView { inspector }
      }
      .frame(width: 340)
      .frame(maxHeight: 440)
      .padding(8)
    }
  }

  private var inspector: some View {
    TransactionInspector(transaction: transaction, document: document)
  }
}
