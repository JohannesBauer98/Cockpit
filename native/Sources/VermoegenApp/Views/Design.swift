import AppKit
import Charts
import Foundation
import PortfolioCore
import SwiftUI

enum WorkbenchStyle {
  static let teal = Color(nsColor: NSColor(srgbRed: 0.15, green: 0.47, blue: 0.39, alpha: 1))
  static let gold = Color(nsColor: NSColor(srgbRed: 0.68, green: 0.52, blue: 0.28, alpha: 1))
  static let palette: [Color] = [teal, gold, .blue, .mint, .indigo, .orange, .purple, .pink]
  static let panel = Color(nsColor: .controlBackgroundColor)
  static let background = Color(nsColor: .windowBackgroundColor)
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
        throw ViewInputError("\(label): Gib eine gültige Dezimalzahl ein.")
      }
      source = source.replacingOccurrences(of: ".", with: "").replacingOccurrences(
        of: ",", with: ".")
    }
    guard source.range(of: #"^[0-9]{1,20}(\.\#(fraction))?$"#, options: .regularExpression) != nil,
      var result = decimal(source), result >= 0
    else {
      throw ViewInputError("\(label): Gib eine positive Dezimalzahl ein.")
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
    return value < 0 ? .red : WorkbenchStyle.teal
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
    return date.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(locale))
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
      throw ViewInputError("Gib die Uhrzeit als Stunden und Minuten ein, optional mit Sekunden.")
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
    guard !result.isEmpty else { throw ViewInputError("\(label) fehlt.") }
    return result
  }

  static func validatedCurrency(_ value: String) throws -> String {
    let result = trimmed(value).uppercased()
    guard result.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil else {
      throw ViewInputError("Die Währung muss aus drei Buchstaben bestehen.")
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
func bookingLabel(_ type: String) -> String { bookingLabels[type] ?? type }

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
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(.system(size: 32, weight: .semibold)).tracking(-1.05)
        .accessibilityAddTraits(.isHeader)
      Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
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
      .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 14))
      .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.separator.opacity(0.44)) }
  }
}

struct PanelTitle<Trailing: View>: View {
  let title: String
  let subtitle: String?
  @ViewBuilder var trailing: () -> Trailing

  var body: some View {
    HStack(alignment: .center, spacing: 10) {
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.headline).accessibilityAddTraits(.isHeader)
        if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
      }
      Spacer()
      trailing()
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
  @State private var expanded = false

