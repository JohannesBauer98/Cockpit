import AppContracts
import AppInterface
import AppKit
import Foundation
import PortfolioCore
import PortfolioIO
import SwiftUI
import UniformTypeIdentifiers

package struct ActionLine<Action: View>: View {
  package let symbol: String
  package let title: String
  package let detail: String
  @ViewBuilder package var action: () -> Action

  package var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 14) {
        heading
        Spacer(minLength: 8)
        HStack(spacing: 8) { action() }
      }
      VStack(alignment: .leading, spacing: 10) {
        heading
        HStack(spacing: 8) { action() }
      }
    }
  }

  private var heading: some View {
    HStack(spacing: 10) {
      Image(systemName: symbol)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(WorkbenchStyle.teal)
        .frame(width: 33, height: 33)
        .background(WorkbenchStyle.teal.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.headline)
        Text(detail).font(.subheadline).foregroundStyle(.secondary)
      }
    }
  }

  package init(
    symbol: String, title: String, detail: String, @ViewBuilder action: @escaping () -> Action
  ) {
    self.symbol = symbol
    self.title = title
    self.detail = detail
    self.action = action
  }
}
