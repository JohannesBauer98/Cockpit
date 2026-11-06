import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import com.google.gson.GsonBuilder;
import com.google.gson.JsonParser;
import name.abuchen.portfolio.model.*;
import name.abuchen.portfolio.online.QuoteFeedData;
import name.abuchen.portfolio.online.impl.FinnhubQuoteFeed;
import name.abuchen.portfolio.online.impl.QuandlQuoteFeed;
import name.abuchen.portfolio.util.WebAccess;

/** Runs unchanged original PP quote classes with only their HTTP transport replaced. */
public final class ProviderResponseOracle {
    private static Object quote(LatestSecurityPrice p) {
        var result = new LinkedHashMap<String,String>();
        result.put("date",p.getDate().toString());result.put("value",Long.toString(p.getValue()));
        result.put("high",Long.toString(p.getHigh()));result.put("low",Long.toString(p.getLow()));result.put("volume",Long.toString(p.getVolume()));return result;
    }
    public static void main(String[] args) throws Exception {
        var cases = new ArrayList<Object>();
        for (var element : JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonObject().getAsJsonArray("cases")) {
            var spec = element.getAsJsonObject();
            String provider = spec.get("provider").getAsString(), mode = spec.get("mode").getAsString();
            var security = new Security("Offline fixture", "USD");security.setTickerSymbol("AAPL");
            security.addPrice(new SecurityPrice(LocalDate.of(2025,1,1),100000000L));
            var prices = new ArrayList<LatestSecurityPrice>(); var data = new QuoteFeedData();String method;
            if (provider.equals("FINNHUB-CANDLE")) {
                var feed = new FinnhubQuoteFeed();feed.setApiKey("offline-fixture-token");
                WebAccess.fixture("finnhub.io", mode.equals("latest")?"/api/v1/quote":"/api/v1/stock/candle",spec.get("body").getAsString());
                if (mode.equals("latest")) feed.getLatestQuote(security).ifPresent(prices::add);
                else {data = feed.getHistoricalQuotes(security,false);prices.addAll(data.getLatestPrices());}
                method = "FinnhubQuoteFeed." + (mode.equals("latest")?"getLatestQuote":"getHistoricalQuotes");
            } else if (provider.equals("QUANDL-DATASETS")) {
                var feed = new QuandlQuoteFeed();feed.setApiKey("offline-fixture-token");
                security.setPropertyValue(SecurityProperty.Type.FEED,"QUANDLCODE","FIXTURE/TEST");
                if(spec.has("closeColumn")) security.setPropertyValue(SecurityProperty.Type.FEED,"QUANDLCLOSE",spec.get("closeColumn").getAsString());
                WebAccess.fixture("www.quandl.com","/api/v3/datasets/FIXTURE/TEST/data.json",spec.get("body").getAsString());
                if(mode.equals("latest")) feed.getLatestQuote(security).ifPresent(prices::add);
                else {data=feed.getHistoricalQuotes(security,false);prices.addAll(data.getLatestPrices());}
                method = "QuandlQuoteFeed." + (mode.equals("latest")?"getLatestQuote":"getHistoricalQuotes");
            } else throw new IllegalArgumentException(provider);
            if(WebAccess.calls()!=1) throw new IllegalStateException("Original provider did not use exactly one fixture response");
            var row = new LinkedHashMap<String,Object>();row.put("id",spec.get("id").getAsString());row.put("provider",provider);row.put("mode",mode);row.put("method",method);row.put("quotes",prices.stream().map(ProviderResponseOracle::quote).toList());row.put("parameters",WebAccess.parameters());row.put("errors",data.getErrors().stream().map(Exception::toString).toList());cases.add(row);
        }
        var output=new LinkedHashMap<String,Object>();output.put("cases",cases);output.put("network",false);output.put("transport","Test-only WebAccess replacement; provider classes and numerical helpers loaded unchanged from original PP JAR");output.put("errors",java.util.List.of());
        System.out.println(new GsonBuilder().setPrettyPrinting().create().toJson(output));
    }
}
