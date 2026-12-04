import AppContracts
import SwiftUI

/// Actions for visible selected rows belong next to the table, below its filters.
package struct SelectionActionBar<Actions: View>: View {
  private let count: Int
  private let clear: () -> Void
  private let actions: Actions

  package init(
    count: Int, clear: @escaping () -> Void, @ViewBuilder actions: () -> Actions
  ) {
    self.count = count
    self.clear = clear
    self.actions = actions()
  }

  package var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 10) {
        summary.fixedSize()
        Spacer(minLength: 6)
        commands.fixedSize(horizontal: true, vertical: false)
      }
      VStack(alignment: .leading, spacing: 6) {
        summary
        commands
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.horizontal, 10).padding(.vertical, 5)
    .cockpitGlass(in: RoundedRectangle(cornerRadius: 12), fallback: WorkbenchStyle.teal.opacity(0.09))
    .accessibilityElement(children: .contain)
  }

  private var summary: some View {
    Label(
      L10n.text("%@ selected", count.formatted(.number.locale(AppLanguage.current.locale))),
      systemImage: "checkmark.circle"
    )
    .font(.subheadline.weight(.semibold))
    .foregroundStyle(WorkbenchStyle.teal)
    .accessibilityIdentifier("table.selection.count")
  }

  private var commands: some View {
    HStack(spacing: 6) {
      actions
      Button(action: clear) {
        Image(systemName: "xmark").font(.caption.weight(.semibold))
          .frame(width: 28, height: 26)
          .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 6))
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .foregroundStyle(.secondary)
      .help(L10n.text("Clear selection"))
      .accessibilityLabel(L10n.text("Clear selection"))
      .accessibilityIdentifier("table.selection.clear")
    }
  }
}
