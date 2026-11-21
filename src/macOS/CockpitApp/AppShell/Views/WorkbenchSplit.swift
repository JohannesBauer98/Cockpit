import AppContracts
import DesignSystem
import SwiftUI

/// Neither pane can size this split from its contents. Both receive the
/// viewport height, even while an editor or a large scroll view is mounting.
struct WorkbenchSplit<Sidebar: View, Detail: View>: View {
  let showsSidebar: Bool
  let sidebarWidth: Double
  let resizeSidebar: (Double) -> Void
  let sidebar: () -> Sidebar
  let detail: () -> Detail
  @GestureState private var dividerOffset: CGFloat = 0

  private let dividerWidth: CGFloat = 1

  init(
    showsSidebar: Bool, sidebarWidth: Double, resizeSidebar: @escaping (Double) -> Void,
    @ViewBuilder sidebar: @escaping () -> Sidebar, @ViewBuilder detail: @escaping () -> Detail
  ) {
    self.showsSidebar = showsSidebar
    self.sidebarWidth = sidebarWidth
    self.resizeSidebar = resizeSidebar
    self.sidebar = sidebar
    self.detail = detail
  }

  var body: some View {
    GeometryReader { viewport in
      let width = showsSidebar ? displayedWidth(in: viewport.size.width) : 0
      let separator = showsSidebar ? dividerWidth : 0
      HStack(alignment: .top, spacing: 0) {
        if showsSidebar {
          sidebar()
            .frame(width: width, height: viewport.size.height, alignment: .topLeading)
            .clipped()
          Rectangle().fill(WorkbenchStyle.panelBorder)
            .frame(width: separator, height: viewport.size.height)
            .accessibilityHidden(true)
        }
        detail()
          .frame(
            width: max(0, viewport.size.width - width - separator),
            height: viewport.size.height, alignment: .topLeading)
          .clipped()
      }
      .overlay(alignment: .topLeading) {
        if showsSidebar {
          resizeHandle(width: width)
            .frame(width: 9, height: viewport.size.height)
            .offset(x: width - 4)
        }
      }
      .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
      .clipped()
    }
  }

  private func displayedWidth(in available: CGFloat) -> CGFloat {
    min(CGFloat(SidebarLayout.clampedWidth(sidebarWidth + Double(dividerOffset))),
      max(0, available - dividerWidth))
  }

  private func resizeHandle(width: CGFloat) -> some View {
    let handle = Color.clear
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
          .updating($dividerOffset) { drag, offset, _ in offset = drag.translation.width }
          .onEnded { drag in adjustWidth(by: Double(drag.translation.width)) }
      )
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(L10n.text("Sidebar Width"))
      .accessibilityValue(Int(width.rounded()).formatted())
      .accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: adjustWidth(by: 10)
        case .decrement: adjustWidth(by: -10)
        @unknown default: break
        }
      }
    return Group {
      if #available(macOS 15, *) {
        handle.pointerStyle(.columnResize)
      } else {
        handle
      }
    }
  }

  private func adjustWidth(by change: Double) {
    let width = SidebarLayout.clampedWidth((sidebarWidth + change).rounded())
    if width != sidebarWidth { resizeSidebar(width) }
  }
}
