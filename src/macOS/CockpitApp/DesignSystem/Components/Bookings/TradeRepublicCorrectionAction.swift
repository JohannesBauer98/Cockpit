import AppSession
import AppContracts
import AppInterface
import AppKit
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

package struct TradeRepublicCorrectionAction: View {
  @ObservedObject package var model: FeatureModel
  package let accountId: String
  @State private var correction: Correction?
  @State private var isReading = false
  @State private var isSaving = false

  private struct Correction: Identifiable {
    let id = UUID()
    let session: EditorSession
    let preview: TradeRepublicDividendCorrectionPreview
    let filename: String
  }

  package var body: some View {
    Button(L10n.text("Review TR Dividend Correction …"), action: choose)
      .disabled(accountId.isEmpty || isReading)
      .help(L10n.text("Match a reversal or reclassification to an existing dividend."))
      .sheet(item: $correction) { value in
        let original = value.preview.original
        let replacement = value.preview.replacement
        SheetLayout(
          title: replacement == nil
            ? L10n.text("Review Dividend Reversal") : L10n.text("Review Reclassification"),
          subtitle: value.filename, error: model.error,
          actionTitle: replacement == nil
            ? L10n.text("Remove Original Dividend") : L10n.text("Replace Amounts"),
          cancel: { correction = nil },
          submit: { commit(value) }, submitting: isSaving
        ) {
          Section(L10n.text("Existing Transaction")) {
            LabeledContent(L10n.text("Security"), value: value.preview.isin)
            LabeledContent(
              L10n.text("Transaction Date"), value: WorkbenchFormat.dayLabel(original.date))
            if let exDate = original.exDate {
              LabeledContent(
                L10n.text("Ex-date", key: "payment.exDate"), value: WorkbenchFormat.dayLabel(exDate)
              )
            }
            LabeledContent(
              L10n.text("Net Amount"),
              value: WorkbenchFormat.money(original.amount, original.currency))
            breakdown(original.units)
          }
          Section(L10n.text("Correction")) {
            LabeledContent(
              L10n.text("Value Date"), value: WorkbenchFormat.dayLabel(value.preview.bookingDate))
            if let replacement {
              LabeledContent(
                L10n.text("Corrected Net Amount"),
                value: WorkbenchFormat.money(replacement.amount, replacement.currency))
              breakdown(replacement.units)
              Text(L10n.text("The existing dividend keeps its original transaction date."))
            } else {
              Text(
                L10n.text(
                  "The reversal matches the existing dividend amounts. Confirming removes the transaction."
                ))
            }
            Text(
              L10n.text(
                "Compare the match with the original trade confirmation and bank statement."))
          }
        }
        .interactiveDismissDisabled(isSaving)
      }
  }

  private func breakdown(_ units: [TransactionUnit]) -> some View {
    ForEach(Array(units.enumerated()), id: \.offset) { _, unit in
      let title =
        switch unit.type {
        case "GROSS_VALUE": L10n.text("Gross Amount")
        case "TAX": L10n.text("Tax")
        case "FEE": L10n.text("Fee")
        default: unit.type
        }
      let amount = WorkbenchFormat.money(unit.amount, unit.currency)
      if let currency = unit.forexCurrency, let foreign = unit.forexAmount {
        LabeledContent(title, value: amount + " · " + WorkbenchFormat.money(foreign, currency))
      } else {
        LabeledContent(title, value: amount)
      }
    }
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf]
    let session = EditorSession(document: DocumentStamp(model))
    let target = accountId
    let document = model.document
    guard panel.runModal() == .OK, let url = panel.url else { return }

    model.error = nil
    isReading = true
    Task {
      let worker = Task.detached(priority: .userInitiated) {
        try previewTradeRepublicDividendCorrection(
          PDFImportLoader.loadText(url), in: document, accountId: target)
      }
      defer { isReading = false }
      do {
        guard let preview = try await worker.value else {
          model.error = L10n.text(
            "This PDF is an unsupported Trade Republic dividend correction statement.")
          return
        }
        guard session.document == DocumentStamp(model), target == accountId else {
          model.error = L10n.text(
            "The portfolio or reference account has changed. Select the statement again.")
          return
        }
        correction = Correction(session: session, preview: preview, filename: url.lastPathComponent)
      } catch {
        guard session.document == DocumentStamp(model) else { return }
        model.error = error.localizedDescription
      }
    }
  }

  private func commit(_ value: Correction) {
    guard !isSaving else { return }
    guard value.preview.original.ownerId == accountId else {
      model.error = L10n.text("The reference account has changed. Select the statement again.")
      return
    }
    let preview = value.preview
    isSaving = true
    Task {
      defer { isSaving = false }
      guard value.session.isCurrent(in: model) else { return }
      if await model.updateDocumentInBackground("Trade-Republic-Dividende korrigiert", { document in
        document = try applyTradeRepublicDividendCorrection(preview, to: document)
      }) {
        correction = nil
      }
    }
  }

  package init(model: FeatureModel, accountId: String) {
    self.model = model
    self.accountId = accountId
  }
}
