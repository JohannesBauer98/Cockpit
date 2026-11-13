import SwiftUI

/// A compact field for a selection or filter in a workbench header.
package struct SelectionFieldLabel: View {
  private let title: String
  private let symbol: String?
  private let active: Bool

  package init(title: String, symbol: String? = nil, active: Bool = false) {
    self.title = title
    self.symbol = symbol
    self.active = active
  }

  package var body: some View {
    HStack(spacing: 7) {
      if let symbol {
        Image(systemName: symbol).foregroundStyle(WorkbenchStyle.teal).accessibilityHidden(true)
      }
      Text(title).lineLimit(1)
      Spacer(minLength: 0)
      Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary).accessibilityHidden(true)
    }
    .padding(.horizontal, 9)
    .frame(height: 30)
    .background(active ? WorkbenchStyle.accent.opacity(0.12) : WorkbenchStyle.panel,
      in: RoundedRectangle(cornerRadius: 6))
    .overlay {
      RoundedRectangle(cornerRadius: 6)
        .strokeBorder(active ? WorkbenchStyle.accent.opacity(0.25) : WorkbenchStyle.panelBorder)
        .allowsHitTesting(false)
    }
    .contentShape(Rectangle())
  }
}

package struct SelectionPopover<Search: View, Filters: View, Rows: View, Footer: View>: View {
  private let title: String
  private let width: CGFloat
  private let listHeight: CGFloat
  private let emptyMessage: String?
  private let search: Search
  private let filters: Filters
  private let rows: Rows
  private let footer: Footer

  package init(
    title: String, width: CGFloat = 460, listHeight: CGFloat = 300, emptyMessage: String? = nil,
    @ViewBuilder search: () -> Search, @ViewBuilder filters: () -> Filters,
    @ViewBuilder rows: () -> Rows, @ViewBuilder footer: () -> Footer
  ) {
    self.title = title
    self.width = width
    self.listHeight = listHeight
    self.emptyMessage = emptyMessage
    self.search = search()
    self.filters = filters()
    self.rows = rows()
    self.footer = footer()
  }

  package var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.headline).accessibilityAddTraits(.isHeader)
      search.textFieldStyle(.roundedBorder).controlSize(.large)
      filters
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 4) {
          if let emptyMessage {
            Label(emptyMessage, systemImage: "magnifyingglass")
              .font(.subheadline).foregroundStyle(.secondary)
              .multilineTextAlignment(.center)
              .frame(maxWidth: .infinity, minHeight: 70).padding(8)
          } else {
            rows
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.frame(height: listHeight)
      footer
    }
    .padding(14).frame(width: width)
    .background(WorkbenchStyle.panel)
    .tint(WorkbenchStyle.accent)
  }
}

package struct SelectionGroupHeading: View {
  private let title: String

  package init(_ title: String) { self.title = title }

  package var body: some View {
    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
      .padding(.horizontal, 8).padding(.top, 6)
      .accessibilityAddTraits(.isHeader)
  }
}

/// Use the same row for an immediate single choice and an explicit multi-selection.
package struct SelectionOptionRow<Trailing: View>: View {
  private let title: String
  private let detail: String
  private let symbol: String
  private let selected: Bool
  private let multiple: Bool
  private let action: () -> Void
  private let trailing: Trailing

  package init(
    title: String, detail: String, symbol: String, selected: Bool, multiple: Bool = false,
    action: @escaping () -> Void, @ViewBuilder trailing: () -> Trailing
  ) {
    self.title = title
    self.detail = detail
    self.symbol = symbol
    self.selected = selected
    self.multiple = multiple
    self.action = action
    self.trailing = trailing()
  }

  package var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: symbol)
          .foregroundStyle(WorkbenchStyle.teal).frame(width: 30, height: 30)
          .background(WorkbenchStyle.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text(title).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
          Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        Spacer(minLength: 4)
        trailing
        Image(systemName: multiple ? (selected ? "checkmark.square.fill" : "square") : "checkmark")
          .foregroundStyle(selected ? WorkbenchStyle.teal : Color.secondary)
          .opacity(selected || multiple ? 1 : 0)
          .frame(width: 18).accessibilityHidden(true)
      }
      .padding(8)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(WorkbenchStyle.teal.opacity(selected ? 0.12 : 0),
        in: RoundedRectangle(cornerRadius: 8))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .help(title)
  }
}
