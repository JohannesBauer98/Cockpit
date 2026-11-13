import AppContracts
import DesignSystem
import Foundation
import SwiftUI

/// A single-line trigger shared by the journal's menus and popovers.
struct BookingFilterLabel: View {
  let title: String
  var symbol: String? = nil
  var active = false

  var body: some View {
    HStack(spacing: 7) {
      if let symbol {
        Image(systemName: symbol).foregroundStyle(WorkbenchStyle.teal)
          .accessibilityHidden(true)
      }
      Text(title).lineLimit(1).truncationMode(.tail)
      Spacer(minLength: 0)
      Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary).accessibilityHidden(true)
    }
    .padding(.horizontal, 9)
    .frame(height: 30)
    .background(
      active ? WorkbenchStyle.accent.opacity(0.12) : WorkbenchStyle.panel,
      in: RoundedRectangle(cornerRadius: 6))
    .overlay {
      RoundedRectangle(cornerRadius: 6)
        .strokeBorder(active ? WorkbenchStyle.accent.opacity(0.25) : WorkbenchStyle.panelBorder)
    }
    .contentShape(Rectangle())
  }
}

struct BookingPeriodFilter: View {
  @Binding var range: ClosedRange<Date>?
  @State private var draft: ClosedRange<Date>?

  private var title: String {
    guard let range else { return L10n.text("Entire period") }
    let start = WorkbenchFormat.dayLabel(WorkbenchFormat.iso(range.lowerBound))
    let end = WorkbenchFormat.dayLabel(WorkbenchFormat.iso(range.upperBound))
    return "\(start) – \(end)"
  }

  var body: some View {
    HStack(spacing: 4) {
      Button {
        let calendar = WorkbenchFormat.calendar
        let today = calendar.startOfDay(for: Date())
        let start = calendar.date(byAdding: .year, value: -1, to: today) ?? today
        draft = range ?? (start...today)
      } label: {
        BookingFilterLabel(title: title, symbol: "calendar", active: range != nil)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(L10n.text("Period"))
      .accessibilityValue(title)
      .accessibilityIdentifier("journal.period")
      .help(title)
      .popover(isPresented: Binding(
        get: { draft != nil }, set: { if !$0 { draft = nil } }
      ), arrowEdge: .bottom) {
        if let draft {
          BookingPeriodPopover(initialRange: draft, cancel: { self.draft = nil }) {
            range = $0
            self.draft = nil
          }
        }
      }
      if range != nil {
        Button {
          range = nil
        } label: {
          Image(systemName: "xmark")
            .font(.caption.weight(.semibold))
            .frame(width: 26, height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
        .help(L10n.text("Clear date filter"))
        .accessibilityLabel(L10n.text("Clear date filter"))
      }
    }
  }
}

private struct BookingPeriodPopover: View {
  @State private var from: Date
  @State private var until: Date
  let cancel: () -> Void
  let apply: (ClosedRange<Date>) -> Void

  init(initialRange: ClosedRange<Date>, cancel: @escaping () -> Void,
       apply: @escaping (ClosedRange<Date>) -> Void) {
    _from = State(initialValue: initialRange.lowerBound)
    _until = State(initialValue: initialRange.upperBound)
    self.cancel = cancel
    self.apply = apply
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(L10n.text("Custom period")).font(.headline).accessibilityAddTraits(.isHeader)
      DatePicker(L10n.text("From"), selection: $from, in: ...until, displayedComponents: .date)
      DatePicker(L10n.text("To"), selection: $until, in: from..., displayedComponents: .date)
      Divider()
      HStack {
        Spacer()
        Button(L10n.text("Cancel"), action: cancel).keyboardShortcut(.cancelAction)
        Button(L10n.text("Apply date filter")) { apply(from...until) }
          .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
      }
    }
    .padding(14).frame(width: 300)
    .tint(WorkbenchStyle.accent)
  }
}
