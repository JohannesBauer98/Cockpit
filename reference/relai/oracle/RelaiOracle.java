// SPDX-License-Identifier: EPL-1.0
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import com.google.gson.GsonBuilder;
import name.abuchen.portfolio.datatransfer.pdf.PDFInputFile;
import name.abuchen.portfolio.datatransfer.pdf.RelaiPDFExtractor;
import name.abuchen.portfolio.model.BuySellEntry;
import name.abuchen.portfolio.model.Client;
import name.abuchen.portfolio.model.SecurityProperty;
import name.abuchen.portfolio.online.SecuritySearchProvider;
import name.abuchen.portfolio.online.impl.CoinGeckoQuoteFeed;
import name.abuchen.portfolio.online.impl.CoinGeckoQuoteFeed.Coin;

public class RelaiOracle
{
    public static void main(String[] args) throws IOException
    {
        var cases = new ArrayList<Object>();
        for (var arg : args)
        {
            var fixture = Path.of(arg);
            var file = fixture.getFileName().toString();
            // Use the same offline Bitcoin result as PP's TestCoinSearchProvider.
            var extractor = new RelaiPDFExtractor(new Client())
            {
                @Override
                protected List<SecuritySearchProvider> lookupCryptoProvider()
                {
                    return List.of(new SecuritySearchProvider()
                    {
                        @Override
                        public List<ResultItem> getCoins()
                        {
                            return List.of(new Coin("bitcoin", "BTC", "Bitcoin").asResultItem());
                        }
                    });
                }
            };
            var errors = new ArrayList<Exception>();
            var input = PDFInputFile.createTestCase(file, new String(Files.readAllBytes(fixture), StandardCharsets.UTF_8));
            var items = extractor.extract(input, errors);
            var transactions = new ArrayList<Object>();
            var skipped = new ArrayList<String>();
            for (var item : items)
            {
                if (item.isSkipped())
                    skipped.add(item.getTypeInformation());
                if (!(item.getSubject() instanceof BuySellEntry trade))
                    continue;
                var tx = trade.getPortfolioTransaction();
                var security = tx.getSecurity();
                var row = new LinkedHashMap<String, Object>();
                row.put("type", tx.getType().name());
                row.put("date", tx.getDateTime().toString());
                row.put("currency", tx.getCurrencyCode());
                row.put("amount", Long.toString(tx.getAmount()));
                row.put("shares", Long.toString(tx.getShares()));
                row.put("note", tx.getNote());
                row.put("source", tx.getSource());
                row.put("failure", item.getFailureMessage());
                row.put("isin", security.getIsin());
                row.put("wkn", security.getWkn());
                row.put("securityName", security.getName());
                row.put("securityCurrency", security.getCurrencyCode());
                row.put("ticker", security.getTickerSymbol());
                row.put("feed", security.getFeed());
                row.put("coinID", security.getPropertyValue(SecurityProperty.Type.FEED, CoinGeckoQuoteFeed.COINGECKO_COIN_ID).orElse(null));
                row.put("units", tx.getUnits().map(unit -> {
                    var values = new LinkedHashMap<String, Object>();
                    values.put("type", unit.getType().name());
                    values.put("currency", unit.getAmount().getCurrencyCode());
                    values.put("amount", Long.toString(unit.getAmount().getAmount()));
                    values.put("forexCurrency", unit.getForex() == null ? null : unit.getForex().getCurrencyCode());
                    values.put("forexAmount", unit.getForex() == null ? null : Long.toString(unit.getForex().getAmount()));
                    values.put("exchangeRate", unit.getExchangeRate() == null ? null : unit.getExchangeRate().toPlainString());
                    return values;
                }).toList());
                transactions.add(row);
            }
            cases.add(Map.of("file", file, "transactions", transactions, "skippedItems", skipped,
                    "errors", errors.stream().map(Exception::toString).toList()));
        }
        System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(cases));
    }
}
