import Foundation
import PortfolioCore

/// Ergänzt ausschließlich zuvor nicht modellierte optionale Metadaten aus dem eingebetteten XML.
/// Vorhandene Werte, einschließlich ausdrücklich geleerter Sammlungen, bleiben autoritativ.
public func hydrateLegacyMetadata(_ document: PortfolioDocument) throws -> PortfolioDocument {
    guard let xml = document.rawXml,
          document.portfolioGroups == nil || document.properties == nil || document.securityAttributeDefinitions == nil || document.securities.contains(where: { $0.typedAttributes == nil }) else { return document }
    return hydrateLegacyMetadata(document, original: try parsePortfolioXML(xml))
}

func hydrateLegacyMetadata(_ document: PortfolioDocument, original: PortfolioDocument) -> PortfolioDocument {
    var result = document
    if result.portfolioGroups == nil { result.portfolioGroups = original.portfolioGroups }
    if result.properties == nil { result.properties = original.properties }
    if result.securityAttributeDefinitions == nil { result.securityAttributeDefinitions = original.securityAttributeDefinitions }
    let securities = Dictionary(original.securities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    for index in result.securities.indices where result.securities[index].typedAttributes == nil {
        result.securities[index].typedAttributes = securities[result.securities[index].id]?.typedAttributes
    }
    return result
}
