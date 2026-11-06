import AppKit
import Charts
import Foundation
import PortfolioCore
import SwiftUI

enum WorkbenchStyle {
  static let accent = Color(nsColor: NSColor(srgbRed: 0.12, green: 0.40, blue: 0.37, alpha: 1))
  static let teal = adaptive(light: (0.12, 0.40, 0.37), dark: (0.43, 0.76, 0.69))
  static let gold = adaptive(light: (0.50, 0.34, 0.17), dark: (0.87, 0.69, 0.43))
  static let blue = adaptive(light: (0.26, 0.40, 0.65), dark: (0.55, 0.69, 0.92))
  static let negative = adaptive(light: (0.70, 0.22, 0.24), dark: (1.0, 0.56, 0.55))
  static let palette: [Color] = [teal, gold, blue, .mint, .indigo, .orange, .purple, .pink]
  static let panel = adaptive(light: (1, 1, 1), dark: (0.16, 0.18, 0.20))
  static let background = adaptive(light: (0.955, 0.963, 0.970), dark: (0.105, 0.12, 0.14))
  static let panelBorder = Color(nsColor: .separatorColor)
  static let panelCorner: CGFloat = 14
  static let panelInset: CGFloat = 18
  static let pageSpacing: CGFloat = 18

  static func adaptive(
    light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)
  ) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
      let components = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
      return NSColor(
        srgbRed: components.0, green: components.1, blue: components.2, alpha: 1)
    })
  }
}

enum WorkbenchFormat {
  static let locale = Locale(identifier: "de_DE")
  static let posix = Locale(identifier: "en_US_POSIX")
  static var calendar: Calendar {
    var value = Calendar(identifier: .gregorian)
    value.timeZone = .current
    return value
  }

  static func decimal(_ raw: String?) -> Decimal? {
    guard let raw, !raw.isEmpty else { return nil }
    return Decimal(string: raw, locale: posix)
  }

