import AppCharts
import AppContracts
import AppPresentation
import SwiftUI
#if os(iOS)
import UIKit
#endif

enum PhoneTheme {
  static let ink = Color(red: 0.06, green: 0.23, blue: 0.21)
  static let mint = Color(red: 0.65, green: 0.87, blue: 0.77)

  static func accent(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? mint : WorkbenchStyle.accent
  }

  static func surface(_ scheme: ColorScheme) -> Color {
    WorkbenchStyle.panel
  }
  static func canvas(_ scheme: ColorScheme) -> Color {
    WorkbenchStyle.background
  }
}

enum PhoneControlMetrics {
  static let touchSize: CGFloat = 44
  static let surfaceHeight: CGFloat = 36
  static let surfaceInset = (touchSize - surfaceHeight) / 2
  static let pageVerticalInset: CGFloat = 8
  static let sectionSpacing: CGFloat = 12
}

struct PhoneCard<Content: View>: View {
  @Environment(\.colorScheme) private var scheme
  private let lazy: Bool
  let content: Content

  init(lazy: Bool = false, @ViewBuilder content: () -> Content) {
    self.lazy = lazy
    self.content = content()
  }

  var body: some View {
    Group {
      if lazy {
        LazyVStack(alignment: .leading, spacing: 0) { content }
      } else {
        VStack(alignment: .leading, spacing: 0) { content }
      }
    }
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(PhoneTheme.surface(scheme), in: RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner))
      .overlay {
        RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner).strokeBorder(WorkbenchStyle.panelBorder.opacity(0.65))
          .allowsHitTesting(false)
      }
  }
}

struct PhonePanelHeading: View {
  let title: String
  var subtitle: String? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.headline).accessibilityAddTraits(.isHeader)
      if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(.secondary) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct PhoneSegmentedControl<Option: Hashable>: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.dynamicTypeSize) private var typeSize
  let title: String
  let options: [Option]
  @Binding var selection: Option
  var subdued = false
  var compact = false
  let label: (Option) -> String

  var body: some View {
    Group {
      if typeSize.isAccessibilitySize {
        stack
      } else {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in segment(option, horizontal: true) }
          }
          stack
        }
      }
    }
    .padding(.horizontal, 2)
    .background {
      trackShape.fill(subdued ? Color.primary.opacity(0.06) : WorkbenchStyle.panel)
        .overlay { trackShape.strokeBorder(WorkbenchStyle.panelBorder.opacity(0.65)) }
        .padding(.vertical, 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(title)
  }

  private var trackShape: RoundedRectangle {
    RoundedRectangle(cornerRadius: subdued && !typeSize.isAccessibilitySize ? 20 : 10)
  }

  private var stack: some View {
    VStack(spacing: 2) {
      ForEach(options, id: \.self) { option in segment(option, horizontal: false) }
    }
  }

  private func segment(_ option: Option, horizontal: Bool) -> some View {
    let selected = selection == option
    let fill = subdued ? PhoneTheme.accent(scheme).opacity(0.17) : WorkbenchStyle.accent
    return Button { selection = option } label: {
      Text(label(option))
        .font((compact ? Font.footnote : .subheadline).weight(selected ? .semibold : .medium))
        .fixedSize(horizontal: horizontal, vertical: true)
        .padding(.horizontal, compact ? 5 : 7)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, minHeight: PhoneControlMetrics.surfaceHeight)
        .foregroundStyle(selected && !subdued ? Color.white : Color.primary)
        .background(selected ? fill : .clear, in: RoundedRectangle(cornerRadius: subdued && horizontal ? 18 : 8))
        .frame(minHeight: PhoneControlMetrics.touchSize)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

struct PhoneChoiceLabel: View {
  @Environment(\.colorScheme) private var scheme
  let title: String
  var font: Font = .body

  var body: some View {
    HStack(spacing: 6) {
      Text(title).fixedSize(horizontal: false, vertical: true)
      Image(systemName: "chevron.up.chevron.down")
        .font(.caption.weight(.semibold)).accessibilityHidden(true)
    }
    .font(font)
    .foregroundStyle(PhoneTheme.accent(scheme))
    .frame(minHeight: PhoneControlMetrics.touchSize)
    .contentShape(Rectangle())
  }
}

struct PhoneSection<Content: View>: View {
  let title: String
  let content: Content
  init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.headline).accessibilityAddTraits(.isHeader)
      content
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct PhoneRow: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.dynamicTypeSize) private var typeSize
  let title: String
  var detail: String? = nil
  var symbol: String? = nil
  var value: String? = nil
  var sensitive = true
  var next = false
  var compact = false
  var isValueLoading = false
  var accessorySymbol: String? = nil

  var body: some View {
    HStack(spacing: 10) {
      if let symbol {
        Image(systemName: symbol)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(PhoneTheme.accent(scheme))
          .frame(width: 30, height: 30)
          .background(PhoneTheme.accent(scheme).opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
          .frame(width: 34)
          .accessibilityHidden(true)
      }
      if typeSize.isAccessibilitySize, value != nil || isValueLoading {
        VStack(alignment: .leading, spacing: 4) {
          rowText
          valueSlot
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        rowText
        Spacer(minLength: 5)
        valueSlot
      }
      if let accessory = accessorySymbol ?? (next ? "chevron.right" : nil) {
        Image(systemName: accessory).font(.caption2.weight(.semibold))
          .foregroundStyle(.secondary).accessibilityHidden(true)
      }
    }
    .padding(.horizontal, 13)
    .padding(.vertical, compact ? 4 : 6)
    .frame(minHeight: PhoneControlMetrics.touchSize)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private var valueSlot: some View {
    if isValueLoading || value != nil {
      LoadingValueLabel(isLoading: isValueLoading, width: 68, height: 9,
        loadingLabel: L10n.text("Calculating…")) {
        rowValue(value ?? "—")
      }
    }
  }

  private var rowText: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.subheadline.weight(compact ? .regular : .semibold))
      if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
    }
  }

  private func rowValue(_ value: String) -> some View {
    Group {
      if sensitive { FinancialValue(value) }
      else { Text(value) }
    }.font(.subheadline.weight(.medium)).monospacedDigit()
  }
}

