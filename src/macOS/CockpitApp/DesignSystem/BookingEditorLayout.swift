import AppContracts
import AppInterface
import SwiftUI

package struct BookingField<Content: View>: View {
  let title: String
  var validation: String? = nil
  @ViewBuilder var content: () -> Content
  package init(_ title: String, validation: String? = nil, @ViewBuilder content: @escaping () -> Content) {
    self.title = title
    self.validation = validation
    self.content = content
  }
  package var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.subheadline.weight(.medium))
      content().labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
      if let validation {
        Text(validation).font(.caption).foregroundStyle(WorkbenchStyle.negative)
      }
    }
  }
}

package struct BookingCard<Content: View>: View {
  let title: String
  private let fillsHeight: Bool
  private let background: Color
  @ViewBuilder var content: () -> Content
  package init(_ title: String, fillsHeight: Bool = false, background: Color = WorkbenchStyle.background,
    @ViewBuilder content: @escaping () -> Content
  ) {
    self.title = title
    self.fillsHeight = fillsHeight
    self.background = background
    self.content = content
  }
  package var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(title).font(.headline).accessibilityAddTraits(.isHeader)
      content()
    }
    .padding(18)
    .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
    .background(background, in: RoundedRectangle(cornerRadius: 14))
  }
}

package struct BookingEditorLayout<Content: View>: View {
  let title: String
  var subtitle: String? = nil
  var symbol = "receipt"
  let validation: String?
  let error: String?
  let actionTitle: String
  let cancel: () -> Void
  let submit: () -> Void
  let submitAndNew: (() -> Void)?
  var showsValidationSuccess = true
  var usesSolidPrimaryAction = false
  var contentHeight: CGFloat = 570
  var width: CGFloat = 900
  private let removal: (confirmation: String, action: () -> Void)?
  private let footerLeading: AnyView?
  @ViewBuilder var content: () -> Content
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var measuredContentHeight: CGFloat? = nil
  @State private var confirmingRemoval = false

  package init(
    title: String, subtitle: String? = nil, symbol: String = "receipt",
    validation: String?, error: String?, actionTitle: String,
    cancel: @escaping () -> Void, submit: @escaping () -> Void, submitAndNew: (() -> Void)?,
    showsValidationSuccess: Bool = true, usesSolidPrimaryAction: Bool = false,
    contentHeight: CGFloat = 570, width: CGFloat = 900,
    removal: (confirmation: String, action: () -> Void)? = nil,
    footerLeading: AnyView? = nil,
    @ViewBuilder content: @escaping () -> Content
  ) {
    self.title = title
    self.subtitle = subtitle
    self.symbol = symbol
    self.validation = validation
    self.error = error
    self.actionTitle = actionTitle
    self.cancel = cancel
    self.submit = submit
    self.submitAndNew = submitAndNew
    self.showsValidationSuccess = showsValidationSuccess
    self.usesSolidPrimaryAction = usesSolidPrimaryAction
    self.contentHeight = contentHeight
    self.width = width
    self.removal = removal
    self.footerLeading = footerLeading
    self.content = content
  }

  package var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 16) {
        Image(systemName: symbol).font(.system(size: 28, weight: .medium))
          .foregroundStyle(WorkbenchStyle.teal).frame(width: 60, height: 60)
          .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 5) {
          Text(title).font(.title.weight(.semibold)).accessibilityAddTraits(.isHeader)
          if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
        }
        Spacer()
      }.padding(18)
      if hidesFinancialValues {
        FinancialPrivacyNotice(minHeight: 220)
      } else {
        ScrollView {
          content().disabled(confirmingRemoval).padding(.horizontal, 24).padding(.bottom, 18)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
              measuredContentHeight = $0
            }
        }
        .textFieldStyle(.roundedBorder).controlSize(.regular)
        .frame(height: min(measuredContentHeight ?? contentHeight, contentHeight))
        if let message = error ?? validation {
          Label(message, systemImage: error == nil ? "info.circle" : "exclamationmark.circle")
            .font(.subheadline).foregroundStyle(error == nil ? .secondary : WorkbenchStyle.negative)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(
              .bottom, 12)
        } else if showsValidationSuccess {
          Label(L10n.text("All required fields completed"), systemImage: "checkmark.circle.fill")
            .font(.subheadline).foregroundStyle(WorkbenchStyle.teal)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(
              .bottom, 12)
        }
      }
      Divider()
      HStack(spacing: 12) {
        if confirmingRemoval, let removal {
          Text(removal.confirmation).fontWeight(.semibold)
          Spacer()
          Button(L10n.text("Cancel"), role: .cancel) { confirmingRemoval = false }
            .keyboardShortcut(.cancelAction)
          Button(L10n.text("Remove"), role: .destructive) {
            confirmingRemoval = false
            removal.action()
          }.disabled(hidesFinancialValues)
        } else {
          if removal != nil {
            Button(L10n.text("Remove…"), role: .destructive) { confirmingRemoval = true }
              .disabled(hidesFinancialValues)
          }
          if !hidesFinancialValues { footerLeading }
          Spacer()
          Button(L10n.text("Cancel"), role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
          if let submitAndNew {
            Button(L10n.text("Save & New"), action: submitAndNew)
              .disabled(validation != nil || hidesFinancialValues)
          }
          Group {
            if usesSolidPrimaryAction {
              Button(actionTitle, action: submit).buttonStyle(WorkbenchSolidActionStyle())
            } else {
              Button(actionTitle, action: submit).cockpitProminentButtonStyle().tint(WorkbenchStyle.accent)
            }
          }
          .keyboardShortcut(.defaultAction)
          .disabled(validation != nil || hidesFinancialValues)
        }
      }.controlSize(.regular).padding(20)
    }
    .frame(width: width)
    .background(WorkbenchStyle.panel)
    .onChange(of: hidesFinancialValues) { _, hidden in
      if hidden { confirmingRemoval = false }
    }
  }
}


package struct WorkbenchSolidActionStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled

  package init() {}

  package func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(Color.white)
      .padding(.horizontal, 11).padding(.vertical, 6)
      .background(WorkbenchStyle.accent.opacity(configuration.isPressed ? 0.78 : 1),
        in: RoundedRectangle(cornerRadius: 6))
      .opacity(enabled ? 1 : 0.48)
  }
}
