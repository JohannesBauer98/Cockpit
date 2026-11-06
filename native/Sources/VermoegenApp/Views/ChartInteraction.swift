import Charts
import Foundation
import SwiftUI

// Use one unit-free scale for all lines so the chart retains their relative shape.
func chartTrendScale(_ values: some Sequence<Double>) -> Double {
  let magnitude = values.reduce(0.0) { largest, value in
    value.isFinite ? max(largest, abs(value)) : largest
  }
  return magnitude > 0 ? magnitude : 1
}

struct ChartSelection<Value: Equatable>: Equatable {
  private var hovered: Value?
  private var pinned: Value?

  var value: Value? { pinned ?? hovered }

  mutating func hover(_ value: Value?) {
    guard pinned == nil else { return }
    hovered = value
  }

  mutating func togglePin(_ value: Value?) {
    pinned = pinned == value ? nil : value
    hovered = nil
  }

  mutating func reset() {
    hovered = nil
    pinned = nil
  }
}

extension View {
  func chartPointerSelection<Value: Plottable>(
    _ selection: Binding<ChartSelection<Value>>, axis: Axis = .horizontal
  ) -> some View {
    chartPointerSelection(selection) { proxy, point, _ in
      switch axis {
      case .horizontal: proxy.value(atX: point.x, as: Value.self)
      case .vertical: proxy.value(atY: point.y, as: Value.self)
      }
    }
  }

  func chartPointerSelection<Value: Equatable>(
    _ selection: Binding<ChartSelection<Value>>,
    resolve: @escaping (ChartProxy, CGPoint, CGSize) -> Value?
  ) -> some View {
    chartOverlay { proxy in
      GeometryReader { geometry in
        if let anchor = proxy.plotFrame {
          let plot = geometry[anchor]
          Rectangle().fill(.clear).contentShape(Rectangle())
            .frame(width: plot.width, height: plot.height)
            .onContinuousHover { phase in
              var next = selection.wrappedValue
              switch phase {
              case .active(let point):
                next.hover(resolve(proxy, point, plot.size))
              case .ended:
                next.hover(nil)
              }
              if next != selection.wrappedValue { selection.wrappedValue = next }
            }
            .onTapGesture { point in
              selection.wrappedValue.togglePin(resolve(proxy, point, plot.size))
            }
            .position(x: plot.midX, y: plot.midY)
            .accessibilityHidden(true)
        }
      }
    }
  }

  func workbenchDateAxis(spansYears: Bool = true) -> some View {
    chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 6)) { value in
        AxisValueLabel {
          if let date = value.as(Date.self) {
            if spansYears {
              Text(
                date,
                format: .dateTime.month(.abbreviated).year().locale(AppLanguage.current.locale))
            } else {
              Text(
                date, format: .dateTime.day().month(.abbreviated).locale(AppLanguage.current.locale)
              )
            }
          }
        }
      }
    }
  }

  func workbenchValueAxis(
    showLabels: Bool = true,
    format: @escaping (Double) -> String = { value in
      value.formatted(.number.notation(.compactName).locale(WorkbenchFormat.locale))
    }
  ) -> some View {
    chartYAxis {
      AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
        if showLabels {
          AxisValueLabel {
            if let number = value.as(Double.self) { Text(format(number)) }
          }
        }
      }
    }
  }
}

struct ChartSelectionRule: ChartContent {
  let date: Date

  var body: some ChartContent {
    RuleMark(x: .value(L10n.text("Auswahl"), date))
      .foregroundStyle(.secondary.opacity(0.55))
      .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
      .accessibilityHidden(true)
  }
}

func nearestChartValue(to date: Date?, in sortedDates: [Date]) -> Date? {
  guard let date, !sortedDates.isEmpty else { return nil }
  var lower = sortedDates.startIndex
  var upper = sortedDates.endIndex
  while lower < upper {
    let middle = lower + (upper - lower) / 2
    if sortedDates[middle] < date {
      lower = middle + 1
    } else {
      upper = middle
    }
  }
  if lower == sortedDates.startIndex { return sortedDates.first }
  if lower == sortedDates.endIndex { return sortedDates.last }
  let before = sortedDates[lower - 1]
  let after = sortedDates[lower]
  return date.timeIntervalSince(before) <= after.timeIntervalSince(date) ? before : after
}

enum WorkbenchChartStyle {
  static let primary = WorkbenchStyle.teal
  static let muted = WorkbenchStyle.adaptive(light: (0.40, 0.53, 0.37), dark: (0.66, 0.77, 0.55))
  static let lineStroke = StrokeStyle(lineWidth: 2.25)
  static let comparisonStroke = StrokeStyle(lineWidth: 1.75, dash: [4, 3])

