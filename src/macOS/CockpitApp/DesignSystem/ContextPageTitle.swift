import AppContracts
import SwiftUI

/// Secondary commands stay at the scope they affect, with a stable keyboard/VoiceOver target.
package struct MoreActionsMenu<Content: View>: View {
  private let title: String
  private let filled: Bool
  private let usesGlass: Bool
  private let content: () -> Content

  package init(
    _ title: String, filled: Bool = false, usesGlass: Bool = true,
    @ViewBuilder content: @escaping () -> Content
  ) {
    self.title = title
    self.filled = filled
    self.usesGlass = usesGlass
    self.content = content
  }

  package var body: some View {
    let shape = RoundedRectangle(cornerRadius: 6)
    let menu = Menu(content: content) {
      Image(systemName: "ellipsis")
        .font(.body.weight(.semibold))
        .foregroundStyle(usesGlass ? Color.secondary : Color.primary)
        .frame(width: 28, height: filled ? 26 : 24)
        .background(filled ? WorkbenchStyle.panel : .clear, in: shape)
        .contentShape(Rectangle())
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .tint(usesGlass ? Color.secondary : Color.primary)
    .accessibilityLabel(title)
    Group {
      if usesGlass {
        menu.cockpitGlass(in: Capsule(), interactive: true, fallback: Color.clear)
      } else {
        menu.overlay {
          shape.strokeBorder(WorkbenchStyle.panelBorder)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
      }
    }
    .fixedSize().help(title)
  }
}

/// The selected dashboard/group is the heading and the context switcher.
package struct ContextPageTitle<Choices: View, Options: View, Actions: View>: View {
  private let title: String
  private let subtitle: String
  private let switchLabel: String
  private let choices: () -> Choices
  private let options: () -> Options
  private let actions: () -> Actions

  package init(
    title: String, subtitle: String, switchLabel: String,
    @ViewBuilder choices: @escaping () -> Choices,
    @ViewBuilder options: @escaping () -> Options,
    @ViewBuilder actions: @escaping () -> Actions
  ) {
    self.title = title
    self.subtitle = subtitle
    self.switchLabel = switchLabel
    self.choices = choices
    self.options = options
    self.actions = actions
  }

  package var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 18) {
        heading
        Spacer(minLength: 12)
        actions()
      }
      VStack(alignment: .leading, spacing: 10) {
        heading
        actions()
      }
    }
    .accessibilityElement(children: .contain)
  }

  private var heading: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        Menu(content: choices) {
          Text(title).font(workbenchPageTitleFont).tracking(-0.6)
            .lineLimit(1).foregroundStyle(.primary)
        }
        .menuStyle(.borderlessButton).menuIndicator(.visible).tint(.primary)
        .fixedSize(horizontal: true, vertical: false)
        .help(switchLabel).accessibilityLabel(switchLabel).accessibilityValue(title)
        options()
      }
      Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
    }
  }
}