struct PhoneEmpty: View {
  @Environment(\.colorScheme) private var scheme
  let title: String
  let symbol: String
  var detail: String? = nil

  var body: some View {
    PhoneCard {
      VStack(spacing: 9) {
        Image(systemName: symbol).font(.title2).foregroundStyle(PhoneTheme.accent(scheme))
          .accessibilityHidden(true)
        Text(title).font(.subheadline.weight(.semibold))
        if let detail {
          Text(detail).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
      }.frame(maxWidth: .infinity).padding(22)
    }
  }
}

struct PhoneBulkSelectionBar<Actions: View>: View {
  @Environment(\.colorScheme) private var scheme
  let count: Int
  let clearID: String
  let clear: () -> Void
  @ViewBuilder let actions: () -> Actions

  var body: some View {
    PhoneControlGroup {
      Label(L10n.text("%@ selected", count.formatted(.number.locale(AppLanguage.current.locale))),
        systemImage: "checkmark.circle")
        .font(.subheadline.weight(.semibold)).foregroundStyle(PhoneTheme.accent(scheme))
        .frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: 6) {
        actions()
        Button(action: clear) {
          PhoneCompactLabel(title: L10n.text("Clear selection"), symbol: "xmark", iconOnly: true)
        }.buttonStyle(.plain).accessibilityIdentifier(clearID)
      }
    }
    .padding(.horizontal, 10).padding(.vertical, 2)
    .background(PhoneTheme.accent(scheme).opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
  }
}

struct PhoneSelectionMenu<Options: View>: View {
  @Environment(\.colorScheme) private var scheme
  let title: String
  let selection: String
  var showsTitle = false
  @ViewBuilder let options: () -> Options

