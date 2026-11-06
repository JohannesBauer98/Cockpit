import Foundation
import PortfolioCore

/// Ergänzt ausschließlich zuvor nicht modellierte optionale Metadaten aus dem eingebetteten XML.
/// Vorhandene Werte, einschließlich ausdrücklich geleerter Sammlungen, bleiben autoritativ.
public func hydrateLegacyMetadata(_ document: PortfolioDocument) throws -> PortfolioDocument {
    guard let xml = document.rawXml,
          (document.chartProfilesMetadataVersion ?? 0) < 1 || document.chartProfiles == nil || (document.transactionMetadataVersion ?? 0) < 1 || document.portfolioGroupsMetadataVersion != 2 || document.portfolioGroups == nil || document.properties == nil || document.securityAttributeDefinitions == nil || document.securities.contains(where: { $0.typedAttributes == nil || ($0.latest != nil && $0.latestDetails == nil) }) else { return document }
    return hydrateLegacyMetadata(document, original: try parsePortfolioXML(xml))
}

func hydrateLegacyMetadata(_ document: PortfolioDocument, original: PortfolioDocument) -> PortfolioDocument {
    var result = document
    if result.chartProfiles == nil { result.chartProfiles = original.chartProfiles }
    result.chartProfilesMetadataVersion = 1
    if (result.transactionMetadataVersion ?? 0) < 1 {
        let transactions = Dictionary(original.transactions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for index in result.transactions.indices where result.transactions[index].ownerType == "account" && result.transactions[index].exDate == nil {
            let old = transactions[result.transactions[index].id]
            if old?.ownerType == "account" { result.transactions[index].exDate = old?.exDate }
        }
        result.transactionMetadataVersion = 1
    }
    if result.portfolioGroups == nil { result.portfolioGroups = original.portfolioGroups }
    else if result.portfolioGroupsMetadataVersion != 2 {
        let ids = Set(result.portfolioGroups?.map(\.id) ?? [])
        // Earlier readers omitted weighted configurations; only recover this previously unread subset.
        result.portfolioGroups! += (original.portfolioGroups ?? []).filter { !ids.contains($0.id) && !($0.weights ?? [:]).isEmpty }
    }
    result.portfolioGroupsMetadataVersion = 2
    if result.properties == nil { result.properties = original.properties }
    if result.securityAttributeDefinitions == nil { result.securityAttributeDefinitions = original.securityAttributeDefinitions }
    let securities = Dictionary(original.securities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    for index in result.securities.indices where result.securities[index].typedAttributes == nil {
        result.securities[index].typedAttributes = securities[result.securities[index].id]?.typedAttributes
    }
    for index in result.securities.indices where result.securities[index].latestDetails == nil && result.securities[index].latest != nil {
        let old = securities[result.securities[index].id]
        // A changed quote must not acquire stale high/low/volume from the original date.
        if result.securities[index].latest == old?.latest { result.securities[index].latestDetails = old?.latestDetails }
    }
    return result
}
