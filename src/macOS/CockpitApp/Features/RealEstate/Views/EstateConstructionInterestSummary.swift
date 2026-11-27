import AppCharts
import AppContracts
import AppPresentation
import Foundation
import PortfolioCore
import SwiftUI

struct EstateConstructionInterestSummary: View {
  let planned: [EstateRecord]
  let actual: [EstateRecord]
  let document: PortfolioDocument
  let currency: String
  let day: String
  let usesProjection: Bool
  let forecast: RealEstatePlanYear?
  let loading: Bool
  let forecastLoading: Bool
  let open: (EstateRecord) -> Void

  @Environment(\.hidesFinancialValues) private var hidden

  var body: some View {
    let commitment = actual.filter { $0.entry.values["category"] == "commitment" }
    let construction = actual.filter { $0.entry.values["category"] != "commitment" }
    return VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 4) {
        Text(L10n.text("Booked interest")).font(.caption.weight(.semibold)).foregroundStyle(WorkbenchStyle.teal)
        interestValue(sum(actual), loading: loading).font(.title2.weight(.semibold))
        Text(L10n.text("Through %@", WorkbenchFormat.dayLabel(day))).font(.caption).foregroundStyle(.secondary)
      }
      .padding(10).frame(maxWidth: .infinity, alignment: .leading)
      .background(WorkbenchStyle.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))

      Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
        GridRow {
          Text(L10n.text("Interest type"))
          Text(L10n.text("Planned")).gridColumnAlignment(.trailing)
          Text(L10n.text("Booked")).gridColumnAlignment(.trailing)
        }
        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        Divider()
        interestRow("Construction-period interest", plan: usesProjection ? forecast?.constructionInterest : plannedTotal(false),
          booked: sum(construction))
        Divider()
        interestRow("Commitment interest", plan: usesProjection ? forecast?.commitmentInterest : plannedTotal(true),
          booked: sum(commitment))
      }
      if usesProjection {
        Text(L10n.text("Calculated from disbursements and contract terms")).font(.caption).foregroundStyle(.secondary)
      }
      if !actual.isEmpty {
        DisclosureGroup(L10n.text("Show recorded interest")) {
          VStack(alignment: .leading, spacing: 8) {
            ForEach(actual) { row in
              let name = row.relation.map { $0.name + " · " + row.entry.name } ?? row.entry.name
              Button { open(row) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                  VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                    Text(WorkbenchFormat.dayLabel(row.entry.day)).font(.caption).foregroundStyle(.secondary)
                  }.frame(maxWidth: .infinity, alignment: .leading)
                  FinancialValue(estateMoney(sum([row]), currency)).monospacedDigit()
                }.contentShape(Rectangle())
              }.estateActionStyle().disabled(hidden)
            }
          }
          .padding(.top, 6)
        }.tint(WorkbenchStyle.teal)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func interestRow(_ title: String, plan: Decimal?, booked: Decimal?) -> some View {
    GridRow(alignment: .firstTextBaseline) {
      Text(L10n.text(title)).fixedSize(horizontal: false, vertical: true)
      interestValue(plan, loading: loading || forecastLoading)
      interestValue(booked, loading: loading).fontWeight(.semibold)
    }.font(.caption)
  }

  private func interestValue(_ value: Decimal?, loading: Bool) -> some View {
    LoadingValueLabel(isLoading: loading && !hidden, width: 45, height: 8, loadingLabel: L10n.text("Calculating…")) {
      FinancialValue(estateMoney(value, currency)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
    }
  }

  private func plannedTotal(_ commitment: Bool) -> Decimal? {
    sum(planned.filter { ($0.entry.values["category"] == "commitment") == commitment })
  }

  private func sum(_ rows: [EstateRecord]) -> Decimal? {
    rows.isEmpty ? nil : EstateConstructionBookings.sum(rows, in: document)
  }
}
