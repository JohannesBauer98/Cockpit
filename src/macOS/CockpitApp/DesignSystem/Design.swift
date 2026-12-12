import AppContracts
import AppInterface
import AppKit
import Foundation
import PortfolioCore
import SwiftUI

struct PageHeadingLayout<Heading: View, Actions: View>: View {
  @ViewBuilder let heading: () -> Heading
  @ViewBuilder let actions: () -> Actions

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 18) {
        heading()
        Spacer(minLength: 12)
        actions()
      }
      VStack(alignment: .leading, spacing: 10) {
        heading()
        actions()
      }
    }
    .accessibilityElement(children: .contain)
  }
}

package struct PageTitle<TitleAccessory: View, Actions: View>: View {
  package let title: String
  package let subtitle: String
  private let titleAccessory: () -> TitleAccessory
  @ViewBuilder package var actions: () -> Actions

  package var body: some View {
    PageHeadingLayout { heading } actions: { actions() }
  }

  package var heading: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 10) {
        Text(title).font(WorkbenchStyle.pageTitleFont)
          .accessibilityAddTraits(.isHeader)
        titleAccessory()
      }
      Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  package init(
    title: String, subtitle: String,
    @ViewBuilder titleAccessory: @escaping () -> TitleAccessory,
    @ViewBuilder actions: @escaping () -> Actions
  ) {
    self.title = title
    self.subtitle = subtitle
    self.titleAccessory = titleAccessory
    self.actions = actions
  }
}

extension PageTitle where TitleAccessory == EmptyView {
  package init(title: String, subtitle: String, @ViewBuilder actions: @escaping () -> Actions) {
    self.init(title: title, subtitle: subtitle, titleAccessory: { EmptyView() }, actions: actions)
  }
}

extension PageTitle where TitleAccessory == EmptyView, Actions == EmptyView {
  package init(_ title: String, _ subtitle: String) {
    self.init(title: title, subtitle: subtitle) { EmptyView() }
  }
}

package struct Panel<Content: View>: View {
  @ViewBuilder package var content: () -> Content

  package var body: some View {
    let shape = RoundedRectangle(cornerRadius: WorkbenchStyle.panelCorner)
    content()
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(WorkbenchStyle.panel, in: shape)
      // Native tables draw a rectangular scroll surface of their own.
      .clipShape(shape)
      .overlay {
        shape.strokeBorder(WorkbenchStyle.panelBorder)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
  }

  package init(@ViewBuilder content: @escaping () -> Content) {
    self.content = content
  }
}

package struct PanelTitle<Trailing: View>: View {
  package let title: String
  package let subtitle: String?
  @ViewBuilder package var trailing: () -> Trailing

  package var body: some View {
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
      Text(title).font(.headline).accessibilityAddTraits(.isHeader)
      if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
    }
  }

  package init(
    title: String, subtitle: String? = nil, @ViewBuilder trailing: @escaping () -> Trailing
  ) {
    self.title = title
    self.subtitle = subtitle
    self.trailing = trailing
  }
}

extension PanelTitle where Trailing == EmptyView {
  package init(_ title: String, _ subtitle: String? = nil) {
    self.init(title: title, subtitle: subtitle) { EmptyView() }
  }
}

package struct MetricCard: View {
  package let title: String
  package let value: String
  package let detail: String
  package let symbol: String
  package var featured = false
  package var detailColor: Color = .secondary
  package var valueColor: Color = .primary
  package var masksValue = true
  package var isLoading = false

  package var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 8) {
        Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        Image(systemName: symbol)
          .font(.body.weight(.semibold))
          .foregroundStyle(WorkbenchStyle.teal)
          .frame(width: 28, height: 28)
          .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
          .accessibilityHidden(true)
      }
      LoadingValueLabel(isLoading: isLoading, width: 116, height: 16,
        loadingLabel: L10n.text("Calculating…")) {
        Group {
          if masksValue { FinancialValue(value) } else { Text(value) }
        }
        .font(.title.weight(.semibold)).monospacedDigit().lineLimit(1)
        .foregroundStyle(valueColor)
        .minimumScaleFactor(0.60)
      }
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
    .accessibilityValue(isLoading ? L10n.text("Calculating…") : "")
  }

  package init(
    title: String, value: String, detail: String, symbol: String, featured: Bool = false,
    detailColor: Color = .secondary, masksValue: Bool = true, isLoading: Bool = false,
    valueColor: Color = .primary
  ) {
    self.title = title
    self.value = value
    self.detail = detail
    self.symbol = symbol
    self.featured = featured
    self.detailColor = detailColor
    self.masksValue = masksValue
    self.isLoading = isLoading
    self.valueColor = valueColor
  }
}

package struct SymbolTile: View {
  package let name: String
  package var code: String? = nil

  package var body: some View {
    let letters = name.split(separator: " ")
    let mark =
      code.flatMap { $0.isEmpty ? nil : String($0.prefix(4)) }
      ?? (letters.count > 1
        ? letters.prefix(2).compactMap(\.first).map(String.init).joined() : String(name.prefix(3)))
    let color = WorkbenchStyle.palette[
      Int(
        name.unicodeScalars.reduce(UInt32(0)) { $0 &+ $1.value }
          % UInt32(WorkbenchStyle.palette.count))]
    Text(mark.uppercased()).font(.caption2.bold())
      .foregroundStyle(.primary)
      .frame(width: 34, height: 34)
      .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
      .accessibilityHidden(true)
  }

  package init(name: String, code: String? = nil) {
    self.name = name
    self.code = code
  }
}

package struct SheetLayout<Content: View>: View {
  package let title: String
  package let subtitle: String?
  package let error: String?
  package let actionTitle: String
  package let cancel: () -> Void
  package let submit: () -> Void
  package var submitting = false
  private let usesForm: Bool
  @ViewBuilder package var content: () -> Content

  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  package var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
        if !hidesFinancialValues, let subtitle {
          Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
      }.padding(WorkbenchStyle.panelInset)
      Divider()
      if hidesFinancialValues {
        FinancialPrivacyNotice(minHeight: 160)
      } else if usesForm {
        Form { content() }
          .formStyle(.grouped)
          .frame(minHeight: 160, idealHeight: 345, maxHeight: 520)
          .disabled(submitting)
      } else {
        VStack(alignment: .leading, spacing: 12) { content() }
          .padding(WorkbenchStyle.panelInset)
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
        Button(actionTitle, action: submit).keyboardShortcut(.defaultAction)
          .cockpitProminentButtonStyle().disabled(submitting || hidesFinancialValues)
      }.padding(14)
    }
    .frame(width: 470)
  }

  package init(
    title: String, subtitle: String? = nil, error: String? = nil, actionTitle: String,
    cancel: @escaping () -> Void, submit: @escaping () -> Void, submitting: Bool = false,
    usesForm: Bool = true,
    @ViewBuilder content: @escaping () -> Content
  ) {
    self.title = title
    self.subtitle = subtitle
    self.error = error
    self.actionTitle = actionTitle
    self.cancel = cancel
    self.submit = submit
    self.submitting = submitting
    self.usesForm = usesForm
    self.content = content
  }
}
