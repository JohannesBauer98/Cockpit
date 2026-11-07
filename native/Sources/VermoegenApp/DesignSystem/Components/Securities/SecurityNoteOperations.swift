import AppContracts
import AppInterface
import PortfolioCore

package struct SecurityNoteReference {
  package let index: Int
  package let event: SecurityEvent

  package init(index: Int, event: SecurityEvent) {
    self.index = index
    self.event = event
  }
}

package enum SecurityNoteMutation {
  case save(date: String, message: String)
  case remove
}

package func isEditableSecurityNote(_ event: SecurityEvent) -> Bool {
  event.type == "NOTE" && event.source == nil && event.paymentDate == nil
    && event.amount == nil && event.currency == nil
}

package func changeSecurityNote(
  _ mutation: SecurityNoteMutation, securityId: String, original: SecurityNoteReference?,
  in document: inout PortfolioDocument
) throws {
  guard let security = document.securities.firstIndex(where: { $0.id == securityId }) else {
    throw ViewInputError(L10n.text("This security has been removed."))
  }
  var events = document.securities[security].events ?? []
  if let original {
    guard isEditableSecurityNote(original.event), events.indices.contains(original.index),
      events[original.index] == original.event
    else { throw ViewInputError(L10n.text("The note has changed or is read-only.")) }
  }
  switch mutation {
  case .save(let date, let message):
    let text = WorkbenchFormat.trimmed(message)
    guard !text.isEmpty else { throw ViewInputError(L10n.text("Enter a note.")) }
    guard let day = WorkbenchFormat.day(date), WorkbenchFormat.iso(day) == date else {
      throw ViewInputError(L10n.text("Enter a valid date."))
    }
    if let original {
      events[original.index].date = date
      events[original.index].details = text
    } else {
      events.append(SecurityEvent(date: date, type: "NOTE", details: text))
    }
  case .remove:
    guard let original else { throw ViewInputError(L10n.text("This note is missing.")) }
    events.remove(at: original.index)
  }
  document.securities[security].events = events.isEmpty ? nil : events
}
