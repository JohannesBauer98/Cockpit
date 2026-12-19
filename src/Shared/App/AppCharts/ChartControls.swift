import AppContracts
import AppPresentation
import SwiftUI

/// A secondary chart action. The same label works in a button or menu.
package struct ChartControlLabel: View {
  let title: String
  let symbol: String
  var menu = false
  var iconOnly = false
  var fillsWidth = false

  package init(
    _ title: String, symbol: String, menu: Bool = false, iconOnly: Bool = false,
    fillsWidth: Bool = false
  ) {
    self.title = title
    self.symbol = symbol
    self.menu = menu
    self.iconOnly = iconOnly
    self.fillsWidth = fillsWidth
  }

  package var body: some View {
    HStack(spacing: 6) {
      Image(systemName: symbol).accessibilityHidden(true)
      if !iconOnly { Text(title) }
      if menu {
        Image(systemName: "chevron.down").font(.caption2).accessibilityHidden(true)
      }
    }
    .font(.subheadline.weight(.semibold))
    .foregroundStyle(WorkbenchStyle.teal)
    .padding(.horizontal, 10)
    #if os(iOS)
    .padding(.vertical, 3)
    .frame(minWidth: 36, minHeight: 36)
    #else
    .padding(.vertical, 5)
    .frame(minHeight: 27)
    #endif
    .frame(maxWidth: fillsWidth ? .infinity : nil)
    .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    #if os(iOS)
    .frame(minWidth: 44, minHeight: 44)
    #endif
    .contentShape(Rectangle())
    .accessibilityLabel(title)
  }
}

package struct ChartProfilesButton: View {
  private let title: String
  private let fillsWidth: Bool
  private let iconOnly: Bool
  let action: () -> Void

  package init(
    title: String = L10n.text("Chart Profiles"), fillsWidth: Bool = false, iconOnly: Bool = false,
    action: @escaping () -> Void
  ) {
    self.title = title
    self.fillsWidth = fillsWidth
    self.iconOnly = iconOnly
    self.action = action
  }

  package var body: some View {
    Button(action: action) {
      ChartControlLabel(title, symbol: "slider.horizontal.3", iconOnly: iconOnly, fillsWidth: fillsWidth)
    }
    .buttonStyle(.plain)
    .help(title)
    .accessibilityLabel(title)
    .accessibilityIdentifier("chart.profiles.open")
  }
}

/// A secondary menu in the card header; the current setting stays visible.
package struct ChartSettingsMenu<Options: View>: View {
  private let selection: String
  @ViewBuilder private let options: () -> Options

  package init(selection: String, @ViewBuilder options: @escaping () -> Options) {
    self.selection = selection
    self.options = options
  }

  package var body: some View {
    Menu {
      options()
    } label: {
      ChartControlLabel(selection, symbol: "slider.horizontal.3", menu: true)
    }
    #if os(macOS)
    .menuStyle(.borderlessButton).menuIndicator(.hidden)
    #endif
    .accessibilityLabel(L10n.text("Chart Settings"))
    .accessibilityValue(selection)
  }
}