  var body: some View {
    Menu(content: options) {
      Group {
        if showsTitle {
          HStack(spacing: 8) {
            Text(title).foregroundStyle(.primary)
              .lineLimit(1).minimumScaleFactor(0.65).layoutPriority(1)
            bookingSelection
              .foregroundStyle(PhoneTheme.accent(scheme))
              .frame(minWidth: 24, maxWidth: .infinity, alignment: .trailing)
            indicator.fixedSize().foregroundStyle(PhoneTheme.accent(scheme))
          }
        } else {
          HStack(spacing: 12) {
            Text(selection).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            indicator
          }
        }
      }
      .frame(maxWidth: .infinity, minHeight: PhoneControlMetrics.touchSize, alignment: .leading)
      .contentShape(Rectangle())
    }
    .accessibilityLabel(title)
    .accessibilityValue(selection)
  }

  private var indicator: some View {
    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
      .accessibilityHidden(true)
  }

  private var bookingSelection: some View {
    let name = selection.split(whereSeparator: \.isNewline).joined(separator: " ")
    let value = Text(verbatim: name).lineLimit(1)
    return ViewThatFits(in: .horizontal) {
      value.fixedSize(horizontal: true, vertical: false)
      value.hidden()
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) {
          value.fixedSize(horizontal: true, vertical: false)
        }
        .clipped()
        .mask {
          HStack(spacing: 0) {
            Color.white
            LinearGradient(colors: [.white, .clear], startPoint: .leading, endPoint: .trailing)
              .frame(width: 16)
          }
        }
    }
  }
}

struct PhoneMetric: View {
  let title: String
  let value: String
  var sensitive = true
  var isLoading = false
  var valueFont: Font = .title3.weight(.semibold)

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      LoadingValueLabel(isLoading: isLoading, width: 86, height: 11,
        loadingLabel: L10n.text("Calculating…")) {
        Group {
          if sensitive { FinancialValue(value) }
          else { Text(value) }
        }.font(valueFont).monospacedDigit()
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct PhoneMetricPair: View {
  let first: PhoneMetric
  let second: PhoneMetric
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    PhoneCard {
      Group {
        if typeSize.isAccessibilitySize {
          stacked
        } else {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { first; Divider(); second }.fixedSize(horizontal: false, vertical: true)
            stacked
          }
        }
      }
      .padding(14)
    }
  }

  private var stacked: some View {
    VStack(alignment: .leading, spacing: 12) { first; Divider(); second }
  }
}

struct PhoneAction: View {
  let title: String
  let symbol: String
  var prominent = true
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Label(title, systemImage: symbol)
        .font(.subheadline.weight(.semibold))
        .multilineTextAlignment(.center)
    }
    .buttonStyle(PhoneActionButtonStyle(prominent: prominent))
  }
}

private struct PhoneActionButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  let prominent: Bool

  func makeBody(configuration: Configuration) -> some View {
    let label = configuration.label.padding(.horizontal, 12).padding(.vertical, 4)
      .foregroundStyle(prominent ? Color.white : Color.primary)
      .frame(maxWidth: .infinity, minHeight: PhoneControlMetrics.surfaceHeight)
    return Group {
      if prominent {
        label.cockpitGlass(in: Capsule(), interactive: enabled, fallback: PhoneTheme.ink, tint: PhoneTheme.ink)
      } else {
        label.background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))
      }
    }
    .frame(minHeight: PhoneControlMetrics.touchSize)
    .contentShape(Rectangle())
    .opacity(!enabled ? 0.42 : configuration.isPressed ? 0.72 : 1)
  }
}

