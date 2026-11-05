import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.lang.reflect.InvocationTargetException;
import java.util.LinkedHashMap;
import java.util.ArrayList;
import com.google.gson.GsonBuilder;
import com.google.gson.JsonParser;
import java.time.LocalDate;
import name.abuchen.portfolio.model.Security;
import name.abuchen.portfolio.model.SecurityPrice;
import name.abuchen.portfolio.online.QuoteFeedData;
import name.abuchen.portfolio.online.impl.ECBDataPortalQuoteFeed;
import name.abuchen.portfolio.online.impl.EurostatHICPQuoteFeed;

/** Entwicklungsadapter: Original-PP-Kursparser und Merge; nur ECB_COMBINED_LIVE nutzt Netzwerk. */
public class QuoteOracle {
    public static void main(String[] args) throws Exception {
        if (args.length < 1 || args.length > 2) throw new IllegalArgumentException("XML-Datei erwartet");
        String xml = Files.readString(Path.of(args[0]), StandardCharsets.UTF_8);
        if (args.length == 2 && args[1].equals("SECURITY_MERGE")) {
            var fixture = JsonParser.parseString(xml).getAsJsonObject();
            var security = new Security();
            for (var entry : fixture.getAsJsonArray("existing")) { var p=entry.getAsJsonObject(); security.addPrice(new SecurityPrice(LocalDate.parse(p.get("date").getAsString()),p.get("value").getAsLong())); }
            var incoming = new ArrayList<SecurityPrice>();
            for (var entry : fixture.getAsJsonArray("incoming")) { var p=entry.getAsJsonObject(); incoming.add(new SecurityPrice(LocalDate.parse(p.get("date").getAsString()),p.get("value").getAsLong())); }
            boolean changed = security.addAllPrices(incoming);
            var output = new LinkedHashMap<String,Object>();
            output.put("method", "Security.addAllPrices(List<SecurityPrice>)"); output.put("changed", changed); output.put("executionDate", LocalDate.now().toString());
            output.put("quotes", security.getPrices().stream().map(p -> java.util.Map.of("date",p.getDate().toString(),"value",Long.toString(p.getValue()))).toList()); output.put("errors", java.util.List.of());
            System.out.println(new GsonBuilder().setPrettyPrinting().create().toJson(output)); return;
        }
        if (args.length == 2 && args[1].equals("ECB_COMBINED_LIVE")) {
            var fixture = JsonParser.parseString(xml).getAsJsonObject();
            String ticker = fixture.get("ticker").getAsString();
            if (!ticker.equals("€STR/EONIA")) throw new IllegalArgumentException("Combined ECB ticker required");
            var security = new Security(); security.setTickerSymbol(ticker);
            var original = new ECBDataPortalQuoteFeed().getHistoricalQuotes(security, true);
            var output = new LinkedHashMap<String,Object>();
            output.put("provider", "ECB_COMBINED_LIVE"); output.put("method", "ECBDataPortalQuoteFeed.getHistoricalQuotes(Security, true)");
            output.put("quotes", original.getPrices().stream().sorted(java.util.Comparator.comparing(SecurityPrice::getDate)).map(p -> java.util.Map.of("date",p.getDate().toString(),"value",Long.toString(p.getValue()))).toList());
            output.put("responses", original.getResponses().stream().map(r -> java.util.Map.of("url",r.getUrl(),"content",r.getContent())).toList());
            output.put("errors", original.getErrors().stream().map(Exception::toString).toList());
            System.out.println(new GsonBuilder().setPrettyPrinting().create().toJson(output)); return;
        }
        var data = new QuoteFeedData();
        boolean eurostat = args.length == 2 && args[1].equals("EUROSTAT");
        Object feed = eurostat ? new EurostatHICPQuoteFeed() : new ECBDataPortalQuoteFeed();
        var parser = feed.getClass().getDeclaredMethod("extractQuotes", String.class, QuoteFeedData.class);
        parser.setAccessible(true);
        try {
            parser.invoke(feed, xml, data);
        } catch (InvocationTargetException exception) {
            Throwable cause = exception.getCause();
            if (cause instanceof Exception original) throw original;
            throw exception;
        }
        var quotes = new ArrayList<Object>();
        for (var price : data.getPrices()) {
            var quote = new LinkedHashMap<String, String>();
            quote.put("date", price.getDate().toString());
            quote.put("value", Long.toString(price.getValue()));
            quotes.add(quote);
        }
        var output = new LinkedHashMap<String, Object>();
        output.put("provider", eurostat ? "EUROSTAT" : "ECB");
        output.put("method", feed.getClass().getSimpleName() + ".extractQuotes(String, QuoteFeedData)");
        output.put("quoteScale", "100000000");
        output.put("quotes", quotes);
        output.put("errors", data.getErrors().stream().map(Exception::toString).toList());
        System.out.println(new GsonBuilder().setPrettyPrinting().create().toJson(output));
    }
}
