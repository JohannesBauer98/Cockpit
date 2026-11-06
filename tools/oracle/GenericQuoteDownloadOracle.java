import java.io.IOException;
import java.nio.file.*;
import java.time.LocalDate;
import java.util.*;
import com.google.gson.*;
import name.abuchen.portfolio.model.*;
import name.abuchen.portfolio.online.QuoteFeedData;
import name.abuchen.portfolio.online.impl.*;
import name.abuchen.portfolio.util.Pair;

/** Only transport is substituted; original URL iteration, parsing and merging run unchanged. */
public class GenericQuoteDownloadOracle {
    static class Transport {
        final JsonObject pages; final List<String> requests=new ArrayList<>();
        Transport(JsonObject pages) { this.pages=pages; }
        String get(String url) throws IOException {
            requests.add(url);
            if(requests.size()>150) throw new IllegalStateException("Unbounded original fixture");
            if(!pages.has(url)||pages.get(url).isJsonNull()) throw new IOException("Synthetic missing page");
            return pages.get(url).getAsString();
        }
    }
    static class HTML extends HTMLTableQuoteFeed {
        final Transport transport; HTML(Transport t) {transport=t;}
        @Override protected Pair<String,List<LatestSecurityPrice>> parseFromURL(String url,boolean raw,QuoteFeedData data) {
            try { var body=transport.get(url); return new Pair<>(body,parseFromHTML(body,data)); }
            catch(IOException e) { data.addError(e); return new Pair<>("",List.of()); }
        }
    }
    static class JSONFeed extends GenericJSONQuoteFeed {
        final Transport transport; JSONFeed(Transport t) {transport=t;}
        @Override public String getJson(String url) throws IOException {return transport.get(url);}
    }
    public static void main(String[] args) throws Exception {
        Locale.setDefault(Locale.GERMAN);
        var input=JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonObject();
        var output=new ArrayList<Object>();
        for(var item:input.getAsJsonArray("cases")) {
            var spec=item.getAsJsonObject(); var s=new Security(); s.setCurrencyCode("EUR");
            s.setIsin("DE0000000001"); s.setTickerSymbol("TEST");
            s.setFeedURL(spec.get("template").getAsString());
            if(spec.has("history")) for(var date:spec.getAsJsonArray("history")) s.addPrice(new SecurityPrice(LocalDate.parse(date.getAsString()),100000000));
            if(spec.has("properties")) for(var entry:spec.getAsJsonObject("properties").entrySet()) s.setPropertyValue(SecurityProperty.Type.FEED,entry.getKey(),entry.getValue().getAsString());
            var t=new Transport(spec.getAsJsonObject("pages")); QuoteFeedData data;
            boolean preview=spec.has("preview")&&spec.get("preview").getAsBoolean();
            if(spec.get("format").getAsString().equals("html")) { var feed=new HTML(t);data=preview?feed.previewHistoricalQuotes(s):feed.getHistoricalQuotes(s,false); }
            else {var feed=new JSONFeed(t);data=preview?feed.previewHistoricalQuotes(s):feed.getHistoricalQuotes(s,false);}
            var quotes=new ArrayList<Object>();
            for(var p:data.getLatestPrices()) quotes.add(Map.of("date",p.getDate().toString(),"value",Long.toString(p.getValue()),"high",Long.toString(p.getHigh()),"low",Long.toString(p.getLow()),"volume",Long.toString(p.getVolume())));
            output.add(Map.of("id",spec.get("id").getAsString(),"requests",t.requests,"quotes",quotes,"errors",data.getErrors().stream().map(Object::toString).toList()));
        }
        System.out.println(new GsonBuilder().create().toJson(Map.of("cases",output,"localToday",LocalDate.now().toString(),"network",false)));
    }
}
