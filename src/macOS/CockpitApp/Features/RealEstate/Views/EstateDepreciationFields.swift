import AppContracts
import AppPresentation
import DesignSystem
import Foundation
import PortfolioCore
import SwiftUI

struct EstateDepreciationFields: View {
  @Binding var entry: RealEstateEntry
  let currency: String

  private var preset: RealEstateWorkbookDepreciation? { entry.workbookDepreciation }

  var body: some View {
    EstateSetupCard("Standard depreciation") {
      fieldGrid {
        field("depreciationMode")
        field("depreciationStart")
        field("depreciationBasis")
        if preset == nil { field("depreciationRate") }
      }
      Divider()
      Text(L10n.text("Underground parking")).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
      fieldGrid {
        field("parkingBasis")
        if preset != nil {
          BookingField(L10n.text("Annual parking rate")) {
            Text(L10n.text("Linear · 2%")).foregroundStyle(.secondary)
          }
        } else { field("parkingAfARate") }
      }
    }
    if preset?.special == true {
      let basis = number("depreciationBasis")
      let area = number("depreciationArea")
      EstateSetupCard("§7b special depreciation") {
        fieldGrid {
          field("depreciationArea")
          BookingField(L10n.text("Capped basis")) {
            FinancialValue(estateMoney(RealEstateWorkbookDepreciation.specialBasis(building: basis, area: area), currency))
              .monospacedDigit()
          }
        }
        Text(L10n.text("5% per year in model years 1–4, on up to €4,000 per m² of dwelling area."))
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if let basis, let area, area > 0 {
          let perArea = basis / area
          valueLine("Building value per m²", perArea, currency)
          if perArea > RealEstateWorkbookDepreciation.costLimit {
            Label(L10n.text("Above the template limit of €5,200/m². Review eligibility before confirming §7b."),
              systemImage: "exclamationmark.triangle")
              .font(.subheadline).foregroundStyle(WorkbenchStyle.gold).fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    } else if preset == nil {
      Panel {
        DisclosureGroup(L10n.text("Optional special depreciation")) {
          fieldGrid {
            field("specialBasis")
            field("specialRate")
            field("specialYears")
          }.padding(.top, 8)
        }.padding(15)
      }
    }
  }

  @ViewBuilder private func field(_ key: String) -> some View {
    if let definition = entry.kind.fields.first(where: { $0.id == key }) {
      EstateEntryField(field: definition, entry: $entry, currency: currency)
    }
  }

  private func fieldGrid<Content: View>(@ViewBuilder content: @escaping () -> Content) -> some View {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 185, maximum: 230), spacing: 12)],
      alignment: .leading, spacing: 10) {
      content()
    }
    .frame(maxWidth: 472, alignment: .leading)
  }

  private func number(_ key: String) -> Decimal? {
    guard let raw = entry.values[key], let normalized = try? WorkbenchFormat.localizedDecimal(raw, label: "") else { return nil }
    return WorkbenchFormat.decimal(normalized)
  }
}
