import AppContracts
import AppPresentation
import DesignSystem
import PortfolioCore
import SwiftUI

struct EstateDepreciationSchedule: View {
  let entry: RealEstateEntry
  let preset: RealEstateWorkbookDepreciation
  let firstYear: Int
  let currency: String
  @State private var showsSchedule = false
  @State private var showsAllYears = false
  @Environment(\.hidesFinancialValues) private var hidden

  var body: some View {
    Panel {
      DisclosureGroup(isExpanded: $showsSchedule) {
        VStack(alignment: .leading, spacing: 12) {
          ScrollView(.horizontal) {
            Grid(alignment: .trailing, horizontalSpacing: 20, verticalSpacing: 8) {
              GridRow {
                ForEach(["Year", "Building", "Underground parking", "§7b", "Total"], id: \.self) {
                  Text(L10n.text($0)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
              }
              Divider().gridCellUnsizedAxes(.horizontal)
              ForEach(0..<(showsAllYears ? 30 : 5), id: \.self) { offset in
                scheduleRow(offset)
              }
            }.fixedSize()
          }
          Button(showsAllYears ? L10n.text("Show first five years") : L10n.text("Show all 30 years")) {
            showsAllYears.toggle()
          }.estateActionStyle()
        }.padding(.top, 12)
      } label: {
        Text(L10n.text("Depreciation schedule")).font(.headline).accessibilityAddTraits(.isHeader)
      }
      .padding(15)
    }
  }

  private func scheduleRow(_ offset: Int) -> some View {
    let amounts = preset.annual(entry, offset: offset)
    return GridRow {
      Text(String(firstYear + offset))
      cell("Building", amounts?.building)
      cell("Underground parking", amounts?.parking)
      cell("§7b", amounts?.special)
      cell("Total", amounts?.total).fontWeight(.semibold)
    }
    .monospacedDigit()
    .accessibilityElement(children: .combine)
  }

  private func cell(_ label: String, _ value: Decimal?) -> some View {
    FinancialValue(estateMoney(value, currency)).accessibilityLabel(L10n.text(label))
      .accessibilityValue(hidden ? "" : estateMoney(value, currency))
  }
}
