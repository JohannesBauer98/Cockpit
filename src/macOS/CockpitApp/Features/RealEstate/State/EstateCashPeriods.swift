import AppContracts
import AppPresentation
import Foundation
import PortfolioCore

struct EstateCashWindow: Hashable, Sendable {
  let start: String
  let end: String
  let yearly: Bool

  var length: Int { yearly ? 4 : 7 }

  func key(for day: String) -> String { String(day.prefix(length)) }

  func period(for day: String, reportingDay: String) -> EstateCashPeriod? {
    guard day <= reportingDay else { return nil }
    let bucket = key(for: day)
    let inWindow = start <= day && day <= end
    var selection = EstateWorkspaceSelection()
    selection.openJournal(bucket: bucket, through: inWindow ? end : reportingDay, from: inWindow ? start : nil)
    return selection.journalDates.map {
      EstateCashPeriod(key: bucket, start: WorkbenchFormat.iso($0.lowerBound), end: WorkbenchFormat.iso($0.upperBound))
    }
  }
}

struct EstateCashPeriod: Hashable, Sendable {
  let key: String
  let start: String
  let end: String

  var title: String {
    key.count == 4 ? key : estateMonthLabel(key + "-01") + " " + String(key.prefix(4))
  }

  var interval: String { WorkbenchFormat.dayLabel(start) + " – " + WorkbenchFormat.dayLabel(end) }

  func contains(_ day: String) -> Bool { start <= day && day <= end }
}

struct EstateCashSelection: Equatable {
  let window: EstateCashWindow
  let period: EstateCashPeriod?
  let bookingPropertyID: UUID?
}

struct EstateCashSave: Equatable {
  let entryID: UUID
  let propertyID: UUID
  let day: String
  let operating: Bool

  init(entry: RealEstateEntry, propertyID: UUID) {
    entryID = entry.id
    self.propertyID = propertyID
    day = entry.day
    operating = entry.isRecordedOperatingPayment
  }
}

struct EstateCashPaymentContext {
  let window: EstateCashWindow
  let reportingDay: String
  let propertyID: UUID?
}