/// The title viewport stays still while only the overflowing text moves.
struct PhoneSecurityTitle: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  @State private var availableWidth: CGFloat = 0
  @State private var titleWidth: CGFloat = 0
  @State private var offset: CGFloat = 0
  let title: String

  private let edge: CGFloat = 7
  private var scrolls: Bool { !reduceMotion && availableWidth > 0 && titleWidth > availableWidth + 1 }

  var body: some View {
    let distance = scrolls && scenePhase == .active ? titleWidth - availableWidth + 2 * edge : 0
    Text(title)
      .font(WorkbenchStyle.pageTitleFont)
      .lineLimit(1)
      .foregroundStyle(scrolls ? Color.clear : Color.primary)
      .frame(maxWidth: .infinity, alignment: .leading)
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(title)
      .accessibilityAddTraits([.isStaticText, .isHeader])
      .accessibilityIdentifier("phone.page.title")
      .overlay(alignment: .leading) {
        if !reduceMotion {
          Color.clear
            .overlay(alignment: .leading) {
              Text(title).font(WorkbenchStyle.pageTitleFont).lineLimit(1).fixedSize()
                .foregroundStyle(.primary)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { titleWidth = $0 }
                .padding(.horizontal, edge)
                .offset(x: offset)
            }
            .mask {
              HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                  .frame(width: edge)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                  .frame(width: edge)
              }
            }
            .opacity(scrolls ? 1 : 0)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
      }
      .task(id: distance) { await scroll(distance: distance) }
  }

  private func scroll(distance: CGFloat) async {
    var reset = Transaction()
    reset.disablesAnimations = true
    withTransaction(reset) { offset = 0 }
    guard distance > 0 else { return }
    let pause = 1.25
    let duration = max(1.15, Double(distance) / 30)
    do {
      while !Task.isCancelled {
        try await Task.sleep(for: .seconds(pause))
        try Task.checkCancellation()
        withAnimation(.easeInOut(duration: duration)) { offset = -distance }
        try await Task.sleep(for: .seconds(duration + pause))
        try Task.checkCancellation()
        withAnimation(.easeInOut(duration: duration)) { offset = 0 }
        try await Task.sleep(for: .seconds(duration))
      }
    } catch {
      // The view, available width, or accessibility preference changed.
    }
  }
}

@MainActor
func dismissKeyboard(animated: Bool = true) {
  #if os(iOS)
  func resign() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
  }
  if animated { resign() } else { UIView.performWithoutAnimation(resign) }
  #endif
}

struct PhoneField: View {
  let label: String
  @Binding var value: String
  var decimal = false
  var showsKeyboardDone = false
  @FocusState private var focused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
      HStack(spacing: 8) {
        TextField(label, text: $value)
          .focused($focused)
          .textFieldStyle(.plain)
          #if os(iOS)
          .keyboardType(decimal ? .decimalPad : .default)
          #endif
          .padding(10)
          .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
        if showsKeyboardDone && focused {
          Button {
            focused = false
          } label: {
            Text(L10n.text("Done")).frame(minWidth: 44, minHeight: 44)
          }
          .buttonStyle(.borderless)
          .accessibilityIdentifier("phone.field.done")
        }
      }
    }
  }
}

struct PhoneSearchField: View {
  let title: String
  let prompt: String
  @Binding var text: String
  var rounded = false

  var body: some View {
    HStack(spacing: 9) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
      TextField(title, text: $text, prompt: Text(prompt).foregroundColor(.secondary))
        .textFieldStyle(.plain).accessibilityLabel(title)
      if !text.isEmpty {
        Button { text = "" } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            .frame(width: PhoneControlMetrics.touchSize, height: PhoneControlMetrics.touchSize)
        }.buttonStyle(.plain).accessibilityLabel(L10n.text("Clear search"))
      }
    }
    .padding(.leading, 12).padding(.trailing, text.isEmpty ? 12 : 0)
    .frame(minHeight: PhoneControlMetrics.touchSize)
    .background {
      RoundedRectangle(cornerRadius: rounded ? 18 : 10)
        .fill(Color.primary.opacity(0.06))
        .padding(.vertical, PhoneControlMetrics.surfaceInset)
    }
  }
}

struct PhoneCompactLabel: View {
  @Environment(\.colorScheme) private var scheme
  let title: String
  let symbol: String
  var strong = false
  var iconOnly = false
  var compact = false
  var menuChevron = false
  var fillsWidth = false
  var usesGlass = true
  var glassCornerRadius: CGFloat? = nil