  private static let seriesColors: [Color] = [
    primary,
    muted,
    WorkbenchStyle.adaptive(light: (0.20, 0.62, 0.48), dark: (0.30, 0.56, 0.45)),
    WorkbenchStyle.adaptive(light: (0.20, 0.32, 0.21), dark: (0.87, 0.94, 0.77)),
    WorkbenchStyle.adaptive(light: (0.47, 0.70, 0.57), dark: (0.33, 0.69, 0.52)),
    WorkbenchStyle.adaptive(light: (0.30, 0.42, 0.24), dark: (0.78, 0.86, 0.64)),
    WorkbenchStyle.adaptive(light: (0.39, 0.62, 0.35), dark: (0.47, 0.62, 0.38)),
    WorkbenchStyle.adaptive(light: (0.08, 0.30, 0.27), dark: (0.60, 0.87, 0.77)),
  ]

  static func seriesColor(at index: Int) -> Color {
    seriesColors[index % seriesColors.count]
  }

  static func signedColor(isNegative: Bool) -> Color {
    isNegative ? muted : primary
  }

  static func areaGradient(_ color: Color = primary) -> LinearGradient {
    LinearGradient(
      colors: [color.opacity(0.25), color.opacity(0.015)], startPoint: .top, endPoint: .bottom)
  }

  static func barGradient(_ color: Color, isNegative: Bool) -> LinearGradient {
    LinearGradient(
      colors: [color, color.opacity(0.58)],
      startPoint: isNegative ? .bottom : .top, endPoint: isNegative ? .top : .bottom)
  }

  static func heatmapTint(_ value: Double?, scale: Double = 20) -> Color {
    guard let value, value.isFinite, value != 0, scale > 0 else {
      return .secondary.opacity(0.07)
    }
    let strength = min(abs(value) / scale, 1)
    return signedColor(isNegative: value < 0).opacity(0.12 + strength * 0.28)
  }
}

struct ChartDetailValue {
  let label: String
  let value: String
  let color: Color
}

struct ChartDetailStrip: View {
  let title: String?
  let values: [ChartDetailValue]

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 12) {
        if let title {
          Text(title).fontWeight(.semibold)
          ForEach(Array(values.enumerated()), id: \.offset) { _, entry in
            HStack(spacing: 5) {
              Circle().fill(entry.color).frame(width: 6, height: 6).accessibilityHidden(true)
              Text(entry.label).foregroundStyle(.secondary)
              Text(entry.value).fontWeight(.medium).monospacedDigit()
            }
          }
        } else {
          Label(L10n.text("Mit der Maus erkunden · Klick fixiert"), systemImage: "cursorarrow")
            .foregroundStyle(.secondary)
        }
      }
      .font(.caption)
      .fixedSize(horizontal: true, vertical: false)
      .padding(.horizontal, 9)
      .frame(height: 28)
    }
    .background(WorkbenchStyle.background, in: RoundedRectangle(cornerRadius: 7))
    .accessibilityElement(children: .combine)
  }
}

struct ChartHeatmapCell: View {
  let title: String
  let value: String
  let tint: Color
  var foreground: Color = .primary
  var detail: String? = nil
  var caption: String? = nil
  @State private var hovered = false
  @State private var expanded = false

  var body: some View {
    Button {
      expanded.toggle()
    } label: {
      VStack(alignment: .leading, spacing: 3) {
        if let caption {
          Text(caption).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        Text(value)
          .font(.caption2.weight(.medium).monospacedDigit())
          .lineLimit(1).minimumScaleFactor(0.70)
          .foregroundStyle(foreground)
      }
      .padding(.horizontal, 6)
      .padding(.vertical, caption == nil ? 0 : 5)
      .frame(maxWidth: .infinity, minHeight: 25, alignment: caption == nil ? .center : .leading)
      .background(tint, in: RoundedRectangle(cornerRadius: 6))
      .overlay {
        RoundedRectangle(cornerRadius: 6)
          .strokeBorder(
            foreground.opacity(hovered || expanded ? 0.8 : 0.10),
            lineWidth: hovered || expanded ? 1.5 : 1)
      }
      .contentShape(RoundedRectangle(cornerRadius: 6))
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
    .help([title, value, detail].compactMap { $0 }.joined(separator: " · "))
    .accessibilityLabel(title)
    .accessibilityValue(value)
    .popover(isPresented: $expanded, arrowEdge: .bottom) {
      VStack(alignment: .leading, spacing: 5) {
        Text(title).font(.caption).foregroundStyle(.secondary)
        Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
      }
      .padding(13)
      .frame(minWidth: 125, alignment: .leading)
    }
  }
}
