import SwiftUI

/// A detail panel with an optional fixed action and independently scrolling content.
package struct InspectorPanel<Content: View>: View {
  private let scrolls: Bool
  private let actionTitle: String?
  private let actionHelp: String?
  private let action: (() -> Void)?
  private let actionEnabled: Bool
  @ViewBuilder private var content: () -> Content

  package init(
    scrolls: Bool, actionTitle: String? = nil, actionHelp: String? = nil, action: (() -> Void)? = nil,
    actionEnabled: Bool = true,
    @ViewBuilder content: @escaping () -> Content
  ) {
    self.scrolls = scrolls
    self.actionTitle = actionTitle
    self.actionHelp = actionHelp
    self.action = action
    self.actionEnabled = actionEnabled
    self.content = content
  }

  package var body: some View {
    Panel {
      VStack(alignment: .leading, spacing: 0) {
        if scrolls {
          ScrollView { details }.frame(minHeight: 115, maxHeight: .infinity)
        } else {
          details
        }
        if let actionTitle, let action {
          Divider()
          Button(action: action) {
            Text(actionTitle).frame(maxWidth: .infinity)
          }
          .buttonStyle(.borderedProminent).tint(WorkbenchStyle.accent)
          .disabled(!actionEnabled)
          .help(actionHelp ?? actionTitle)
          .padding(WorkbenchStyle.panelInset)
        }
      }
    }
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 14, content: content)
      .padding(WorkbenchStyle.panelInset)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

package struct InspectorSummary<Content: View>: View {
  @ViewBuilder private var content: () -> Content

  package init(@ViewBuilder content: @escaping () -> Content) {
    self.content = content
  }

  package var body: some View {
    HStack(alignment: .top, spacing: 12, content: content)
      .fixedSize(horizontal: false, vertical: true)
      .padding(12)
      .background(WorkbenchStyle.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
  }
}

package struct InspectorMetric<Value: View>: View {
  private let title: String
  private let color: Color
  private let detail: String?
  @ViewBuilder private var value: () -> Value

  package init(
    _ title: String, color: Color = .primary, detail: String? = nil,
    @ViewBuilder value: @escaping () -> Value
  ) {
    self.title = title
    self.color = color
    self.detail = detail
    self.value = value
  }

  package var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      value().font(.title3.weight(.semibold)).foregroundStyle(color)
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
      if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

package struct InspectorValueRow<Value: View>: View {
  private let title: String
  @ViewBuilder private var value: () -> Value

  package init(_ title: String, @ViewBuilder value: @escaping () -> Value) {
    self.title = title
    self.value = value
  }

  package var body: some View {
    LabeledContent {
      value().monospacedDigit().multilineTextAlignment(.trailing)
        .fixedSize(horizontal: false, vertical: true)
    } label: {
      Text(title).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
  }
}