  var body: some View {
    Group {
      if strong {
        label.cockpitGlass(in: Capsule(), interactive: true, fallback: PhoneTheme.ink, tint: PhoneTheme.ink)
      } else if !usesGlass {
        label
      } else if let glassCornerRadius {
        label.cockpitGlass(in: RoundedRectangle(cornerRadius: glassCornerRadius), interactive: true,
          fallback: PhoneTheme.accent(scheme).opacity(0.11))
      } else {
        label.cockpitGlass(in: Capsule(), interactive: true,
          fallback: PhoneTheme.accent(scheme).opacity(0.11))
      }
    }
    .frame(minWidth: PhoneControlMetrics.touchSize, minHeight: PhoneControlMetrics.touchSize)
    .contentShape(Rectangle())
    .accessibilityLabel(title)
  }

  private var label: some View {
    Group {
      if iconOnly { Image(systemName: symbol) }
      else if menuChevron {
        HStack(spacing: 5) {
          Label(title, systemImage: symbol)
          Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
        }
      } else { Label(title, systemImage: symbol) }
    }
      .font((compact ? Font.caption : .subheadline).weight(.semibold))
      .foregroundStyle(strong ? Color.white : PhoneTheme.accent(scheme))
      .padding(.horizontal, iconOnly ? 0 : compact ? 6 : 10).padding(.vertical, 3)
      .frame(minWidth: PhoneControlMetrics.surfaceHeight, minHeight: PhoneControlMetrics.surfaceHeight)
      .frame(maxWidth: fillsWidth ? .infinity : nil)
  }
}

/// A single material surface with two independently accessible buttons.
struct PhoneGlassControlPair<Leading: View, Trailing: View>: View {
  @Environment(\.colorScheme) private var scheme
  var cornerRadius: CGFloat = 14
  @ViewBuilder let leading: () -> Leading
  @ViewBuilder let trailing: () -> Trailing

  var body: some View {
    HStack(spacing: 0) {
      leading()
      Divider().frame(height: 22)
        .accessibilityHidden(true)
      trailing()
        .background {
          RoundedRectangle(cornerRadius: max(0, cornerRadius - 2))
            .fill(PhoneTheme.accent(scheme).opacity(0.08))
            .padding(.horizontal, 2)
            .padding(.vertical, PhoneControlMetrics.surfaceInset + 2)
            .allowsHitTesting(false)
        }
    }
    .phoneControlGlass(in: RoundedRectangle(cornerRadius: cornerRadius))
  }
}

extension View {
  func phoneInlineNavigationTitle(_ title: String) -> some View {
    #if os(iOS)
    navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    #else
    navigationTitle(title)
    #endif
  }

  func phoneControlRow(inset: CGFloat = 13) -> some View {
    padding(.horizontal, inset)
      .frame(minHeight: PhoneControlMetrics.touchSize)
  }

  /// Draw the glass inside the control's full touch target.
  func phoneControlGlass(in shape: some InsettableShape) -> some View {
    background {
      Color.clear.cockpitGlass(in: shape, fallback: .regularMaterial)
        .padding(.vertical, PhoneControlMetrics.surfaceInset)
        .allowsHitTesting(false)
    }
  }
}

enum PhoneDialogAction {
  case cancel, done

  var title: String {
    switch self {
    case .cancel: L10n.text("Cancel")
    case .done: L10n.text("Done")
    }
  }

  var role: ButtonRole? { self == .cancel ? .cancel : nil }
}

struct PhoneDialogToolbar: ToolbarContent {
  let action: PhoneDialogAction
  var identifier: String?
  let dismiss: () -> Void

  var body: some ToolbarContent {
    ToolbarItem(placement: action == .cancel ? .cancellationAction : .confirmationAction) {
      let button = Button(action.title, role: action.role, action: dismiss)
      if let identifier {
        button.accessibilityIdentifier(identifier)
      } else {
        button
      }
    }
  }
}

