import AppContracts
import Foundation
import SwiftUI

/// A content-sized account form; persistence and validation stay in EntityEditor.
struct AccountEditorForm: View {
  @Binding var name: String
  @Binding var currency: String
  @Binding var note: String
  @Binding var retired: Bool
  let isEditing: Bool
  let currencies: [String]
  let currencyLocked: Bool
  let error: String?
  let cancel: () -> Void
  let submit: () -> Void
  let delete: () -> Void

  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @FocusState private var focusedField: Field?
  private enum Field { case name, currency, note }

  private var title: String {
    isEditing ? L10n.text("Edit account") : L10n.text("Add account")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 14) {
        Image(systemName: "building.columns")
          .font(.system(size: 24, weight: .medium))
          .foregroundStyle(WorkbenchStyle.teal)
          .frame(width: 52, height: 52)
          .background(WorkbenchStyle.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 5) {
          Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
          Text(isEditing ? L10n.text("Manage your account details.") : L10n.text("A new account for your portfolio."))
            .font(.subheadline).foregroundStyle(.secondary)
        }
      }
      .padding(28)

      if hidesFinancialValues {
        FinancialPrivacyNotice(minHeight: 160)
      } else {
        fields.padding(.horizontal, 28).padding(.bottom, 24)
      }

      if !hidesFinancialValues, let error {
        Label(error, systemImage: "exclamationmark.circle")
          .font(.subheadline).foregroundStyle(WorkbenchStyle.negative)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 28).padding(.bottom, 20)
      }

      Divider()
      HStack(spacing: 10) {
        if isEditing, !hidesFinancialValues {
          Button(L10n.text("Delete Account …"), role: .destructive, action: delete)
            .buttonStyle(.borderless)
        }
        Spacer()
        Button(L10n.text("Cancel"), role: .cancel, action: cancel)
          .keyboardShortcut(.cancelAction)
        Button(isEditing ? L10n.text("Save Changes") : title, action: submit)
          .cockpitProminentButtonStyle()
          .keyboardShortcut(.defaultAction)
          .disabled(hidesFinancialValues)
      }
      .controlSize(.large)
      .padding(.horizontal, 28).padding(.vertical, 20)
    }
    .frame(width: 520)
    .fixedSize(horizontal: false, vertical: true)
    .background(WorkbenchStyle.panel)
    .tint(WorkbenchStyle.teal)
    .onAppear { if !hidesFinancialValues { focusedField = .name } }
  }

  private var fields: some View {
    VStack(alignment: .leading, spacing: 20) {
      VStack(alignment: .leading, spacing: 8) {
        fieldLabel(L10n.text("Account name"))
        TextField(L10n.text("Account name"), text: $name, prompt: Text(L10n.text("e.g. Savings account")))
          .textFieldStyle(.plain).focused($focusedField, equals: .name)
          .padding(12).background(inputBackground(.name))
      }

      VStack(alignment: .leading, spacing: 8) {
        fieldLabel(L10n.text("Currency"))
        HStack(spacing: 8) {
          // Keep direct code entry available, including imported/custom currencies.
          TextField(L10n.text("Currency"), text: $currency, prompt: Text("EUR"))
            .textFieldStyle(.plain).focused($focusedField, equals: .currency)
            .frame(width: 55)
          if let name = AppLanguage.current.locale.localizedString(forCurrencyCode: currency.uppercased()) {
            Text("– \(name)").foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer(minLength: 0)
          Menu {
            ForEach(currencies, id: \.self) { code in
              Button(currencyTitle(code)) { currency = code }
            }
            Divider()
            Menu(L10n.text("Other currencies")) {
              ForEach(Locale.commonISOCurrencyCodes.filter { !currencies.contains($0) }, id: \.self) { code in
                Button(currencyTitle(code)) { currency = code }
              }
            }
          } label: {
            Label(L10n.text("Choose Currency"), systemImage: "chevron.down")
              .labelStyle(.iconOnly).foregroundStyle(.secondary)
          }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
          .accessibilityLabel(L10n.text("Choose Currency"))
        }
        .padding(12).background(inputBackground(.currency)).disabled(currencyLocked)
        if currencyLocked {
          Text(L10n.text("The account currency is fixed once transactions exist."))
            .font(.subheadline).foregroundStyle(.secondary)
        }
      }

      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 5) {
          fieldLabel(L10n.text("Note"))
          Text(L10n.text("(optional)")).foregroundStyle(.secondary)
        }
        TextField(
          L10n.text("Note"), text: $note,
          prompt: Text(L10n.text("For example, bank or purpose")), axis: .vertical
        )
        .textFieldStyle(.plain).lineLimit(3...4).focused($focusedField, equals: .note)
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(inputBackground(.note))
      }

      Divider()
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          fieldLabel(L10n.text("Account active"))
          Text(L10n.text("Available for new bookings."))
            .font(.subheadline).foregroundStyle(.secondary)
        }
        Spacer()
        Toggle(L10n.text("Account active"), isOn: Binding(get: { !retired }, set: { retired = !$0 }))
          .labelsHidden().toggleStyle(.switch)
          .accessibilityLabel(L10n.text("Account active"))
          .accessibilityHint(L10n.text("Available for new bookings."))
      }
    }
    .font(.body)
  }

  private func fieldLabel(_ text: String) -> some View {
    Text(text).font(.body.weight(.semibold))
  }

  private func inputBackground(_ field: Field) -> some View {
    RoundedRectangle(cornerRadius: 8)
      .fill(WorkbenchStyle.background.opacity(0.35))
      .overlay {
        RoundedRectangle(cornerRadius: 8)
          .strokeBorder(
            focusedField == field ? WorkbenchStyle.teal : WorkbenchStyle.panelBorder,
            lineWidth: focusedField == field ? 2 : 1)
      }
  }

  private func currencyTitle(_ code: String) -> String {
    guard let name = AppLanguage.current.locale.localizedString(forCurrencyCode: code) else { return code }
    return "\(code) – \(name)"
  }
}
