import AppContracts
import AppPresentation
import Charts
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
#endif

package func chartTrendScale(_ values: some Sequence<Double>) -> Double {
  let magnitude = values.reduce(0.0) { largest, value in
    value.isFinite ? max(largest, abs(value)) : largest
  }
  return magnitude > 0 ? magnitude : 1
}

package struct ChartSelection<Value: Equatable>: Equatable {
  private var hovered: Value?
  private var pinned: Value?

  package var value: Value? { pinned ?? hovered }
  package var pinnedValue: Value? { pinned }

  package mutating func hover(_ value: Value?) {
    guard pinned == nil else { return }
    hovered = value
  }

  package mutating func togglePin(_ value: Value?) {
    pinned = pinned == value ? nil : value
    hovered = nil
  }

  mutating func scrub(_ value: Value?) {
    pinned = value
    hovered = nil
  }

  package mutating func reset() {
    hovered = nil
    pinned = nil
  }

  package init(hovered: Value? = nil, pinned: Value? = nil) {
    self.hovered = hovered
    self.pinned = pinned
  }
}

extension View {
  package func chartPointerSelection<Value: Plottable>(
    _ selection: Binding<ChartSelection<Value>>, axis: Axis = .horizontal
  ) -> some View {
    chartPointerSelection(selection) { proxy, point, _ in
      switch axis {
      case .horizontal: proxy.value(atX: point.x, as: Value.self)
      case .vertical: proxy.value(atY: point.y, as: Value.self)
      }
    }
  }

  package func chartPointerSelection<Value: Equatable>(
    _ selection: Binding<ChartSelection<Value>>, allowsTouchScrubbing: Bool = false,
    resolve: @escaping (ChartProxy, CGPoint, CGSize) -> Value?
  ) -> some View {
    chartOverlay { proxy in
      GeometryReader { geometry in
        if let anchor = proxy.plotFrame {
          let plot = geometry[anchor]
          let resolvePoint: (CGPoint) -> Value? = { point in resolve(proxy, point, plot.size) }
          Group {
            #if os(iOS)
            if allowsTouchScrubbing {
              ChartTouchSurface(onTap: { point in
                selection.wrappedValue.togglePin(resolvePoint(point))
              }, onScrub: { point in
                let clamped = CGPoint(x: min(max(point.x, 0), plot.width), y: point.y)
                guard let value = resolvePoint(clamped), value != selection.wrappedValue.value else { return }
                selection.wrappedValue.scrub(value)
              })
            } else {
              Rectangle().fill(.clear).contentShape(Rectangle())
                .onTapGesture { point in selection.wrappedValue.togglePin(resolvePoint(point)) }
            }
            #else
            Rectangle().fill(.clear).contentShape(Rectangle())
              .onContinuousHover { phase in
                var next = selection.wrappedValue
                guard next.pinnedValue == nil else { return }
                switch phase {
                case .active(let point):
                  next.hover(resolvePoint(point))
                case .ended:
                  next.hover(nil)
                }
                if next != selection.wrappedValue { selection.wrappedValue = next }
              }
              .onTapGesture { point in selection.wrappedValue.togglePin(resolvePoint(point)) }
            #endif
          }
          .frame(width: plot.width, height: plot.height)
          .position(x: plot.midX, y: plot.midY)
          .accessibilityHidden(true)
        }
      }
    }
  }