  static func localizedDecimal(
    _ raw: String, label: String, fractionDigits: Int = 8
  ) throws -> String {
    var source = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let fraction = "[0-9]{1,\(fractionDigits)}"
    if source.contains(",") {
      guard
        source.range(
          of: #"^([0-9]+|[0-9]{1,3}(\.[0-9]{3})+),\#(fraction)$"#,
          options: .regularExpression) != nil
      else {
        throw ViewInputError(L10n.text("%@: Enter a valid decimal number.", label))
      }
      source = source.replacingOccurrences(of: ".", with: "").replacingOccurrences(
        of: ",", with: ".")
    }
    guard source.range(of: #"^[0-9]{1,20}(\.\#(fraction))?$"#, options: .regularExpression) != nil,
      var result = decimal(source), result >= 0
    else {
      throw ViewInputError(L10n.text("%@: Enter a positive decimal number.", label))
    }
    return NSDecimalString(&result, posix)
  }

  static func money(_ raw: String?, _ currency: String) -> String {
    guard let value = decimal(raw) else { return "—" }
    return value.formatted(.currency(code: currency).locale(locale))
  }

  static func money(_ value: Double, _ currency: String) -> String {
    value.formatted(.currency(code: currency).locale(locale))
  }

  static func quote(_ raw: String?, _ currency: String) -> String {
    guard let value = decimal(raw) else { return "—" }
    return value.formatted(.number.precision(.fractionLength(2...8)).locale(locale)) + " "
      + currency
  }

  static func number(_ raw: String?) -> String {
    guard let value = decimal(raw) else { return "—" }
    return value.formatted(.number.precision(.fractionLength(0...8)).locale(locale))
  }

  static func percent(
    _ value: Double?, signed: Bool = false, fractionDigits: ClosedRange<Int> = 2...2
  ) -> String {
    guard let value, value.isFinite else { return "—" }
    return (signed && value > 0 ? "+" : "")
      + value.formatted(.number.precision(.fractionLength(fractionDigits)).locale(locale)) + " %"
  }

  static func percentColor(_ value: Double?) -> Color {
    guard let value, value != 0 else { return .secondary }
    return value < 0 ? WorkbenchStyle.negative : WorkbenchStyle.teal
  }

  static func day(_ value: String?) -> Date? {
    guard let value else { return nil }
    let parts = value.prefix(10).split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
  }

  static func iso(_ value: Date) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: value)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }

  static func dayLabel(_ value: String?) -> String {
    guard let date = day(value) else { return "—" }
    return date.formatted(
      .dateTime.day(.twoDigits).month(.twoDigits).year().locale(AppLanguage.current.locale))
  }

  static func transactionTime(_ value: String?) -> String {
    guard let value, value.dropFirst(10).first == "T" else { return "" }
    return String(value.dropFirst(11))
  }

  static func transactionDate(
    _ day: Date, time: String, preserving original: String? = nil
  ) throws -> String {
    let date = iso(day)
    let input = trimmed(time)
    let originalTime = transactionTime(original)
    if input == originalTime {
      return date + (original.map { String($0.dropFirst(10)) } ?? "")
    }
    if input.isEmpty { return date }
    guard let normalized = normalizedClockTime(input) else {
      throw ViewInputError(
        L10n.text("Enter the time as hours and minutes, with optional seconds."))
    }
    if let original, normalized == normalizedClockTime(originalTime) {
      return date + String(original.dropFirst(10))
    }
    return date + "T" + normalized
  }

  private static func normalizedClockTime(_ input: String) -> String? {
    guard
      input.range(
        of: #"^(?:[01][0-9]|2[0-3]):[0-5][0-9](?::[0-5][0-9](?:[.,][0-9]{1,9})?)?$"#,
        options: .regularExpression
      ) != nil
    else { return nil }
    if input.count == 5 { return input + ":00" }
    return input.replacingOccurrences(of: ",", with: ".")
  }

  static func trimmed(_ value: String) -> String {
    value.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  static func validatedName(_ value: String, label: String = "Name") throws -> String {
    let result = trimmed(value)
    guard !result.isEmpty else { throw ViewInputError(L10n.text("%@ is required.", label)) }
    return result
  }

  static func validatedCurrency(_ value: String) throws -> String {
    let result = trimmed(value).uppercased()
    guard result.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil else {
      throw ViewInputError(L10n.text("The currency must consist of three letters."))
    }
    return result
  }
}

struct ViewInputError: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

let bookingLabels: [String: String] = [
  "BUY": "Kauf", "SELL": "Verkauf", "DEPOSIT": "Einlage", "REMOVAL": "Entnahme",
  "DIVIDENDS": "Dividende", "INTEREST": "Zinsen", "INTEREST_CHARGE": "Zinsbelastung",
  "FEES": "Gebühren", "FEES_REFUND": "Gebührenerstattung", "TAXES": "Steuern",
  "TAX_REFUND": "Steuererstattung", "DELIVERY_INBOUND": "Einlieferung",
  "DELIVERY_OUTBOUND": "Auslieferung", "TRANSFER_IN": "Umbuchung Eingang",
  "TRANSFER_OUT": "Umbuchung Ausgang",
]
func bookingLabel(_ type: String) -> String {
  bookingLabels[type].map { L10n.legacyText($0) } ?? type
}

struct PageTitle<Actions: View>: View {
  let title: String
  let subtitle: String
  @ViewBuilder var actions: () -> Actions

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .bottom, spacing: 18) {
        heading
        Spacer(minLength: 12)
        actions()
      }
      VStack(alignment: .leading, spacing: 10) {
        heading
        actions()
      }
    }
    .accessibilityElement(children: .contain)
  }

  var heading: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.system(size: 34, weight: .semibold)).tracking(-1.1)
        .accessibilityAddTraits(.isHeader)
      Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

extension PageTitle where Actions == EmptyView {
  init(_ title: String, _ subtitle: String) {
    self.init(title: title, subtitle: subtitle) { EmptyView() }
  }
}

struct Panel<Content: View>: View {
  @ViewBuilder var content: () -> Content

