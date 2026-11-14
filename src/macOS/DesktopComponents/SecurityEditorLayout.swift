import AppContracts
import DesignSystem
import AppPresentation
import SwiftUI

struct SecurityEditorLayout<Content: View>: View {
  let title: String
  let subtitle: String?
  let error: String?
  let cancel: () -> Void
  let submit: () -> Void
  @ViewBuilder var content: () -> Content

  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var contentHeight: CGFloat = 300

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: "chart.line.uptrend.xyaxis")
          .font(.system(size: 20, weight: .medium))
          .foregroundStyle(.white)
          .frame(width: 42, height: 42)
          .background(WorkbenchStyle.accent, in: RoundedRectangle(cornerRadius: 8))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
          if !hidesFinancialValues, let subtitle {
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
          }
        }
      }
      .padding(20)

      Divider()
      if hidesFinancialValues {
        FinancialPrivacyNotice(minHeight: 160)
      } else {
        ScrollView {
          content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .textFieldStyle(.roundedBorder)
        .frame(height: min(max(contentHeight, 160), 440))
        if let error {
          Label(error, systemImage: "exclamationmark.circle")
            .font(.subheadline).foregroundStyle(WorkbenchStyle.negative)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 20).padding(.bottom, 12)
        }
      }

      Divider()
      HStack(spacing: 10) {
        Spacer()
        Button(L10n.text("Cancel"), role: .cancel, action: cancel)
          .keyboardShortcut(.cancelAction)
        Button(L10n.text("Save"), action: submit)
          .buttonStyle(.borderedProminent)
          .keyboardShortcut(.defaultAction)
          .disabled(hidesFinancialValues)
      }
      .padding(.horizontal, 20).padding(.vertical, 14)
    }
    .controlSize(.regular)
    .frame(width: 620)
    .background(WorkbenchStyle.panel)
    .tint(WorkbenchStyle.accent)
  }
}