  package func workbenchDateAxis(spansYears: Bool = true) -> some View {
    #if os(iOS)
    let tickCount = 3
    #else
    let tickCount = 6
    #endif
    return chartXAxis {
      AxisMarks(values: .automatic(desiredCount: tickCount)) { value in
        AxisValueLabel(anchor: dateAxisAnchor(value), verticalSpacing: 4) {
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

  private func dateAxisAnchor(_ value: AxisValue) -> UnitPoint {
    guard value.count > 1 else { return .top }
    if value.index == 0 { return .topLeading }
    if value.index == value.count - 1 { return .topTrailing }
    return .top
  }

  package func workbenchValueAxis(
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

#if os(iOS)
private struct ChartTouchSurface: UIViewRepresentable {
  let onTap: (CGPoint) -> Void
  let onScrub: (CGPoint) -> Void

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.scrub(_:)))
    pan.maximumNumberOfTouches = 1
    pan.delegate = context.coordinator
    let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
    tap.require(toFail: pan)
    view.addGestureRecognizer(pan)
    view.addGestureRecognizer(tap)
    return view
  }

  func updateUIView(_ view: UIView, context: Context) {
    context.coordinator.onTap = onTap
    context.coordinator.onScrub = onScrub
  }

  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    var onTap: ((CGPoint) -> Void)?
    var onScrub: ((CGPoint) -> Void)?

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
      guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
      let velocity = pan.velocity(in: pan.view)
      return abs(velocity.x) > abs(velocity.y)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool
    {
      // The enclosing scroll view may start recognizing before the chart pan.
      other.view is UIScrollView
    }

    @objc func tap(_ gesture: UITapGestureRecognizer) {
      onTap?(gesture.location(in: gesture.view))
    }

    @objc func scrub(_ gesture: UIPanGestureRecognizer) {
      switch gesture.state {
      case .began, .changed, .ended: onScrub?(gesture.location(in: gesture.view))
      default: break
      }
    }
  }
}
#endif

package struct ChartSelectionRule: ChartContent {
  package let date: Date

  package var body: some ChartContent {
    RuleMark(x: .value(L10n.text("Selection"), date))
      .foregroundStyle(.secondary.opacity(0.55))
      .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
      .accessibilityHidden(true)
  }

  package init(date: Date) {
    self.date = date
  }
}

package func nearestChartValue(to date: Date?, in sortedDates: [Date]) -> Date? {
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

package enum WorkbenchChartStyle {
  package static let primary = WorkbenchStyle.teal
  package static let muted = WorkbenchStyle.adaptive(
    light: (0.40, 0.53, 0.37), dark: (0.66, 0.77, 0.55))
  package static let lineStroke = StrokeStyle(lineWidth: 2.25)
  package static let comparisonStroke = StrokeStyle(lineWidth: 1.75, dash: [4, 3])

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

  package static func seriesColor(at index: Int) -> Color {
    seriesColors[index % seriesColors.count]
  }

  package static func signedColor(isNegative: Bool) -> Color {
    isNegative ? muted : primary
  }

  package static func areaGradient(_ color: Color = primary) -> LinearGradient {
    LinearGradient(
      colors: [color.opacity(0.25), color.opacity(0.015)], startPoint: .top, endPoint: .bottom)
  }

  package static func barGradient(_ color: Color, isNegative: Bool) -> LinearGradient {
    LinearGradient(
      colors: [color, color.opacity(0.58)],
      startPoint: isNegative ? .bottom : .top, endPoint: isNegative ? .top : .bottom)
  }

  package static func heatmapTint(_ value: Double?, scale: Double = 20) -> Color {
    guard let value, value.isFinite, value != 0, scale > 0 else {
      return .secondary.opacity(0.07)
    }
    let strength = min(abs(value) / scale, 1)
    return signedColor(isNegative: value < 0).opacity(0.12 + strength * 0.28)
  }
}

package struct ChartDetailValue {
  package let label: String
  package let value: String
  package let color: Color

  package init(label: String, value: String, color: Color) {
    self.label = label
    self.value = value
    self.color = color
  }
}

package struct ChartDetailStrip: View {
  package let title: String?
  package let values: [ChartDetailValue]
  private let allowsTouchScrubbing: Bool

  package var body: some View {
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
          #if os(macOS)
          Label(L10n.text("Hover to explore · Click to pin"), systemImage: "cursorarrow")
            .foregroundStyle(.secondary)
          #else
          Label(allowsTouchScrubbing ? L10n.text("Tap or drag to inspect the chart")
            : L10n.text("Tap the chart to inspect a value"), systemImage: "hand.tap")
            .foregroundStyle(.secondary)
          #endif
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

  package init(title: String? = nil, values: [ChartDetailValue], allowsTouchScrubbing: Bool = false) {
    self.title = title
    self.values = values
    self.allowsTouchScrubbing = allowsTouchScrubbing
  }
}

package struct ChartHeatmapCell: View {
  package let title: String
  package let value: String
  package let tint: Color
  package var foreground: Color = .primary
  package var detail: String? = nil
  package var caption: String? = nil
  @State private var hovered = false
  @State private var expanded = false

  package var body: some View {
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

  package init(
    title: String, value: String, tint: Color, foreground: Color = .primary, detail: String? = nil,
    caption: String? = nil
  ) {
    self.title = title
    self.value = value
    self.tint = tint
    self.foreground = foreground
    self.detail = detail
    self.caption = caption
  }
}
