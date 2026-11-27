import AppContracts
import PortfolioCore
import SwiftUI

/// A journal preview follows the active document revision independently of valuation reports.
package struct RecentBookingRows<Content: View>: View {
  private struct Request: Equatable {
    let stamp: DocumentStamp
    let scope: BookingJournalScope
  }

  private let document: PortfolioDocument
  private let request: Request
  private let isPreview: Bool
  private let previewsLoading: Bool
  private let content: ([PortfolioCore.Transaction]?) -> Content
  @State private var completed: Request?
  @State private var rows: [PortfolioCore.Transaction] = []

  package init(
    document: PortfolioDocument, stamp: DocumentStamp, scope: BookingJournalScope,
    isPreview: Bool = false, previewsLoading: Bool = false,
    @ViewBuilder content: @escaping ([PortfolioCore.Transaction]?) -> Content
  ) {
    self.document = document
    request = Request(stamp: stamp, scope: scope)
    self.isPreview = isPreview
    self.previewsLoading = previewsLoading
    self.content = content
  }

  package var body: some View {
    let current = previewsLoading ? nil : isPreview
      ? BookingJournal(document).recentRows(scope: request.scope)
      : completed == request ? rows : nil
    content(current)
      .task(id: request) {
        guard !isPreview, !previewsLoading else { return }
        let scope = request.scope
        let snapshot = document
        guard let result = try? await calculateReport({
          BookingJournal(snapshot).recentRows(scope: scope)
        }), !Task.isCancelled else { return }
        rows = result
        completed = request
      }
  }
}
