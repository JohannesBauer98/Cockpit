import DesignSystem
import AppContracts
import AppInterface
import PortfolioCore
import SwiftUI

package struct QuoteQualityPanel: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  package let security: Security
  @ObservedObject package var model: FeatureModel
  @State private var checked: Key?
  @State private var metrics: QuoteQuality?
  @State private var failure: String?

  private struct Key: Equatable {
    let document: DocumentStamp
    let securityId: String
    let today: String
  }

  package var body: some View {
    let key = Key(
      document: DocumentStamp(model), securityId: security.id, today: WorkbenchFormat.iso(Date()))
    let calendar = marketCalendars.first { $0.0 == security.calendar }?.1 ?? L10n.text("Default")
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          L10n.text("Quote Quality"),
          L10n.text("Historical quotes · Trading calendar %@", String(calendar)))
        if checked != key {
          ProgressView(L10n.text("Checking quote quality")).controlSize(.small)
        } else if let failure {
          Label(
            hidesFinancialValues ? L10n.text("Could not check quote quality") : failure,
            systemImage: "exclamationmark.triangle"
          ).foregroundStyle(.secondary)
        } else if let metrics, let period = metrics.checkInterval, period.start <= period.end {
          result(metrics, period: period)
        } else {
          Text(L10n.text("No historical quotes in the review period."))
            .font(.subheadline).foregroundStyle(.secondary)
        }
      }.padding(14)
    }.task(id: key) { await check(key) }
  }

  @ViewBuilder private func result(_ metrics: QuoteQuality, period: QuoteQualityInterval)
    -> some View
  {
    Text(L10n.text("Review period %@", dateRange(period))).font(.caption).foregroundStyle(
      .secondary)
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], alignment: .leading) {
      metric(L10n.text("Completeness"), WorkbenchFormat.percent(metrics.completeness * 100))
      metric(L10n.text("Available quotes"), String(metrics.actualCount))
      metric(L10n.text("Expected quotes"), String(metrics.expectedCount))
      metric(L10n.text("Missing quotes"), String(metrics.expectedCount - metrics.actualCount))
    }
    if metrics.missingIntervals.isEmpty {
      Label(L10n.text("No quote gaps in the review period"), systemImage: "checkmark.circle")
        .font(.caption).foregroundStyle(WorkbenchStyle.teal)
    } else {
      intervalList(L10n.text("Periods with missing quotes"), metrics.missingIntervals)
    }
    if !metrics.unexpectedIntervals.isEmpty {
      intervalList(L10n.text("Quotes on non-trading days"), metrics.unexpectedIntervals)
      Text(L10n.text("Saved quotes on non-trading days count toward completeness."))
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  private func metric(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      FinancialValue(value).font(.title3.weight(.medium)).monospacedDigit()
    }.accessibilityElement(children: .combine)
  }

  private func intervalList(_ title: String, _ intervals: [QuoteQualityInterval]) -> some View {
    DisclosureGroup("\(title) (\(intervals.count))") {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 5) {
          ForEach(Array(intervals.reversed()), id: \.start) { interval in
            Text(dateRange(interval)).monospacedDigit().textSelection(.enabled)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.frame(height: min(145, CGFloat(intervals.count) * 25)).padding(.top, 4)
    }.font(.subheadline)
  }

  private func dateRange(_ interval: QuoteQualityInterval) -> String {
    let start = WorkbenchFormat.dayLabel(interval.start)
    return interval.start == interval.end
      ? start : "\(start) – \(WorkbenchFormat.dayLabel(interval.end))"
  }

  private func check(_ key: Key) async {
    let security = security
    failure = nil
    do {
      metrics = try await calculateReport { try calculateQuoteQuality(security, asOf: key.today) }
    } catch {
      guard !Task.isCancelled else { return }
      metrics = nil
      failure = error.localizedDescription
    }
    if !Task.isCancelled { checked = key }
  }

  package init(security: Security, model: FeatureModel) {
    self.security = security
    self.model = model
  }
}
