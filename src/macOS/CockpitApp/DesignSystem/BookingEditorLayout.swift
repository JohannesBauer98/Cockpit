import AppContracts
import AppInterface
import SwiftUI

struct BookingField<Content: View>: View {
  let title: String
  var validation: String? = nil
  @ViewBuilder var content: () -> Content
  init(_ title: String, validation: String? = nil, @ViewBuilder content: @escaping () -> Content) {
    self.title = title
    self.validation = validation
    self.content = content
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.subheadline.weight(.medium))
      content().labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
      if let validation {
        Text(validation).font(.caption).foregroundStyle(WorkbenchStyle.negative)
      }
    }
  }
}

struct BookingCard<Content: View>: View {
  let title: String
  @ViewBuilder var content: () -> Content
  init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
    self.title = title
    self.content = content
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(title).font(.headline).accessibilityAddTraits(.isHeader)
      content()
    }
    .padding(18).frame(maxWidth: .infinity, alignment: .topLeading)
    .background(WorkbenchStyle.background, in: RoundedRectangle(cornerRadius: 14))
  }
}

struct BookingEditorLayout<Content: View>: View {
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
  var contentHeight: CGFloat = 570
  var width: CGFloat = 900
  @ViewBuilder var content: () -> Content
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var measuredContentHeight: CGFloat? = nil

  var body: some View {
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
          content().padding(.horizontal, 24).padding(.bottom, 18)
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
        Spacer()
        Button(L10n.text("Cancel"), role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
        if let submitAndNew {
          Button(L10n.text("Save & New"), action: submitAndNew)
            .disabled(validation != nil || hidesFinancialValues)
        }
        Button(actionTitle, action: submit).keyboardShortcut(.defaultAction)
          .cockpitProminentButtonStyle().tint(WorkbenchStyle.accent)
          .disabled(validation != nil || hidesFinancialValues)
      }.controlSize(.regular).padding(20)
    }
    .frame(width: width)
    .background(WorkbenchStyle.panel)
  }
}
