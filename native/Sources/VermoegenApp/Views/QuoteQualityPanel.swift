import PortfolioCore
import SwiftUI

struct QuoteQualityPanel: View {
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  let security: Security
  @ObservedObject var model: AppModel
  @State private var checked: Key?
  @State private var metrics: QuoteQuality?
  @State private var failure: String?

  private struct Key: Equatable {
    let document: DocumentStamp
    let securityId: String
    let today: String
  }

  var body: some View {
    let key = Key(
      document: DocumentStamp(model), securityId: security.id, today: WorkbenchFormat.iso(Date()))
    let calendar = marketCalendars.first { $0.0 == security.calendar }?.1 ?? L10n.text("Standard")
    Panel {
      VStack(alignment: .leading, spacing: 10) {
        PanelTitle(
          L10n.text("Kursqualität"),
          L10n.text("Historische Kurse · Handelskalender %@", String(calendar)))
        if checked != key {
          ProgressView(L10n.text("Kursqualität wird geprüft")).controlSize(.small)
        } else if let failure {
          Label(
            hidesFinancialValues ? L10n.text("Kursqualität konnte nicht geprüft werden") : failure,
            systemImage: "exclamationmark.triangle"
          ).foregroundStyle(.secondary)
        } else if let metrics, let period = metrics.checkInterval, period.start <= period.end {
          result(metrics, period: period)
        } else {
          Text(L10n.text("Im Prüfzeitraum liegen keine historischen Kurse vor."))
            .font(.subheadline).foregroundStyle(.secondary)
        }
      }.padding(14)
    }.task(id: key) { await check(key) }
  }

  @ViewBuilder private func result(_ metrics: QuoteQuality, period: QuoteQualityInterval)
    -> some View
  {
    Text(L10n.text("Prüfzeitraum %@", dateRange(period))).font(.caption).foregroundStyle(.secondary)
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], alignment: .leading) {
      metric(L10n.text("Vollständigkeit"), WorkbenchFormat.percent(metrics.completeness * 100))
      metric(L10n.text("Kurse vorhanden"), String(metrics.actualCount))
      metric(L10n.text("Kurse erwartet"), String(metrics.expectedCount))
      metric(L10n.text("Fehlende Kurse"), String(metrics.expectedCount - metrics.actualCount))
    }
    if metrics.missingIntervals.isEmpty {
      Label(L10n.text("Keine Kurslücken im Prüfzeitraum"), systemImage: "checkmark.circle")
        .font(.caption).foregroundStyle(WorkbenchStyle.teal)
    } else {
      intervalList(L10n.text("Fehlende Kurszeiträume"), metrics.missingIntervals)
    }
    if !metrics.unexpectedIntervals.isEmpty {
      intervalList(L10n.text("Kurse an Tagen ohne Handel"), metrics.unexpectedIntervals)
      Text(L10n.text("Gespeicherte Kurse an Tagen ohne Handel zählen zur Vollständigkeit."))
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
}
