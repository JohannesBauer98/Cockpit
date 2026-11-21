import AppContracts
import SwiftUI

package struct ReportTableLoading: View {
  private let titles: [String]
  private let rowCount: Int
  private let rowHeight: CGFloat
  private let maxHeight: CGFloat

  package init(titles: [String], rowCount: Int, rowHeight: CGFloat = 44, maxHeight: CGFloat = 490) {
    self.titles = titles
    self.rowCount = rowCount
    self.rowHeight = rowHeight
    self.maxHeight = maxHeight
  }

  package var body: some View {
    let height = tableHeight(rowCount, rowHeight: rowHeight, maxHeight: maxHeight)
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        ForEach(titles.indices, id: \.self) { column in
          Group {
            if titles[column].isEmpty {
              LoadingBar(width: 44, height: 6)
            } else {
              Text(titles[column]).font(.caption.weight(.medium)).lineLimit(1)
            }
          }.frame(maxWidth: .infinity, alignment: column == 0 ? .leading : .trailing)
        }
      }
      .padding(.horizontal, 12)
      .frame(height: 34)
      Divider()
      VStack(spacing: 0) {
        ForEach(0..<min(rowCount, Int((height / rowHeight).rounded(.up))), id: \.self) { row in
          HStack(spacing: 12) {
            ForEach(titles.indices, id: \.self) { column in
              LoadingBar(width: column == 0 ? 104 : 56)
                .frame(maxWidth: .infinity, alignment: column == 0 ? .leading : .trailing)
            }
          }
          .padding(.horizontal, 12)
          .frame(height: rowHeight)
          .background(row.isMultiple(of: 2) ? Color.clear : WorkbenchStyle.background,
            in: RoundedRectangle(cornerRadius: 5))
        }
      }
      .accessibilityHidden(true)
    }
    .frame(height: height, alignment: .top)
    .clipped()
    .accessibilityElement(children: .combine)
    .accessibilityValue(L10n.text("Calculating…"))
  }
}