  var body: some View {
    content()
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner))
      .overlay {
        RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner)
          .strokeBorder(WorkbenchStyle.panelBorder)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
  }
}

struct PanelTitle<Trailing: View>: View {
  let title: String
  let subtitle: String?
  @ViewBuilder var trailing: () -> Trailing

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .center, spacing: 12) {
        heading
        Spacer(minLength: 10)
        trailing()
      }
      VStack(alignment: .leading, spacing: 8) {
        heading
        trailing()
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var heading: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
      if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
    }
  }
}

extension PanelTitle where Trailing == EmptyView {
  init(_ title: String, _ subtitle: String? = nil) {
    self.init(title: title, subtitle: subtitle) { EmptyView() }
  }
}

struct EmptyPanel<Actions: View>: View {
  let title: String
  let message: String
  let symbol: String
  @ViewBuilder var actions: () -> Actions

  var body: some View {
    VStack(spacing: 9) {
      Image(systemName: symbol)
        .font(.system(size: 20, weight: .medium))
        .foregroundStyle(WorkbenchStyle.teal)
        .frame(width: 46, height: 46)
        .background(WorkbenchStyle.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
      Text(title).font(.headline)
      Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        .frame(maxWidth: 370)
      actions().padding(.top, 2)
    }
    .padding(22)
    .frame(maxWidth: .infinity, minHeight: 154)
  }
}

extension EmptyPanel where Actions == EmptyView {
  init(_ title: String, _ message: String, symbol: String = "tray") {
    self.init(title: title, message: message, symbol: symbol) { EmptyView() }
  }
}

struct DataWarnings: View {
  let title: String
  let messages: [String]
  var maxMessageHeight: CGFloat? = nil
  @State private var expanded = false
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  var body: some View {
    let distinct = Array(NSOrderedSet(array: messages)).compactMap { $0 as? String }
    if !distinct.isEmpty {
      DisclosureGroup(isExpanded: $expanded) {
        let content = VStack(alignment: .leading, spacing: 4) {
          if hidesFinancialValues {
            FinancialValue("")
          } else {
            ForEach(distinct, id: \.self) { message in Text(message).textSelection(.enabled) }
          }
        }
        .font(.caption).padding(.top, 4).frame(maxWidth: .infinity, alignment: .leading)
        if let maxMessageHeight {
          ViewThatFits(in: .vertical) {
            content.fixedSize(horizontal: false, vertical: true)
            ScrollView { content }
          }.frame(maxHeight: maxMessageHeight)
        } else {
          content
        }
      } label: {
        Label("\(title) (\(distinct.count))", systemImage: "exclamationmark.triangle.fill")
          .font(.subheadline.weight(.semibold))
      }
      .padding(11)
      .foregroundStyle(.primary)
      .background(WorkbenchStyle.gold.opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
    }
  }
}

struct MetricCard: View {
  let title: String
  let value: String
  let detail: String
  let symbol: String
  var featured = false
  var detailColor: Color = .secondary
  var masksValue = true

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 8) {
        Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        Image(systemName: symbol)
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(WorkbenchStyle.teal)
          .frame(width: 28, height: 28)
          .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
          .accessibilityHidden(true)
      }
      Group {
        if masksValue { FinancialValue(value) } else { Text(value) }
      }
      .font(.system(size: 25, weight: .semibold)).monospacedDigit().lineLimit(1)
      .minimumScaleFactor(0.60)
      Text(detail).font(.caption).foregroundStyle(detailColor).lineLimit(1).help(detail)
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      WorkbenchStyle.teal.opacity(featured ? 0.10 : 0),
      in: RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner)
    )
    .background(
      WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner)
    )
    .overlay {
      RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner)
        .strokeBorder(WorkbenchStyle.panelBorder)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    .accessibilityElement(children: .combine)
  }
}

struct SymbolTile: View {
  let name: String
  var code: String? = nil