  var body: some View {
    let distinct = Array(NSOrderedSet(array: messages)).compactMap { $0 as? String }
    if !distinct.isEmpty {
      DisclosureGroup(isExpanded: $expanded) {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(distinct, id: \.self) { message in Text(message).textSelection(.enabled) }
        }.font(.caption).padding(.top, 4).frame(maxWidth: .infinity, alignment: .leading)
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

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 5) {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        Image(systemName: symbol)
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(WorkbenchStyle.teal)
          .frame(width: 27, height: 27)
          .background(WorkbenchStyle.teal.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
      }
      Text(value).font(.system(size: 24, weight: .semibold)).monospacedDigit().lineLimit(1)
        .minimumScaleFactor(0.64)
      Text(detail).font(.caption2).foregroundStyle(detailColor).lineLimit(1)
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      featured ? WorkbenchStyle.teal.opacity(0.13) : WorkbenchStyle.panel,
      in: RoundedRectangle(cornerRadius: 12)
    )
    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator.opacity(0.45)) }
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
      .foregroundStyle(color)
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

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.title2.weight(.semibold))
        if let subtitle { Text(subtitle).foregroundStyle(.secondary) }
      }.padding(18)
      Divider()
      Form { content() }
        .formStyle(.grouped)
        .frame(minHeight: 160, idealHeight: 345, maxHeight: 520)
        .disabled(submitting)
      if let error {
        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red)
          .font(.subheadline).padding([.horizontal, .bottom], 15)
      }
      Divider()
      HStack {
        Spacer()
        if submitting { ProgressView().controlSize(.small).accessibilityLabel("Wird geprüft") }
        Button("Abbrechen", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
        Button(actionTitle, action: submit).keyboardShortcut(.defaultAction).buttonStyle(
          .borderedProminent
        ).tint(WorkbenchStyle.teal).disabled(submitting)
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
  var valueLabel = "Vermögen"
  var chartLabel = "Vermögensentwicklung"
  @State private var selectedDate: Date?

  private var selectedPoint: TimelinePoint? {
    guard let selectedDate else { return nil }
    let key = WorkbenchFormat.iso(selectedDate)
    return points.first(where: { $0.date >= key }) ?? points.last
  }

  var body: some View {
    if points.isEmpty {
      EmptyPanel(
        "Keine bewertbare Zeitreihe",
        "Für diesen Zeitraum sind keine vollständigen Bewertungsdaten vorhanden.",
        symbol: "chart.xyaxis.line")
    } else {
      VStack(alignment: .leading, spacing: 9) {
        Chart {
          ForEach(points, id: \.date) { point in
            if let day = WorkbenchFormat.day(point.date) {
              if returnSeries, let change = point.returnPercent {
                LineMark(x: .value("Datum", day), y: .value("Rendite", change))
                  .foregroundStyle(WorkbenchStyle.teal)
              } else if !returnSeries {
                AreaMark(
                  x: .value("Datum", day), y: .value(valueLabel, point.value),
                  series: .value("Reihe", valueLabel)
                )
                .foregroundStyle(
                  .linearGradient(
                    colors: [
                      WorkbenchStyle.teal.opacity(0.25), WorkbenchStyle.teal.opacity(0.015),
                    ], startPoint: .top, endPoint: .bottom))
                LineMark(
                  x: .value("Datum", day), y: .value(valueLabel, point.value),
                  series: .value("Reihe", valueLabel)
                )
                .foregroundStyle(WorkbenchStyle.teal)
                .lineStyle(StrokeStyle(lineWidth: 2))
                if showCapital {
                  LineMark(
                    x: .value("Datum", day), y: .value("Kapital", point.invested),
                    series: .value("Reihe", "Kapital")
                  )
                  .foregroundStyle(WorkbenchStyle.gold)
                  .lineStyle(StrokeStyle(lineWidth: 1.4, dash: [4, 3]))
                }
              }
            }
          }
          if let point = selectedPoint, let date = WorkbenchFormat.day(point.date) {
            RuleMark(x: .value("Auswahl", date)).foregroundStyle(.secondary.opacity(0.55))
          }
        }
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
          AxisMarks(values: .automatic(desiredCount: 6)) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
            AxisValueLabel {
              if let date = value.as(Date.self) {
                Text(
                  date, format: .dateTime.day().month(.abbreviated).locale(WorkbenchFormat.locale))
              }
            }
          }
        }
        .chartYAxis {
          AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
            AxisValueLabel {
              if let number = value.as(Double.self) {
                Text(
                  returnSeries
                    ? WorkbenchFormat.percent(number)
                    : number.formatted(
                      .number.notation(.compactName).locale(WorkbenchFormat.locale)))
              }
            }
          }
        }
        .frame(height: 225)
        .accessibilityLabel(returnSeries ? "Zeitgewichtete Rendite" : chartLabel)
        if let point = selectedPoint {
          HStack {
            Text(WorkbenchFormat.dayLabel(point.date)).fontWeight(.semibold)
            Text(
              returnSeries
                ? WorkbenchFormat.percent(point.returnPercent)
                : WorkbenchFormat.money(point.value, currency))
            if !returnSeries && showCapital {
              Text(WorkbenchFormat.money(point.invested, currency)).foregroundStyle(
                WorkbenchStyle.gold)
            }
          }.font(.caption).monospacedDigit()
        } else if !returnSeries && showCapital {
          HStack(spacing: 14) {
            Label("Depot und Konten", systemImage: "minus").foregroundStyle(WorkbenchStyle.teal)
            Label("Anfangswert + Nettozuflüsse", systemImage: "ellipsis").foregroundStyle(
              WorkbenchStyle.gold)
          }.font(.caption)
        }
      }
    }
  }
}

func ledgerNames(_ document: PortfolioDocument) -> [String: String] {
  Dictionary(
    document.securities.map { ($0.id, $0.name) } + document.accounts.map { ($0.id, $0.name) }
      + document.portfolios.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
}
