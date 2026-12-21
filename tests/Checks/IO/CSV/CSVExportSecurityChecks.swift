import PortfolioCore
import PortfolioIO

func runCSVExportSecurityChecks() throws -> Int {
    let dangerousNotes = [
        "=WEBSERVICE(\"https://example.invalid\")",
        "+SUM(1,1)",
        "-1+1",
        "@SUM(1,1)",
        "\t=1+1",
        "\r=1+1",
        " \u{200b}=HYPERLINK(\"https://example.invalid\")",
    ]
    let dangerousOwner = " \u{200d}+OWNER()"
    let dangerousSecurity = "\u{feff}@SECURITY()"
    var document = PortfolioDocument(
        securities: [
            Security(id: "dangerous", name: dangerousSecurity, currency: "EUR"),
            Security(id: "safe", name: "Growth; \"Fund\"", currency: "EUR"),
        ],
        accounts: [
            Account(id: "dangerous", name: dangerousOwner, currency: "EUR"),
            Account(id: "safe", name: "O'Brien", currency: "EUR"),
        ])
    document.transactions = dangerousNotes.enumerated().map { index, note in
        Transaction(
            id: "dangerous-\(index)", ownerType: "account", ownerId: "dangerous",
            type: "DIVIDENDS", date: "2025-01-01", amount: "10", currency: "EUR", shares: "0",
            securityId: "dangerous", note: note)
    } + [
        Transaction(
            id: "safe", ownerType: "account", ownerId: "safe", type: "SELL",
            date: "2025-02-02", amount: "-12.5", currency: "EUR", shares: "-2",
            securityId: "safe", note: "ordinary note")
    ]

    let rows = try readCSV(exportCSV(document), delimiter: ";")
    try require(
        rows.count == dangerousNotes.count + 2 && rows.allSatisfy { $0.count == 8 },
        "Transaction CSV preserves its header and eight-column row structure")
    let dangerousRows = Array(rows.dropFirst().prefix(dangerousNotes.count))
    try require(
        zip(dangerousRows, dangerousNotes).allSatisfy { row, note in row[7] == "'" + note },
        "Transaction CSV neutralizes direct, control-prefixed, and concealed formula notes")
    try require(
        dangerousRows.allSatisfy { $0[2] == "'" + dangerousOwner && $0[3] == "'" + dangerousSecurity },
        "Transaction CSV neutralizes concealed formula owner and security names")
    try require(
        rows.last == ["2025-02-02", "SELL", "O'Brien", "Growth; \"Fund\"", "-12.5", "EUR", "-2", "ordinary note"],
        "Transaction CSV preserves ordinary quoted text and negative typed numeric fields")
    return 4
}