package struct OverviewChartMetricPicker: View {
  @Binding var showsReturn: Bool

  package init(showsReturn: Binding<Bool>) { _showsReturn = showsReturn }

  package var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 2) {
        option(false).fixedSize(horizontal: true, vertical: false)
        option(true).fixedSize(horizontal: true, vertical: false)
      }
      VStack(alignment: .leading, spacing: 2) { option(false); option(true) }
    }
    .padding(2)
    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    .accessibilityElement(children: .contain)
    .accessibilityLabel(L10n.text("Chart Metric"))
  }

  private func option(_ returns: Bool) -> some View {
    let selected = showsReturn == returns
    return Button { showsReturn = returns } label: {
      Text(returns ? L10n.text("Return") : L10n.text("Portfolio Value"))
        .font(.subheadline.weight(selected ? .semibold : .regular))
        .foregroundStyle(selected ? Color.white : Color.primary)
        .padding(.horizontal, 9).padding(.vertical, 5)
        #if os(iOS)
        .frame(minHeight: 44)
        #endif
        .background(selected ? WorkbenchStyle.accent : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

package struct ChartPeriodControl<Trigger: View>: View {
  let title: String
  let periods: [ReportPeriod]
  @Binding var period: ReportPeriod
  let dates: ClosedRange<Date>
  let applyDates: (ClosedRange<Date>) -> Void
  private let openReportSettings: (() -> Void)?
  private let label: (ReportPeriod) -> Trigger
  @State private var editingDates = false
  #if os(macOS)
  @State private var showingChoices = false
  #endif

  package init(
    title: String = L10n.text("Reporting period"),
    periods: [ReportPeriod] = ReportPeriod.reportingChoices,
    period: Binding<ReportPeriod>, dates: ClosedRange<Date>,
    applyDates: @escaping (ClosedRange<Date>) -> Void,
    openReportSettings: (() -> Void)? = nil,
    @ViewBuilder label: @escaping (ReportPeriod) -> Trigger
  ) {
    self.title = title
    self.periods = periods
    _period = period
    self.dates = dates
    self.applyDates = applyDates
    self.openReportSettings = openReportSettings
    self.label = label
  }

  package var body: some View {
    trigger
      .help(period == .custom ? rangeLabel : title)
      .accessibilityLabel(title)
      .accessibilityValue(period == .custom ? rangeLabel : period.title)
      .sheet(isPresented: $editingDates) {
        ChartDateRangeEditor(dates: dates) { range in
          applyDates(range)
          if period != .custom { period = .custom }
        }
      }
  }

  @ViewBuilder private var trigger: some View {
    #if os(macOS)
    Button { showingChoices.toggle() } label: { label(period) }
      .buttonStyle(.plain)
      .fixedSize()
      .popover(isPresented: $showingChoices, arrowEdge: .bottom) {
        VStack(alignment: .leading, spacing: 5) {
          ForEach(periods) { choice in
            if choice == .custom { Divider() }
            Button { choose(choice) } label: {
              HStack(spacing: 8) {
                Image(systemName: "checkmark").foregroundStyle(WorkbenchStyle.teal)
                  .opacity(choice == period ? 1 : 0).accessibilityHidden(true)
                Text(choice.title)
                Spacer(minLength: 4)
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityAddTraits(choice == period ? .isSelected : [])
          }
          if let openReportSettings {
            Divider()
            Button(L10n.text("Report settings")) {
              showingChoices = false
              openReportSettings()
            }.buttonStyle(.borderless)
          }
        }.padding(12).frame(minWidth: 166)
      }
    #else
    Menu {
      ForEach(periods) { choice in
        if choice == .custom { Divider() }
        Button { choose(choice) } label: {
          if choice == period { Label(choice.title, systemImage: "checkmark") }
          else { Text(choice.title) }
        }
      }
      if let openReportSettings {
        Divider()
        Button(action: openReportSettings) {
          Label(L10n.text("Report settings"), systemImage: "gearshape")
        }
      }
    } label: { label(period) }
    #endif
  }

  private func choose(_ choice: ReportPeriod) {
    #if os(macOS)
    showingChoices = false
    #endif
    if choice == .custom {
      editingDates = true
    } else {
      period = choice
    }
  }

  private var rangeLabel: String {
    let from = WorkbenchFormat.dayLabel(WorkbenchFormat.iso(dates.lowerBound))
    let to = WorkbenchFormat.dayLabel(WorkbenchFormat.iso(dates.upperBound))
    return "\(period.title): \(from) – \(to)"
  }
}

extension ChartPeriodControl where Trigger == ChartControlLabel {
  package init(
    title: String = L10n.text("Reporting period"),
    periods: [ReportPeriod] = ReportPeriod.reportingChoices,
    period: Binding<ReportPeriod>, dates: ClosedRange<Date>, fillsWidth: Bool = false,
    applyDates: @escaping (ClosedRange<Date>) -> Void
  ) {
    self.init(title: title, periods: periods, period: period, dates: dates, applyDates: applyDates) {
      ChartControlLabel($0.shortTitle, symbol: "calendar", menu: true, fillsWidth: fillsWidth)
    }
  }
}

package struct ChartDateRangeEditor: View {
  @Environment(\.dismiss) private var dismiss
  @State private var start: Date
  @State private var end: Date
  private let title: String
  private let applyTitle: String
  private let apply: (ClosedRange<Date>) -> Void

  package init(
    dates: ClosedRange<Date>, title: String = ReportPeriod.custom.title,
    applyTitle: String = L10n.text("Done"), apply: @escaping (ClosedRange<Date>) -> Void
  ) {
    _start = State(initialValue: WorkbenchFormat.calendar.startOfDay(for: dates.lowerBound))
    _end = State(initialValue: WorkbenchFormat.calendar.startOfDay(for: dates.upperBound))
    self.title = title
    self.applyTitle = applyTitle
    self.apply = apply
  }

  package var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title).font(.title2.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
        #if os(iOS)
        .padding(.horizontal, 18).padding(.vertical, 8)
        #else
        .padding(18)
        #endif
      Form {
        DatePicker(L10n.text("From"), selection: $start, displayedComponents: .date)
          .accessibilityIdentifier("chart.period.from")
        DatePicker(L10n.text("To"), selection: $end, displayedComponents: .date)
          .accessibilityIdentifier("chart.period.to")
        if start > end {
          Label(L10n.text("The start date must be on or before the end date."),
                systemImage: "exclamationmark.circle")
            .foregroundStyle(WorkbenchStyle.negative)
        }
      }
      .formStyle(.grouped)
      #if os(macOS)
      .frame(width: 360, height: 145)
      #endif
      HStack(spacing: 12) {
        let cancel = Button(L10n.text("Cancel"), role: .cancel) { dismiss() }
          .keyboardShortcut(.cancelAction)
        let confirm = Button(applyTitle) {
          guard start <= end else { return }
          apply(start...end)
          dismiss()
        }
        .keyboardShortcut(.defaultAction)
        .disabled(start > end)
        .accessibilityIdentifier("chart.period.apply")

        #if os(iOS)
        cancel.buttonStyle(DialogActionButtonStyle())
        Spacer(minLength: 0)
        confirm.buttonStyle(DialogActionButtonStyle())
        #else
        Spacer(minLength: 0)
        cancel.buttonStyle(.bordered)
        confirm.buttonStyle(.borderedProminent).tint(WorkbenchStyle.accent)
        #endif
      }
      #if os(iOS)
      .padding(.horizontal, 18).padding(.vertical, 8)
      #else
      .padding(18)
      #endif
    }
    .tint(WorkbenchStyle.teal)
  }
}

/// Keep one chart's date window independent from the report valuation date.
package struct QuoteChartWindow {
  package var period: ReportPeriod
  package var customDates: ClosedRange<Date>

  package init(period: ReportPeriod, ending end: Date) {
    self.period = period
    customDates = (period.startDate(ending: end) ?? ReportPeriod.year.startDate(ending: end) ?? end)...end
  }

  package func range(ending end: Date?) -> ClosedRange<Date>? {
    if period == .custom { return customDates }
    guard let end else { return nil }
    let start = period == .yearToDate
      ? WorkbenchFormat.calendar.dateInterval(of: .year, for: end)?.start
      : period.startDate(ending: end)
    return start.map { $0...end }
  }
}
