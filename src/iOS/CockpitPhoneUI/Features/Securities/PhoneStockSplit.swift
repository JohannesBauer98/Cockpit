import AppContracts
import AppPresentation
import PortfolioCore
import SwiftUI

struct PhoneStockSplit: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  @State private var input = Input()
  @State private var candidate: Candidate?
  @State private var applying = false
  let securityID: String
  let close: () -> Void

  private struct Input: Equatable, Sendable {
    var date = Date()
    var newShares = ""
    var oldShares = ""
    var transactions = true
    var quotes = true
  }

  private struct Candidate {
    let preview: StockSplitPreview
    let stamp: DocumentStamp
    let input: Input
  }

  var body: some View {
    FinancialContent(minHeight: 110) {
      PhoneCard {
        DatePicker(L10n.text("Valuation date"), selection: $input.date, displayedComponents: .date).phoneControlRow()
        PhoneField(label: L10n.text("New number of shares"), value: $input.newShares,
          decimal: true, showsKeyboardDone: true).padding(13)
        PhoneField(label: L10n.text("Old number of shares"), value: $input.oldShares,
          decimal: true, showsKeyboardDone: true).padding(13)
        Toggle(L10n.text("Adjust share quantities in earlier transactions"), isOn: $input.transactions).phoneControlRow()
        Toggle(L10n.text("Adjust historical quotes"), isOn: $input.quotes).phoneControlRow()
        Text(L10n.text("Select only data that still reflects the pre-split share count."))
          .font(.caption).foregroundStyle(.secondary).padding([.horizontal, .bottom], 13)
      }
      PhoneAction(title: L10n.text("Check impact"), symbol: "magnifyingglass", prominent: false, action: check)
        .disabled(input.newShares.isEmpty || input.oldShares.isEmpty)
      if let candidate, candidate.input == input, candidate.stamp == model.stamp {
        PhoneCard {
          PhoneRow(title: L10n.text("Transactions to adjust: %@ · Historical quotes to adjust: %@",
            String(candidate.preview.changedTransactions), String(candidate.preview.changedPrices)),
            symbol: "list.bullet.rectangle")
        }
        PhoneAction(title: L10n.text("Apply split"), symbol: "arrow.triangle.branch") { applying = true }
          .confirmationDialog(L10n.text("Record stock split"), isPresented: $applying, titleVisibility: .visible) {
            Button(L10n.text("Apply split")) { Task { await apply(candidate) } }
          }
      }
    }
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      .onChange(of: input) { candidate = nil }
      .onChange(of: model.stamp) { candidate = nil; applying = false }
      .onChange(of: hidden) { if hidden { applying = false } }
  }

  private func check() {
    candidate = nil
    guard !hidden else { return }
    do {
      let new = try WorkbenchFormat.localizedDecimal(input.newShares, label: L10n.text("New number of shares"))
      let old = try WorkbenchFormat.localizedDecimal(input.oldShares, label: L10n.text("Old number of shares"))
      let preview = try previewStockSplit(model.document, securityId: securityID, exDate: WorkbenchFormat.iso(input.date),
        newShares: new, oldShares: old, changeTransactions: input.transactions, changeHistoricalQuotes: input.quotes)
      candidate = Candidate(preview: preview, stamp: model.stamp, input: input)
    } catch { model.error = error.localizedDescription }
  }

  private func apply(_ candidate: Candidate) async {
    guard !hidden, input == candidate.input, model.session.requireCurrentDocument(candidate.stamp) else { return }
    if await model.session.saveDocumentInBackground(candidate.preview.document,
      description: "Aktiensplit erfasst", expected: candidate.stamp) { close() }
  }
}
