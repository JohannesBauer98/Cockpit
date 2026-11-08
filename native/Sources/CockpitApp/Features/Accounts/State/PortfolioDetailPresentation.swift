import Foundation

/// Bounds the page before slicing, including after filtering or a report refresh.
package struct PortfolioPositionsPage {
  package let totalCount: Int
  package let pageSize: Int
  package let page: Int
  package var pageCount: Int { max(1, (totalCount + pageSize - 1) / pageSize) }
  package var range: Range<Int> {
    let start = page * pageSize
    return start..<min(totalCount, start + pageSize)
  }
  package var pageNumbers: [Int] {
    Array(max(0, page - 2)...min(pageCount - 1, page + 2))
  }

  package init(totalCount: Int, pageSize: Int = 15, requestedPage: Int = 0) {
    self.totalCount = max(0, totalCount)
    self.pageSize = max(1, pageSize)
    let count = max(1, (self.totalCount + self.pageSize - 1) / self.pageSize)
    page = min(max(0, requestedPage), count - 1)
  }
}

/// Keep each original message once and retain all of its affected scopes.
package struct PortfolioDetailNote: Identifiable, Equatable {
  package let message: String
  package let affectsPortfolio: Bool
  package let affectsReferenceAccount: Bool
  package var id: String { message }

  package static func grouped(portfolio: [String], referenceAccount: [String]) -> [Self] {
    var seen = Set<String>()
    let portfolioSet = Set(portfolio)
    let referenceSet = Set(referenceAccount)
    return (portfolio + referenceAccount).compactMap { message in
      guard seen.insert(message).inserted else { return nil }
      return Self(message: message, affectsPortfolio: portfolioSet.contains(message),
        affectsReferenceAccount: referenceSet.contains(message))
    }
  }
}
