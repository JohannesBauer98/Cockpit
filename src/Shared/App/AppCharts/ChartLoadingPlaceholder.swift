import AppContracts
import AppPresentation
import SwiftUI

// Deterministic fixture scenes can show the pending layout after report tasks settle.
private struct ReportLoadingPreviewKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  package var previewsReportLoading: Bool {
    get { self[ReportLoadingPreviewKey.self] }
    set { self[ReportLoadingPreviewKey.self] = newValue }
  }
}

/// A decorative value slot. The surrounding chart or report announces loading.
package struct LoadingBar: View {
  private let width: CGFloat
  private let height: CGFloat

  package init(width: CGFloat = 88, height: CGFloat = 9) {
    self.width = width
    self.height = height
  }

  package var body: some View {
    RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.19))
      .frame(idealWidth: width, maxWidth: width)
      .frame(height: height)
      .accessibilityHidden(true)
  }
}

/// The hidden label keeps the same typographic height as the loaded value.
package struct LoadingValueLabel<Value: View>: View {
  private let isLoading: Bool
  private let width: CGFloat
  private let height: CGFloat
  private let loadingLabel: String?
  private let value: Value

  package init(
    isLoading: Bool, width: CGFloat, height: CGFloat, loadingLabel: String? = nil,
    @ViewBuilder value: () -> Value
  ) {
    self.isLoading = isLoading
    self.width = width
    self.height = height
    self.loadingLabel = loadingLabel
    self.value = value()
  }

  package var body: some View {
    if isLoading {
      if let loadingLabel {
        placeholder.accessibilityRepresentation { Text(loadingLabel) }
      } else {
        placeholder.accessibilityHidden(true)
      }
    } else {
      value
    }
  }

  private var placeholder: some View {
    ZStack(alignment: .leading) {
      value.hidden().accessibilityHidden(true)
      LoadingBar(width: width, height: height)
    }
  }
}

/// Matches the plot height and reserves room for its optional detail strip and legend.
package struct ChartLoadingPlaceholder: View {
  private let height: CGFloat
  private let showsDetails: Bool
  private let legendItems: Int
  private let showsCaption: Bool
  private let legendHeight: CGFloat
  private let legendWithinPlot: Bool

  package init(
    height: CGFloat, showsDetails: Bool = true, legendItems: Int = 0, showsCaption: Bool = true,
    legendHeight: CGFloat = 14, legendWithinPlot: Bool = false
  ) {
    self.height = height
    self.showsDetails = showsDetails
    self.legendItems = legendItems
    self.showsCaption = showsCaption
    self.legendHeight = legendHeight
    self.legendWithinPlot = legendWithinPlot
  }

  package var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      VStack(spacing: 7) {
        VStack {
          ForEach(0..<5) { index in
            if index > 0 { Spacer(minLength: 0) }
            Rectangle().fill(.secondary.opacity(0.13)).frame(height: 1)
          }
        }
        .accessibilityHidden(true)
        .overlay {
          if showsCaption {
            ChartLoadingCaption()
          }
        }
        HStack {
          ForEach(0..<5) { index in
            if index > 0 { Spacer(minLength: 4) }
            LoadingBar(width: 33, height: 6)
          }
        }
        if legendWithinPlot && legendItems > 0 { legend }
      }
      .frame(height: height)
      if showsDetails {
        RoundedRectangle(cornerRadius: 7).fill(WorkbenchStyle.background).frame(height: 28)
          .accessibilityHidden(true)
      }
      if !legendWithinPlot && legendItems > 0 { legend }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(L10n.text("Calculating Chart"))
  }

  private var legend: some View {
    HStack(spacing: 14) {
      ForEach(0..<legendItems, id: \.self) { _ in LoadingBar(width: 78) }
    }
    .frame(height: legendHeight)
  }
}

package struct ChartLoadingCaption: View {
  package init() {}

  package var body: some View {
    HStack(spacing: 8) {
      ProgressView().controlSize(.small).accessibilityHidden(true)
      Text(L10n.text("Calculating Chart")).font(.caption).foregroundStyle(.secondary)
    }
    .padding(8)
    .background(WorkbenchStyle.panel, in: RoundedRectangle(cornerRadius: 6))
  }
}

package struct LoadingChartRing: View {
  private let height: CGFloat

  package init(height: CGFloat) { self.height = height }

  package var body: some View {
    Circle().strokeBorder(Color.secondary.opacity(0.17), lineWidth: height * 0.13)
      .frame(width: height * 0.84, height: height * 0.84)
      .frame(maxWidth: .infinity)
      .frame(height: height)
      .accessibilityHidden(true)
  }
}

/// Uses the same configured plot height as the dashboard report, including editor previews.
package struct DashboardWidgetLoading: View {
  package let kind: DashboardWidgetKind
  package let configuration: [String: String]
  package var compact = false

  package var body: some View {
    switch kind {
    case .returnChart, .assetChart, .drawdownChart, .clientSeriesChart, .activityChart,
        .yearlyEarnings, .quarterlyEarnings, .monthlyEarnings:
      ChartLoadingPlaceholder(
        height: dashboardPlotHeight(configuration, compact: compact),
        legendItems: 2, showsCaption: !compact)
    case .holdingsChart, .taxonomyChart, .targetChart, .rebalancingChart:
      LoadingChartRing(height: 188)
        .accessibilityRepresentation { Text(L10n.text("Calculating Chart")) }
    case .monthlyReturnHeatmap, .yearlyReturnHeatmap, .earningsHeatmap, .taxesHeatmap,
        .feesHeatmap, .investmentsHeatmap:
      VStack(spacing: 4) {
        ForEach(0..<4) { _ in
          HStack(spacing: 4) {
            ForEach(0..<6) { _ in
              RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.12))
                .frame(height: 24)
            }
          }
        }
      }
      .accessibilityRepresentation { Text(L10n.text("Calculating Chart")) }
    case .calculation:
      VStack(alignment: .leading, spacing: 9) {
        ForEach(0..<(compact ? 3 : 9), id: \.self) { _ in
          HStack {
            LoadingBar(width: 115)
            Spacer()
            LoadingBar(width: 66)
          }
            .frame(height: 16)
        }
      }
      .accessibilityRepresentation { Text(L10n.text("Calculating…")) }
    default:
      LoadingBar(width: 82, height: 16)
        .frame(height: 26)
        .accessibilityRepresentation { Text(L10n.text("Calculating…")) }
    }
  }

  package init(kind: DashboardWidgetKind, configuration: [String: String], compact: Bool = false) {
    self.kind = kind
    self.configuration = configuration
    self.compact = compact
  }
}
