import AppContracts
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

struct EstateSetupFields: View {
  @Binding var draft: EstateSetupDraft
  let property: RealEstateProperty
  let day: String

  private var section: EstateInputSection { draft.section }
  private var showsList: Bool { section == .equity || section == .construction }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if !showsList, section == .loans || draft.rows.count > 1 {
        EstateSetupCard(section == .loans ? "Loan agreements" : "Records") {
          Picker(section.title, selection: $draft.selectedID) {
            ForEach(draft.rows) { row in
              Text(row.name + " · " + WorkbenchFormat.dayLabel(row.day)).tag(Optional(row.id))
            }
          }.labelsHidden().accessibilityLabel(section.title)
          if canAdd { addButton }
        }
      }
      ForEach($draft.rows) { $row in
        if showsList || row.id == draft.selectedID {
          switch section {
          case .acquisition: acquisition($row)
          case .rent: rent($row)
          case .loans: loan($row)
          case .tax: taxes($row)
          case .equity: equity($row)
          case .construction: milestone($row)
          }
        }
      }
      if canAdd && (showsList || (section != .loans && draft.rows.count <= 1)) { addButton }
    }
    .textFieldStyle(.roundedBorder)
  }

  private var canAdd: Bool { draft.rows.isEmpty || !draft.savedRows.isEmpty || draft.isDirty }

  private var addButton: some View {
    let title = switch section {
    case .construction: L10n.text("Add construction phase")
    case .equity: L10n.text("Add contribution")
    default: section.kind.addTitle
    }
    return Button(title, systemImage: "plus") { draft.add(property: property, day: day) }.estateActionStyle()
  }

  private func fields(_ row: Binding<RealEstateEntry>, _ keys: [String]) -> some View {
    let definitions = row.wrappedValue.kind.fields
    return LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 12)], alignment: .leading, spacing: 10) {
      ForEach(keys.compactMap { key in definitions.first { $0.id == key } }) { field in
        EstateEntryField(field: field, entry: row, currency: property.currency)
      }
    }
  }

  private func name(_ row: Binding<RealEstateEntry>) -> some View {
    BookingField(L10n.text("Name")) { TextField(L10n.text("Name"), text: row.name) }
  }

  private func date(_ row: Binding<RealEstateEntry>, _ key: String) -> some View {
    BookingField(L10n.text(key)) {
      DatePicker(L10n.text(key), selection: Binding(
        get: { WorkbenchFormat.day(row.wrappedValue.day) ?? .now },
        set: { row.wrappedValue.day = WorkbenchFormat.iso($0) }), displayedComponents: .date)
    }
  }

  private func details(_ row: Binding<RealEstateEntry>, _ keys: [String] = []) -> some View {
    DisclosureGroup(L10n.text("Additional details")) {
      VStack(alignment: .leading, spacing: 9) {
        if !keys.isEmpty { fields(row, keys) }
        if !row.wrappedValue.kind.alwaysPlanned {
          Toggle(L10n.text("Planned"), isOn: row.planned)
        }
        BookingField(L10n.text("Note")) {
          TextField(L10n.text("Note"), text: Binding(
            get: { row.wrappedValue.values["note"] ?? "" },
            set: { row.wrappedValue.values["note"] = $0 }), axis: .vertical)
        }
      }.padding(.top, 7)
    }
  }

  private func remove(_ row: Binding<RealEstateEntry>) -> some View {
    let id = row.wrappedValue.id
    return Button(L10n.text("Remove %@ from draft", row.wrappedValue.name), systemImage: "minus.circle") {
      draft.remove(id)
    }.estateActionStyle()
  }

  @ViewBuilder private func acquisition(_ row: Binding<RealEstateEntry>) -> some View {
    EstateSetupCard("Purchase contract") {
      if row.wrappedValue.values["amount"] != nil {
        fields(row, ["amount"])
        Button(L10n.text("Split purchase price"), systemImage: "plus") {
          let total = row.wrappedValue.values.removeValue(forKey: "amount")
          row.wrappedValue.values["unitPrice"] = total
        }.estateActionStyle()
      } else { fields(row, ["unitPrice", "parkingPrice"]) }
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 142))], alignment: .leading) {
        date(row, "Purchase / notary date")
        if let completion = section.kind.fields.first(where: { $0.id == "completion" }) {
          EstateEntryField(field: completion, entry: row, currency: property.currency)
        }
      }
    }
    EstateSetupCard("Closing costs") {
      if row.wrappedValue.values["fees"] != nil {
        fields(row, ["fees"])
        Button(L10n.text("Itemize closing costs"), systemImage: "list.bullet") {
          let total = row.wrappedValue.values.removeValue(forKey: "fees")
          row.wrappedValue.values["otherClosing"] = total
        }.estateActionStyle()
      } else { fields(row, ["transferTax", "notary", "registry", "broker", "otherClosing"]) }
      details(row, ["buildingShare", "valueGrowth", "drawMethod", "file", "source"])
    }
  }

  @ViewBuilder private func rent(_ row: Binding<RealEstateEntry>) -> some View {
    EstateSetupCard("Monthly rent") {
      fields(row, ["amount", "parking", "utilities"])
      date(row, "Rental start")
    }
    EstateSetupCard("Annual operating assumptions") {
      fields(row, ["operatingAnnual", "reservesAnnual", "vacancy", "growth"])
      details(row, ["recoverableAnnual", "costGrowth"])
    }
  }

  @ViewBuilder private func loan(_ row: Binding<RealEstateEntry>) -> some View {
    EstateSetupCard("Loan agreement") {
      name(row)
      fields(row, ["amount", "rate", "fixedUntil"])
      date(row, "Loan start")
    }
    EstateSetupCard("Repayment terms") {
      fields(row, ["monthly", "repaymentStart"])
      DisclosureGroup(L10n.text("Additional loan terms")) {
        fields(row, ["initial", "fixedYears", "years", "interestOnly", "commitmentFreeMonths", "commitmentRate"])
        Toggle(L10n.text("Track from the first disbursement"), isOn: row.tracksLoanFromStart)
      }
      details(row)
      remove(row)
    }
  }

  @ViewBuilder private func taxes(_ row: Binding<RealEstateEntry>) -> some View {
    EstateDepreciationFields(entry: row, currency: property.currency)
    EstateSetupCard("Tax planning") {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], alignment: .leading, spacing: 10) {
        ForEach(row.wrappedValue.kind.fields.filter { ["rate", "taxMonth"].contains($0.id) }) { field in
          EstateEntryField(field: field, entry: row, currency: property.currency)
        }
        date(row, "Effective date")
      }.frame(maxWidth: 550, alignment: .leading)
      Divider()
      Toggle(L10n.text("Tax assumptions reviewed"), isOn: Binding(
        get: { row.wrappedValue.values["taxReviewed"] == "yes" },
        set: { row.wrappedValue.values["taxReviewed"] = $0 ? "yes" : "no" }))
      details(row, ["source"])
    }
  }

  private func equity(_ row: Binding<RealEstateEntry>) -> some View {
    let opening = row.wrappedValue.id == draft.rows.first(where: { $0.values["direction"] != "refund" })?.id
    return EstateSetupCard(opening ? "Equity at purchase" : "Additional equity contribution") {
      fields(row, opening ? ["amount", "cashBuffer"] : ["amount"])
      date(row, "Payment date")
      details(row, ["direction", "source"])
      remove(row)
    }
  }

  private func milestone(_ row: Binding<RealEstateEntry>) -> some View {
    EstateSetupCard("Construction milestone") {
      name(row)
      date(row, "Due date")
      fields(row, ["rate", "amount"])
      details(row, ["status", "source"])
      remove(row)
    }
  }
}

struct EstateSetupCard<Content: View>: View {
  let title: String
  let content: () -> Content

  init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
    self.title = title
    self.content = content
  }

  var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 12) {
        Text(L10n.text(title)).font(.headline).accessibilityAddTraits(.isHeader)
        content()
      }.padding(15)
    }
  }
}