struct PhoneDialogButton: View {
  let action: PhoneDialogAction
  let dismiss: () -> Void

  var body: some View {
    Button(role: action.role, action: dismiss) {
      let label = Text(action.title).font(.subheadline.weight(.semibold))
        .padding(.horizontal, 12)
        .frame(minHeight: PhoneControlMetrics.surfaceHeight)
      Group {
        if action == .done {
          label.foregroundStyle(.white)
            .cockpitGlass(in: Capsule(), interactive: true, fallback: WorkbenchStyle.accent, tint: WorkbenchStyle.accent)
        } else {
          label.foregroundStyle(.primary)
            .cockpitGlass(in: Capsule(), interactive: true, fallback: .regularMaterial)
        }
      }
      .frame(minWidth: PhoneControlMetrics.touchSize, minHeight: PhoneControlMetrics.touchSize)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

struct PhoneSheetHeader: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  let title: String
  let action: PhoneDialogAction
  let dismiss: () -> Void

  var body: some View {
    Group {
      if typeSize.isAccessibilitySize {
        stacked
      } else {
        ViewThatFits(in: .horizontal) {
          row { heading }
          stacked
        }
      }
    }
    .padding(.horizontal, 16)
    .padding(.top, PhoneControlMetrics.pageVerticalInset)
  }

  private var heading: some View {
    Text(title).font(WorkbenchStyle.pageTitleFont)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.isHeader)
  }

  private var stacked: some View {
    VStack(alignment: .leading, spacing: 4) {
      row { EmptyView() }
      heading
    }
  }

  private func row(@ViewBuilder content: () -> some View) -> some View {
    HStack(spacing: 8) {
      if action == .cancel { PhoneDialogButton(action: action, dismiss: dismiss) }
      content()
      Spacer(minLength: 0)
      if action == .done { PhoneDialogButton(action: action, dismiss: dismiss) }
    }
  }
}

struct PhoneControlGroup<Content: View>: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  @ViewBuilder let content: () -> Content

  var body: some View {
    let layout = typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(spacing: 6))
    layout { content() }
  }
}

struct PhoneRowLink: View {
  let title: String
  let symbol: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      PhoneRow(title: title, symbol: symbol, next: true)
    }.buttonStyle(.plain)
  }
}

/// A dedicated editing or review screen owns the scroll view so its footer stays reachable.
struct PhoneTaskLayout<Content: View, Footer: View>: View {
  @Environment(\.colorScheme) private var scheme
  @ViewBuilder let content: () -> Content
  @ViewBuilder let footer: () -> Footer

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: PhoneControlMetrics.sectionSpacing) { content() }
          .padding(.horizontal, 16).padding(.vertical, PhoneControlMetrics.pageVerticalInset)
          .frame(maxWidth: 580).frame(maxWidth: .infinity)
      }
      #if os(iOS)
      .scrollDismissesKeyboard(.interactively)
      #endif
      VStack(spacing: 5) { footer() }
        .padding(.horizontal, 16).padding(.vertical, 4)
        .frame(maxWidth: 580).frame(maxWidth: .infinity)
        .background(PhoneTheme.canvas(scheme))
        .overlay(alignment: .top) { Divider() }
    }
  }
}

extension View {
  @ViewBuilder func phoneBottomBar(@ViewBuilder content: () -> some View) -> some View {
    #if compiler(>=6.2)
    if #available(iOS 26, macOS 26, *) {
      safeAreaBar(edge: .bottom, spacing: 0, content: content)
    } else {
      safeAreaInset(edge: .bottom, spacing: 0, content: content)
    }
    #else
    safeAreaInset(edge: .bottom, spacing: 0, content: content)
    #endif
  }
}

extension AppSection {
  var phoneTitle: String {
    switch self {
    case .accounts: L10n.text("Accounts")
    case .performance: L10n.text("Performance")
    case .dashboards: L10n.text("Dashboards")
    case .transfer: L10n.text("Import & Export")
    default: title
    }
  }
}
