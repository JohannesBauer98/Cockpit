import PortfolioCore

struct SecurityNoteReference {
  let index: Int
  let event: SecurityEvent
}

enum SecurityNoteMutation {
  case save(date: String, message: String)
  case remove
}

func isEditableSecurityNote(_ event: SecurityEvent) -> Bool {
  event.type == "NOTE" && event.source == nil && event.paymentDate == nil
    && event.amount == nil && event.currency == nil
}

func changeSecurityNote(
  _ mutation: SecurityNoteMutation, securityId: String, original: SecurityNoteReference?,
  in document: inout PortfolioDocument
) throws {
  guard let security = document.securities.firstIndex(where: { $0.id == securityId }) else {
    throw ViewInputError(L10n.text("Dieses Wertpapier wurde inzwischen entfernt."))
  }
  var events = document.securities[security].events ?? []
  if let original {
    guard isEditableSecurityNote(original.event), events.indices.contains(original.index),
      events[original.index] == original.event
    else { throw ViewInputError(L10n.text("Die Notiz wurde inzwischen geändert oder ist schreibgeschützt.")) }
  }
  switch mutation {
  case .save(let date, let message):
    let text = WorkbenchFormat.trimmed(message)
    guard !text.isEmpty else { throw ViewInputError(L10n.text("Gib eine Notiz ein.")) }
    guard let day = WorkbenchFormat.day(date), WorkbenchFormat.iso(day) == date else {
      throw ViewInputError(L10n.text("Gib ein gültiges Datum ein."))
    }
    if let original {
      events[original.index].date = date
      events[original.index].details = text
    } else {
      events.append(SecurityEvent(date: date, type: "NOTE", details: text))
    }
  case .remove:
    guard let original else { throw ViewInputError(L10n.text("Diese Notiz fehlt.")) }
    events.remove(at: original.index)
  }
  document.securities[security].events = events.isEmpty ? nil : events
}
