import AppCharts
import AppContracts
import AppPresentation
import PortfolioCore
import PortfolioIO
import SwiftUI

struct PhoneQuoteHistory: View {
  @EnvironmentObject private var model: PhoneModel
  @State private var limit = 40
  @State private var sortByPrice = false
  @State private var ascending = false
  @Environment(\.hidesFinancialValues) private var hidden
  let securityID: String
  let push: (PhoneRoute) -> Void

  var body: some View {
    if let security = model.security(securityID) {
      PhoneSection(L10n.text("Latest quote")) {
        PhoneCard {
          quoteRow(security.latest, security: security, target: .latest)
          if let latest = security.latest {
            if let details = security.latestDetails {
              if let high = details.high {
                PhoneRow(title: L10n.text("Daily high"), value: WorkbenchFormat.quote(high, security.currency))
              }
              if let low = details.low {
                PhoneRow(title: L10n.text("Daily low"), value: WorkbenchFormat.quote(low, security.currency))
              }
              if let volume = details.volume {
                PhoneRow(title: L10n.text("Volume"), value: WorkbenchFormat.number(volume))
              }
            }
            if security.prices.contains(where: { $0.date == latest.date }) {
              Text(L10n.text("A historical quote is also saved for this date."))
                .font(.caption).foregroundStyle(.secondary).padding(13)
            }
          }
        }
      }
      PhoneSection(L10n.text("Historical Quotes")) {
        PhoneAction(title: L10n.text("Enter Historical Quote"), symbol: "plus", prominent: false) {
          push(.quoteEditor(security.id, .history, nil))
        }.accessibilityIdentifier("phone.quotes.add-history")
        let dateOrder = TableColumnSort<Price>.text("date", { $0.date })
        let column = sortByPrice && !hidden ? TableColumnSort<Price>.decimal("quote", { $0.value }) : dateOrder
        let prices = sortedTableRows(security.prices,
          using: [ascending ? column : column.reversedOrder, dateOrder.reversedOrder], hidingFinancialValues: hidden)
        if !hidden {
          PhoneCSVExport(title: L10n.text("Export historical quotes as CSV …"), filename: "Cockpit-Quotes.csv") {
            exportPriceCSV(security.prices)
          }.disabled(prices.isEmpty)
        }
        if prices.isEmpty {
          PhoneEmpty(title: L10n.text("No historical quotes"), symbol: "chart.line.uptrend.xyaxis")
        } else {
          PhoneCard {
            if !hidden {
              Picker(L10n.text("Sort by"), selection: $sortByPrice) {
                Text(L10n.text("Date")).tag(false)
                Text(L10n.text("Quote")).tag(true)
              }.phoneControlRow()
              Toggle(L10n.text("Ascending"), isOn: $ascending).phoneControlRow()
            }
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
  @State private var saving = false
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
        PhoneField(label: L10n.text("Quote in %@", security.currency), value: $amount, decimal: true,
          showsKeyboardDone: true).padding(13)
        DatePicker(L10n.text("Date"), selection: $date, displayedComponents: .date).phoneControlRow()
        if target == .latest, let details = security.latestDetails,
           details.high != nil || details.low != nil || details.volume != nil {
          Text(L10n.text("Changing the quote preserves the daily high, low and volume."))
            .font(.caption).foregroundStyle(.secondary).padding([.horizontal, .bottom], 13)
        }
      }
      PhoneAction(title: L10n.text("Save"), symbol: "checkmark", action: { Task { await submit() } })
        .disabled(WorkbenchFormat.trimmed(amount).isEmpty || model.stamp != stamp)
      if original != nil {
        PhoneAction(title: L10n.text("Delete Quote …"), symbol: "trash", prominent: false) { action = .delete }
          .disabled(model.stamp != stamp).accessibilityIdentifier("phone.quotes.delete")
      }
    }
    .disabled(saving)
    PhoneAction(title: L10n.text("Cancel"), symbol: "xmark", prominent: false, action: close)
      .confirmationDialog(actionTitle, isPresented: confirming, titleVisibility: .visible, presenting: action) { action in
        switch action {
        case .delete:
          Button(L10n.text("Delete"), role: .destructive) { Task { await save(nil) } }
        case .replace(let new, let old):
          Button(L10n.text("Replace Quote"), role: .destructive) { Task { await save(new, replacing: old) } }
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
      .disabled(saving)
      .onChange(of: hidden) { _, hidden in if hidden { action = nil } }
  }

  private var actionTitle: String {
    switch action {
    case .delete: L10n.text("Delete Quote?")
    case .replace: L10n.text("Replace Existing Historical Quote?")
    case nil: L10n.text("Change Quote")
    }
  }

  private func submit() async {
    do { await save(try manualPrice(amount: amount, date: date)) }
    catch { model.error = error.localizedDescription }
  }

  private func save(_ price: Price?, replacing confirmed: Price? = nil) async {
    guard !saving, !hidden, model.session.requireCurrentDocument(stamp) else { return }
    dismissKeyboard(animated: false)
    saving = true
    defer { saving = false }
    var collision: Price?
    let kind = target == .latest ? "Letzter Kurs" : "Historischer Kurs"
    if await model.session.saveEditorChangesInBackground("\(kind) \(price == nil ? "gelöscht" : "gespeichert")", statusMessage: nil, { document in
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
