import java.nio.file.*;
import java.util.*;
import com.google.gson.GsonBuilder;
import name.abuchen.portfolio.model.*;
import name.abuchen.portfolio.datatransfer.*;
import name.abuchen.portfolio.datatransfer.pdf.*;
import name.abuchen.portfolio.datatransfer.ibflex.IBFlexStatementExtractor;

/** Originalparser aus dem installierten PP-JAR, keine Workbench-Regeln. */
public class PdfOracle {
    public static void main(String[] args) throws Exception {
        var outputs = new ArrayList<Object>();
        for (int n = 1; n < args.length; n++) {
            var client = new Client();
            Extractor extractor = switch(args[0]) {
                case "traderepublic" -> new TradeRepublicPDFExtractor(client);
                case "scalablecapital" -> new ScalableCapitalPDFExtractor(client);
                case "baaderbank" -> new BaaderBankPDFExtractor(client);
                case "ingdiba" -> new INGDiBaPDFExtractor(client);
                case "dkb" -> new DkbPDFExtractor(client);
                case "comdirect" -> new ComdirectPDFExtractor(client);
                case "consorsbank" -> new ConsorsbankPDFExtractor(client);
                case "sbroker" -> new SBrokerPDFExtractor(client);
                case "ibflex" -> new IBFlexStatementExtractor(client);
                default -> throw new IllegalArgumentException("Unbekannte Bank");
            };
            var errors = new ArrayList<Exception>();
            var path = Path.of(args[n]);
            var input = args[0].equals("ibflex") ? List.of(new Extractor.InputFile(path.toFile())) : PDFInputFile.createTestCase(path.getFileName().toString(), new String(Files.readAllBytes(path), java.nio.charset.StandardCharsets.UTF_8));
            var items = extractor.extract(input, errors);
            var transactions = new ArrayList<Object>();
            for (var item : items) {
                List<Transaction> subjects;
                if (item.getSubject() instanceof BuySellEntry entry) subjects = List.of(entry.getPortfolioTransaction());
                else if (item.getSubject() instanceof AccountTransferEntry entry) subjects = List.of(entry.getSourceTransaction(), entry.getTargetTransaction());
                else if (item.getSubject() instanceof Transaction entry) subjects = List.of(entry);
                else continue;
                for (Transaction tx : subjects) {
                String type = tx instanceof AccountTransaction account ? account.getType().name() : ((PortfolioTransaction) tx).getType().name();
                var row = new LinkedHashMap<String,Object>();
                row.put("type", type); row.put("date", tx.getDateTime().toString()); row.put("currency", tx.getCurrencyCode());
                row.put("amount", Long.toString(tx.getAmount())); row.put("shares", Long.toString(tx.getShares()));
                row.put("fees", Long.toString(tx.getUnitSum(Transaction.Unit.Type.FEE).getAmount())); row.put("taxes", Long.toString(tx.getUnitSum(Transaction.Unit.Type.TAX).getAmount()));
                row.put("isin", tx.getSecurity() == null ? null : tx.getSecurity().getIsin());
                row.put("wkn", tx.getSecurity() == null ? null : tx.getSecurity().getWkn());
                row.put("securityCurrency", tx.getSecurity() == null ? null : tx.getSecurity().getCurrencyCode());
                row.put("units", tx.getUnits().map(unit -> {
                    var values = new LinkedHashMap<String,Object>();
                    values.put("type", unit.getType().name()); values.put("currency", unit.getAmount().getCurrencyCode()); values.put("amount", Long.toString(unit.getAmount().getAmount()));
                    values.put("forexCurrency", unit.getForex() == null ? null : unit.getForex().getCurrencyCode()); values.put("forexAmount", unit.getForex() == null ? null : Long.toString(unit.getForex().getAmount()));
                    values.put("exchangeRate", unit.getExchangeRate() == null ? null : unit.getExchangeRate().toPlainString());
                    return values;
                }).toList());
                var gross = tx.getUnit(Transaction.Unit.Type.GROSS_VALUE);
                if (gross.isPresent()) {
                    var unit = gross.get();
                    row.put("grossValue", Long.toString(unit.getAmount().getAmount()));
                    row.put("forexGrossValue", unit.getForex() == null ? null : Long.toString(unit.getForex().getAmount()));
                    row.put("forexCurrency", unit.getForex() == null ? null : unit.getForex().getCurrencyCode());
                    row.put("exchangeRate", unit.getExchangeRate() == null ? null : unit.getExchangeRate().toPlainString());
                }
                row.put("failure", item.getFailureMessage()); transactions.add(row);
                }
            }
            outputs.add(Map.of("file", path.getFileName().toString(), "transactions", transactions, "errors", errors.stream().map(Exception::toString).toList()));
        }
        System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(outputs));
    }
}
