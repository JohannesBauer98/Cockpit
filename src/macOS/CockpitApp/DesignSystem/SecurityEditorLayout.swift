import AppContracts
import AppPresentation
import MarketDataState
import PortfolioCore
import SwiftUI

enum SecurityEditorSection: Hashable {
  case identity, sources, historicalURL, table, historicalPaths, historicalJSON
  case latest, latestJSON, details, attributes

  static func target(for field: SecurityQuoteDraft.Field) -> Self {
    switch field {
    case .ticker, .currency, .isin: .identity
    case .schemeCode, .assetClass, .dataset: .sources
    case .historicalURL: .historicalURL
    case .tableColumns: .table
    case .historicalPaths: .historicalPaths
    case .historicalOptions: .historicalJSON
    case .latestURL, .latestPaths: .latest
    case .latestOptions: .latestJSON
    }
  }
}

struct SecurityEditorReveal: Equatable {
  let section: SecurityEditorSection
  // A second Save should reveal the same invalid field after scrolling away.
  let id = UUID()

  static func apply(
    _ draft: SecurityQuoteDraft, to row: inout Security, original: Security?,
    onFailure: (Self) -> Void
  ) throws {
    var target = SecurityEditorSection.sources
    do {
      try draft.apply(to: &row, original: original) { target = .target(for: $0) }
    } catch {
      onFailure(Self(section: target))
      throw error
    }
  }
}

struct SecurityEditorLayout<Content: View>: View {
  let title: String
  let subtitle: String?
  let error: String?
  let reveal: SecurityEditorReveal?
  let cancel: () -> Void
  let submit: () -> Void
  @ViewBuilder var content: () -> Content

  @Environment(\.hidesFinancialValues) private var hidesFinancialValues
  @State private var contentHeight: CGFloat = 300

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: "chart.line.uptrend.xyaxis")
          .font(.title.weight(.medium))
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
        ScrollViewReader { proxy in
          ScrollView {
            content()
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, 20).padding(.vertical, 16)
              .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
          }
          .textFieldStyle(.roundedBorder)
          .frame(height: min(max(contentHeight, 160), 440))
          .onChange(of: reveal) { _, request in
            guard let request else { return }
            // Let the disclosure and its newly selected controls lay out first.
            Task { @MainActor in
              await Task.yield()
              proxy.scrollTo(request.section, anchor: .top)
            }
          }
        }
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
          .cockpitProminentButtonStyle()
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
