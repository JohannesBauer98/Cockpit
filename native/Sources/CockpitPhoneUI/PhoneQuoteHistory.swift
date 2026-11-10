import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioIO
import SwiftUI

struct PhoneQuoteHistory: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var limit = 40
  let securityID: String
  let push: (PhoneRoute) -> Void
  let importQuotes: () -> Void

  var body: some View {
    if let security = model.security(securityID) {
      PhoneSection(L10n.text("Latest quote")) {
        PhoneCard {
          quoteRow(security.latest, security: security, target: .latest)
        }
      }
      PhoneSection(L10n.text("Historical Quotes")) {
        PhoneAction(title: L10n.text("Enter Historical Quote"), symbol: "plus", prominent: false) {
          push(.quoteEditor(security.id, .history, nil))
        }.accessibilityIdentifier("phone.quotes.add-history")
        let prices = security.prices.sorted { $0.date > $1.date }
        PhoneAction(title: L10n.text("Import quotes"), symbol: "tablecells", prominent: false, action: importQuotes)
          .accessibilityIdentifier("phone.quotes.import")
        PhoneCSVExport(title: L10n.text("Export historical quotes as CSV …"), filename: "Cockpit-Quotes.csv") {
          exportPriceCSV(prices)
        }.disabled(prices.isEmpty)
        if prices.isEmpty {
          PhoneEmpty(title: L10n.text("No historical quotes"), symbol: "chart.line.uptrend.xyaxis")
        } else {
          PhoneCard {
            ForEach(Array(prices.prefix(limit).enumerated()), id: \.offset) { _, price in
              quoteRow(price, security: security, target: .history)
              Divider().padding(.leading, 54)
            }
          }
          if prices.count > limit {
            PhoneAction(title: L10n.text("Show more"), symbol: "ellipsis", prominent: false) { limit += 40 }
          }
        }
      }
    }
  }

  private func quoteRow(_ price: Price?, security: Security, target: PriceEditTarget) -> some View {
    Button { push(.quoteEditor(security.id, target, price?.date)) } label: {
      PhoneRow(title: price.map { WorkbenchFormat.dayLabel($0.date) } ?? L10n.text("Add latest quote"),
        symbol: "calendar", value: price.map { WorkbenchFormat.quote($0.value, security.currency) }, next: true)
    }.buttonStyle(.plain)
  }
}

struct PhoneQuoteEditor: View {
  @EnvironmentObject private var model: PhoneModel
  @Environment(\.hidesFinancialValues) private var hidden
  let security: Security
  let original: Price?
  let target: PriceEditTarget
  let close: () -> Void
  @State private var stamp: DocumentStamp
  @State private var date: Date
  @State private var amount: String
  @State private var action: Confirmation?

  private enum Confirmation {
    case delete
    case replace(Price, previous: Price)
  }

  init(security: Security, original: Price?, target: PriceEditTarget, stamp: DocumentStamp,
       close: @escaping () -> Void) {
    self.security = security
    self.original = original
    self.target = target
    self.close = close
    _stamp = State(initialValue: stamp)
    _date = State(initialValue: WorkbenchFormat.day(original?.date) ?? Date())
    _amount = State(initialValue: original?.value ?? "")
  }

  private var confirming: Binding<Bool> {
    Binding(get: { action != nil }, set: { if !$0 { action = nil } })
  }

  var body: some View {
    FinancialContent(minHeight: 110) {
      PhoneCard {
        PhoneField(label: L10n.text("Quote in %@", security.currency), value: $amount, decimal: true).padding(13)
        DatePicker(L10n.text("Date"), selection: $date, displayedComponents: .date).padding(13)
        if target == .latest, let details = security.latestDetails,
           details.high != nil || details.low != nil || details.volume != nil {
          Text(L10n.text("Changing the quote preserves the daily high, low and volume."))
            .font(.caption).foregroundStyle(.secondary).padding([.horizontal, .bottom], 13)
        }
      }
      PhoneAction(title: L10n.text("Save"), symbol: "checkmark", action: submit)
        .disabled(WorkbenchFormat.trimmed(amount).isEmpty || model.stamp != stamp)
      if original != nil {
        PhoneAction(title: L10n.text("Delete Quote …"), symbol: "trash", prominent: false) { action = .delete }
          .disabled(model.stamp != stamp)
      }
    }
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      .confirmationDialog(actionTitle, isPresented: confirming, titleVisibility: .visible, presenting: action) { action in
        switch action {
        case .delete:
          Button(L10n.text("Delete"), role: .destructive) { save(nil) }
        case .replace(let new, let old):
          Button(L10n.text("Replace Quote"), role: .destructive) { save(new, replacing: old) }
        }
      } message: { action in
        switch action {
        case .delete:
          Text(target == .latest ? L10n.text("The separately stored latest quote will be deleted.")
            : L10n.text("The historical quote for %@ will be deleted.", WorkbenchFormat.dayLabel(original?.date)))
        case .replace(let new, let old):
          if !hidden {
            Text(L10n.text("Replace %2$@ with %3$@ for %1$@.", WorkbenchFormat.dayLabel(old.date),
              WorkbenchFormat.quote(old.value, security.currency), WorkbenchFormat.quote(new.value, security.currency)))
          }
        }
      }
      .onChange(of: hidden) { _, hidden in if hidden { action = nil } }
  }

  private var actionTitle: String {
    switch action {
    case .delete: L10n.text("Delete Quote?")
    case .replace: L10n.text("Replace Existing Historical Quote?")
    case nil: L10n.text("Change Quote")
    }
  }

  private func submit() {
    do { save(try manualPrice(amount: amount, date: date)) }
    catch { model.error = error.localizedDescription }
  }

  private func save(_ price: Price?, replacing confirmed: Price? = nil) {
    guard !hidden, model.session.requireCurrentDocument(stamp) else { return }
    var collision: Price?
    let kind = target == .latest ? "Letzter Kurs" : "Historischer Kurs"
    if model.session.updateDocument("\(kind) \(price == nil ? "gelöscht" : "gespeichert")", statusMessage: nil, { document in
      guard let index = document.securities.firstIndex(where: { $0.id == security.id }) else {
        throw ViewInputError(L10n.text("The security is missing."))
      }
      do {
        try applyManualPrice(price, original: original, target: target, replacing: confirmed,
          originalDetails: security.latestDetails, to: &document.securities[index])
      } catch PriceEditError.dateOccupied(let old) {
        collision = old
        throw PriceEditError.dateOccupied(old)
      }
    }) {
      close()
    } else if let collision, let price {
      model.error = nil
      action = .replace(price, previous: collision)
    }
  }
}