  var body: some View {
    let letters = name.split(separator: " ")
    let mark =
      code.flatMap { $0.isEmpty ? nil : String($0.prefix(4)) }
      ?? (letters.count > 1
        ? letters.prefix(2).compactMap(\.first).map(String.init).joined() : String(name.prefix(3)))
    let color = WorkbenchStyle.palette[
      Int(
        name.unicodeScalars.reduce(UInt32(0)) { $0 &+ $1.value }
          % UInt32(WorkbenchStyle.palette.count))]
    Text(mark.uppercased()).font(.system(size: 10, weight: .bold, design: .rounded))
      .foregroundStyle(.primary)
      .frame(width: 34, height: 34)
      .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
      .accessibilityHidden(true)
  }
}

struct SheetLayout<Content: View>: View {
  let title: String
  let subtitle: String?
  let error: String?
  let actionTitle: String
  let cancel: () -> Void
  let submit: () -> Void
  var submitting = false
  @ViewBuilder var content: () -> Content

  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
        if !hidesFinancialValues, let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
      }.padding(WorkbenchStyle.panelInset)
      Divider()
      if hidesFinancialValues {
        FinancialPrivacyNotice(minHeight: 160)
      } else {
        Form { content() }
          .formStyle(.grouped)
          .frame(minHeight: 160, idealHeight: 345, maxHeight: 520)
          .disabled(submitting)
      }
      if !hidesFinancialValues, let error {
        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(WorkbenchStyle.negative)
          .font(.subheadline).padding([.horizontal, .bottom], 15)
      }
      Divider()
      HStack {
        Spacer()
        if submitting {
          ProgressView().controlSize(.small).accessibilityLabel(L10n.text("Checking"))
        }
        Button(L10n.text("Cancel"), role: .cancel, action: cancel).keyboardShortcut(
          .cancelAction)
        Button(actionTitle, action: submit).keyboardShortcut(.defaultAction).buttonStyle(
          .borderedProminent
        ).disabled(submitting || hidesFinancialValues)
      }.padding(14)
    }
    .frame(width: 470)
  }
}

struct WealthChart: View {
  let points: [TimelinePoint]
  let currency: String
  var returnSeries = false
  var showCapital = true
  var valueLabel = L10n.text("Portfolio Value")
  var chartLabel = L10n.text("Portfolio Value Over Time")
  var chartHeight: CGFloat = 225
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var selection = ChartSelection<Date>()

  private var masksAmounts: Bool { hidesFinancialValues && !returnSeries }

