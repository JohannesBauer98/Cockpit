import AppContracts
import AppPresentation
import Foundation
import SwiftUI

package struct DataWarnings: View {
  package let title: String
  package let messages: [String]
  package var maxMessageHeight: CGFloat? = nil
  @State private var expanded = false
  @Environment(\.hidesFinancialValues) private var hidesFinancialValues

  package var body: some View {
    let distinct = Array(NSOrderedSet(array: messages)).compactMap { $0 as? String }
    if !distinct.isEmpty {
      DisclosureGroup(isExpanded: $expanded) {
        let content = VStack(alignment: .leading, spacing: 4) {
          if hidesFinancialValues {
            FinancialValue("")
          } else {
            ForEach(distinct, id: \.self) { message in Text(message).textSelection(.enabled) }
          }
        }
        .font(.caption).padding(.top, 4).frame(maxWidth: .infinity, alignment: .leading)
        if let maxMessageHeight {
          ViewThatFits(in: .vertical) {
            content.fixedSize(horizontal: false, vertical: true)
            ScrollView { content }
          }.frame(maxHeight: maxMessageHeight)
        } else {
          content
        }
      } label: {
        Label("\(title) (\(distinct.count))", systemImage: "exclamationmark.triangle.fill")
          .font(.subheadline.weight(.semibold))
      }
      .padding(11)
      .foregroundStyle(.primary)
      .background(WorkbenchStyle.gold.opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
    }
  }

  package init(title: String, messages: [String], maxMessageHeight: CGFloat? = nil,
    initiallyExpanded: Bool = false) {
    self.title = title
    self.messages = messages
    self.maxMessageHeight = maxMessageHeight
    _expanded = State(initialValue: initiallyExpanded)
  }
}