  var body: some View {
    let plottedPoints = returnSeries ? points.filter { $0.returnPercent?.isFinite == true } : points
    let scale = masksAmounts
      ? chartTrendScale(plottedPoints.lazy.flatMap { showCapital ? [$0.value, $0.invested] : [$0.value] })
      : 1
    let dates = plottedPoints.compactMap { WorkbenchFormat.day($0.date) }
    let selectedPoint = selection.value.map(WorkbenchFormat.iso).flatMap { day in
      plottedPoints.first { $0.date == day }
    }
    let spansYears = plottedPoints.first?.date.prefix(4) != plottedPoints.last?.date.prefix(4)
    if plottedPoints.isEmpty {
      EmptyPanel(
        L10n.text("No Valuation Series Available"),
        L10n.text("Complete valuation data is unavailable for this period."),
        symbol: "chart.xyaxis.line")
    } else {
      VStack(alignment: .leading, spacing: 9) {
        Chart {
          ForEach(plottedPoints, id: \.date) { point in
            if let day = WorkbenchFormat.day(point.date) {
              if returnSeries, let change = point.returnPercent {
                LineMark(
                  x: .value(L10n.text("Date"), day), y: .value(L10n.text("Return"), change)
                )
                  .foregroundStyle(WorkbenchChartStyle.primary)
                  .lineStyle(WorkbenchChartStyle.lineStroke)
                if plottedPoints.count == 1 || point.date == selectedPoint?.date {
                  PointMark(
                    x: .value(L10n.text("Date"), day), y: .value(L10n.text("Return"), change)
                  )
                    .foregroundStyle(WorkbenchChartStyle.primary)
                }
              } else if !returnSeries {
                AreaMark(
                  x: .value(L10n.text("Date"), day), y: .value(valueLabel, point.value / scale),
                  series: .value(L10n.text("Series"), valueLabel)
                )
                .foregroundStyle(WorkbenchChartStyle.areaGradient())
                LineMark(
                  x: .value(L10n.text("Date"), day), y: .value(valueLabel, point.value / scale),
                  series: .value(L10n.text("Series"), valueLabel)
                )
                .foregroundStyle(WorkbenchChartStyle.primary)
                .lineStyle(WorkbenchChartStyle.lineStroke)
                if plottedPoints.count == 1 || point.date == selectedPoint?.date {
                  PointMark(
                    x: .value(L10n.text("Date"), day), y: .value(valueLabel, point.value / scale))
                    .foregroundStyle(WorkbenchChartStyle.primary)
                }
                if showCapital {
                  LineMark(
                    x: .value(L10n.text("Date"), day),
                    y: .value(L10n.text("Capital"), point.invested / scale),
                    series: .value(L10n.text("Series"), L10n.text("Capital"))
                  )
                  .foregroundStyle(WorkbenchChartStyle.muted)
                  .lineStyle(WorkbenchChartStyle.comparisonStroke)
                }
              }
            }
          }
          if let point = selectedPoint, let date = WorkbenchFormat.day(point.date) {
            ChartSelectionRule(date: date)
          }
        }
        .chartPointerSelection($selection) { proxy, location, _ in
          nearestChartValue(to: proxy.value(atX: location.x, as: Date.self), in: dates)
        }
        .workbenchDateAxis(spansYears: spansYears)
        .workbenchValueAxis(showLabels: !masksAmounts) { value in
          returnSeries ? WorkbenchFormat.percent(value) :
            value.formatted(.number.notation(.compactName).locale(WorkbenchFormat.locale))
        }
        .frame(height: chartHeight)
        .accessibilityLabel(returnSeries ? L10n.text("Time-Weighted Rate of Return") : chartLabel)
        ChartDetailStrip(
          title: selectedPoint.map { WorkbenchFormat.dayLabel($0.date) },
          values: masksAmounts ? [] : selectedPoint.map(detailValues) ?? [])
        if !returnSeries && showCapital {
          HStack(spacing: 14) {
            Label(valueLabel, systemImage: "minus").foregroundStyle(WorkbenchChartStyle.primary)
            Label(L10n.text("Starting Value + Net Inflows"), systemImage: "ellipsis")
              .foregroundStyle(
              WorkbenchChartStyle.muted)
          }.font(.caption)
        }
      }
      .onChange(of: dates.first) { _, _ in selection.reset() }
      .onChange(of: dates.last) { _, _ in selection.reset() }
      .onChange(of: returnSeries) { _, _ in selection.reset() }
      .onChange(of: masksAmounts) { _, _ in selection.reset() }
      .onChange(of: currency) { _, _ in selection.reset() }
    }
  }

  private func detailValues(_ point: TimelinePoint) -> [ChartDetailValue] {
    if returnSeries {
      return [
        .init(
          label: L10n.text("Return"),
          value: WorkbenchFormat.percent(point.returnPercent, signed: true),
                    color: WorkbenchChartStyle.primary)]
    }
    let value = ChartDetailValue(
      label: valueLabel, value: WorkbenchFormat.money(point.value, currency), color: WorkbenchChartStyle.primary)
    guard showCapital else { return [value] }
    return [value, .init(
        label: L10n.text("Starting Value + Net Inflows"),
        value: WorkbenchFormat.money(point.invested, currency),
      color: WorkbenchChartStyle.muted)]
  }
}

func ledgerNames(_ document: PortfolioDocument) -> [String: String] {
  Dictionary(
    document.securities.map { ($0.id, $0.name) } + document.accounts.map { ($0.id, $0.name) }
      + document.portfolios.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
}
