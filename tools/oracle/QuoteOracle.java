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
import name.abuchen.portfolio.model.LatestSecurityPrice;
import name.abuchen.portfolio.model.Client;
import name.abuchen.portfolio.model.ClientFactory;
import name.abuchen.portfolio.online.QuoteFeedData;
import name.abuchen.portfolio.online.impl.ECBDataPortalQuoteFeed;
import name.abuchen.portfolio.online.impl.EurostatHICPQuoteFeed;

/** Entwicklungsadapter: Original-PP-Kursparser und Merge; nur ECB_COMBINED_LIVE nutzt Netzwerk. */
public class QuoteOracle {
    private static Security security(String id) throws Exception {var ctor=Security.class.getDeclaredConstructor(String.class);ctor.setAccessible(true);return ctor.newInstance(id);}
    private static LatestSecurityPrice latest(com.google.gson.JsonObject p) {
        return new LatestSecurityPrice(LocalDate.parse(p.get("date").getAsString()),p.get("value").getAsLong(),p.has("high")?p.get("high").getAsLong():0,p.has("low")?p.get("low").getAsLong():0,p.has("volume")?p.get("volume").getAsLong():0);
    }
    private static Object quote(SecurityPrice p) {
        if (p == null) return null;
        var result=new LinkedHashMap<String,String>();result.put("date",p.getDate().toString());result.put("value",Long.toString(p.getValue()));
        if(p instanceof LatestSecurityPrice l){result.put("high",Long.toString(l.getHigh()));result.put("low",Long.toString(l.getLow()));result.put("volume",Long.toString(l.getVolume()));} return result;
    }
    private static Object searchRow(name.abuchen.portfolio.online.SecuritySearchProvider.ResultItem item) throws Exception {
        var row=new LinkedHashMap<String,Object>();row.put("provider",item.getFeedId());row.put("symbol",item.getSymbol());row.put("name",item.getName());row.put("currency",item.getCurrencyCode());row.put("isin",item.getIsin());row.put("wkn",item.getWkn());row.put("exchange",item.getExchange());row.put("securityType",item.getType());
        if(item.getClass().getName().contains("PortfolioPerformanceSearchProvider")){for(var name:new String[]{"url","properties"}){var field=item.getClass().getDeclaredField(name);field.setAccessible(true);row.put(name.equals("url")?"feedURL":"feedProperties",field.get(item));}}
        return row;
    }
    public static void main(String[] args) throws Exception {
        if (args.length < 1 || args.length > 2) throw new IllegalArgumentException("XML-Datei erwartet");
        String xml = Files.readString(Path.of(args[0]), StandardCharsets.UTF_8);
        if (args.length == 2 && args[1].equals("RETIRED_PROVIDER")) {
            var feed=new name.abuchen.portfolio.online.impl.PortfolioReportQuoteFeed();var subject=new Security("Offline retired fixture","EUR");var cases=new ArrayList<Object>();
            for(String mode:java.util.List.of("historical","latest","preview")){
                try{if(mode.equals("historical"))feed.getHistoricalQuotes(subject,false);else if(mode.equals("latest"))feed.getLatestQuote(subject);else feed.previewHistoricalQuotes(subject);throw new IllegalStateException("Expected retired-provider rejection");}
                catch(name.abuchen.portfolio.online.FeedConfigurationException expected){cases.add(java.util.Map.of("mode",mode,"errorClass",expected.getClass().getSimpleName(),"message",expected.getMessage()));}
            }
            var output=new LinkedHashMap<String,Object>();output.put("provider",feed.getId());output.put("cutoff",name.abuchen.portfolio.online.impl.PortfolioReportQuoteFeed.CUTOFF_DATE.toString());output.put("executionDate",LocalDate.now().toString());output.put("cases",cases);output.put("network",false);output.put("errors",java.util.List.of());System.out.println(new GsonBuilder().setPrettyPrinting().create().toJson(output));return;
        }
        if (args.length == 2 && args[1].equals("AMFI")) {
            var parser=name.abuchen.portfolio.online.impl.AMFIIndiaQuoteFeed.class.getDeclaredMethod("parse",String.class);parser.setAccessible(true);
            var funds=(java.util.List<?>)parser.invoke(new name.abuchen.portfolio.online.impl.AMFIIndiaQuoteFeed(),xml);var rows=new ArrayList<Object>();
            for(var fund:funds){var row=new LinkedHashMap<String,Object>();for(var name:new String[]{"schemeCode","isin1","isin2","price"}){var accessor=fund.getClass().getDeclaredMethod(name);accessor.setAccessible(true);Object value=accessor.invoke(fund);row.put(name,name.equals("price")?quote((LatestSecurityPrice)value):value);}rows.add(row);}
            var output=new LinkedHashMap<String,Object>();output.put("provider","AMFIINDIA");output.put("method","AMFIIndiaQuoteFeed.parse");output.put("funds",rows);output.put("errors",java.util.List.of());System.out.println(new GsonBuilder().setPrettyPrinting().create().toJson(output));return;
        }
        if (args.length == 2 && args[1].equals("LATEST_XML")) {
            var client=ClientFactory.load(new java.io.StringReader(xml));var rows=new ArrayList<Object>();
            for(var security:client.getSecurities()){var row=new LinkedHashMap<String,Object>();row.put("id",security.getUUID());row.put("latest",quote(security.getLatest()));rows.add(row);}
            var output=new LinkedHashMap<String,Object>();output.put("method","ClientFactory.load + Security.getLatest");output.put("securities",rows);output.put("errors",java.util.List.of());System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output));return;
        }
        if (args.length == 2 && args[1].equals("SECURITY_LATEST")) {
            var fixture=JsonParser.parseString(xml).getAsJsonObject();var cases=new ArrayList<Object>();var client=new Client();client.setBaseCurrency("EUR");
            for(var item:fixture.getAsJsonArray("scenarios")){
                var spec=item.getAsJsonObject();var security=security(spec.get("id").getAsString());security.setName(spec.get("id").getAsString());security.setCurrencyCode("EUR");
                for(var entry:spec.getAsJsonArray("history")){var p=entry.getAsJsonObject();security.addPrice(new SecurityPrice(LocalDate.parse(p.get("date").getAsString()),p.get("value").getAsLong()));}
                var setters=new ArrayList<Boolean>();
                for(var entry:spec.getAsJsonArray("latestSequence"))setters.add(security.setLatest(entry.isJsonNull()?null:latest(entry.getAsJsonObject())));
                if(spec.has("incomingHistory")){var incoming=new ArrayList<SecurityPrice>();for(var entry:spec.getAsJsonArray("incomingHistory")){var p=entry.getAsJsonObject();incoming.add(new SecurityPrice(LocalDate.parse(p.get("date").getAsString()),p.get("value").getAsLong()));}security.addAllPrices(incoming);}
                var result=new LinkedHashMap<String,Object>();result.put("id",security.getUUID());result.put("setterChanged",setters);result.put("latest",quote(security.getLatest()));result.put("history",security.getPrices().stream().map(QuoteOracle::quote).toList());result.put("includingLatest",security.getPricesIncludingLatest().stream().map(QuoteOracle::quote).toList());
                result.put("latestTwo",security.getLatestTwoSecurityPrices().map(pair->java.util.List.of(quote(pair.getLeft()),quote(pair.getRight()))).orElse(java.util.List.of()));
                var valuation=new LinkedHashMap<String,Object>();for(var date:fixture.getAsJsonArray("requestedDates"))valuation.put(date.getAsString(),quote(security.getSecurityPrice(LocalDate.parse(date.getAsString()))));result.put("valuation",valuation);cases.add(result);client.addSecurity(security);
            }
            var shared=security("shared-latest-reference");shared.setName("Shared latest reference");shared.setCurrencyCode("EUR");shared.setLatest(client.getSecurities().get(0).getLatest());client.addSecurity(shared);
            var temp=Files.createTempFile("pp-latest-oracle-", ".xml");String saved;
            try{ClientFactory.save(client,temp.toFile());saved=Files.readString(temp);var loaded=ClientFactory.load(Files.newBufferedReader(temp));if(loaded.getSecurities().size()!=client.getSecurities().size())throw new IllegalStateException("Original roundtrip failed");}finally{Files.deleteIfExists(temp);}
            var output=new LinkedHashMap<String,Object>();output.put("method","Security.setLatest/getSecurityPrice/getPricesIncludingLatest/getLatestTwoSecurityPrices + ClientFactory.save/load");output.put("executionDate",LocalDate.now().toString());output.put("scenarios",cases);output.put("xml",saved);output.put("errors",java.util.List.of());
            System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output));return;
        }
        if (args.length == 2 && args[1].equals("SECURITY_SEARCH")) {
            java.util.Locale.setDefault(java.util.Locale.GERMAN);
            var fixture=JsonParser.parseString(xml).getAsJsonObject();var outputCases=new ArrayList<Object>();
            for(var entry:fixture.getAsJsonArray("cases")){
                var spec=entry.getAsJsonObject();String provider=spec.get("provider").getAsString(),body=spec.get("body").getAsString();var answers=new ArrayList<name.abuchen.portfolio.online.SecuritySearchProvider.ResultItem>();
                if(provider.equals("YAHOO_LOOKUP")){
                    var method=name.abuchen.portfolio.online.impl.YahooSearchProvider.class.getDeclaredMethod("extractFrom",java.util.List.class,String.class);method.setAccessible(true);method.invoke(new name.abuchen.portfolio.online.impl.YahooSearchProvider(),answers,body);
                }else{
                    String type=provider.equals("PP")?"PortfolioPerformanceSearchProvider":"YahooSymbolSearch";
                    var method=Class.forName("name.abuchen.portfolio.online.impl."+type+"$Result").getDeclaredMethod("from",org.json.simple.JSONObject.class);method.setAccessible(true);
                    Object parsed=org.json.simple.JSONValue.parse(body);var rows=provider.equals("PP")?(org.json.simple.JSONArray)parsed:(org.json.simple.JSONArray)((org.json.simple.JSONObject)parsed).get("quotes");
                    for(Object item:rows)if(item instanceof org.json.simple.JSONObject object){var optional=(java.util.Optional<?>)method.invoke(null,object);if(optional.isPresent())answers.add((name.abuchen.portfolio.online.SecuritySearchProvider.ResultItem)optional.get());}
                }
                var flattened=new ArrayList<Object>();for(var answer:answers){if(answer.getMarkets().isEmpty())flattened.add(searchRow(answer));else for(var market:answer.getMarkets())flattened.add(searchRow(market));}
                var result=new LinkedHashMap<String,Object>();result.put("id",spec.get("id").getAsString());result.put("provider",provider);result.put("results",flattened);outputCases.add(result);
            }
            var output=new LinkedHashMap<String,Object>();output.put("method","YahooSearchProvider.extractFrom / YahooSymbolSearch.Result.from / PortfolioPerformanceSearchProvider.Result.from");output.put("locale","de");output.put("cases",outputCases);output.put("errors",java.util.List.of());System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output));return;
        }
        if (args.length == 2 && args[1].equals("PROVIDER_LATEST")) {
            var fixture=JsonParser.parseString(xml).getAsJsonObject();var results=new ArrayList<Object>();
            for(var item:fixture.getAsJsonArray("cases")){
                var spec=item.getAsJsonObject();String provider=spec.get("provider").getAsString(),body=spec.get("body").getAsString();var data=new QuoteFeedData();var prices=new ArrayList<LatestSecurityPrice>();String method;
                var security=new Security("Offline fixture",spec.has("currency")?spec.get("currency").getAsString():"EUR");security.setTickerSymbol("OFFLINE");
                if(provider.equals("YAHOO")){
                    var feed=new name.abuchen.portfolio.online.impl.YahooFinanceQuoteFeed(){@Override public String rpcLatestQuote(Security ignored){return body;}};
                    feed.getLatestQuote(security).ifPresent(prices::add);method="YahooFinanceQuoteFeed.getLatestQuote (rpcLatestQuote fixture override)";
                }else if(provider.equals("ALPHAVANTAGE")){
                    var feed=new name.abuchen.portfolio.online.impl.AlphavantageQuoteFeed(){@Override public String rpcLatestQuote(Security ignored){return body;}};feed.setApiKey("offline-fixture-no-network");
                    feed.getLatestQuote(security).ifPresent(prices::add);method="AlphavantageQuoteFeed.getLatestQuote (rpcLatestQuote fixture override)";
                }else if(provider.equals("BINANCE")){
                    var parser=Class.forName("name.abuchen.portfolio.online.impl.AbstractBinanceQuoteFeed").getDeclaredMethod("fromArray",org.json.simple.JSONArray.class);parser.setAccessible(true);var feed=new name.abuchen.portfolio.online.impl.BinanceQuoteFeed();
                    for(Object row:(org.json.simple.JSONArray)org.json.simple.JSONValue.parse(body))prices.add((LatestSecurityPrice)parser.invoke(feed,row));method="AbstractBinanceQuoteFeed.fromArray";
                }else if(provider.equals("BITFINEX") || provider.equals("MEXC")){
                    String className="name.abuchen.portfolio.online.impl."+(provider.equals("BITFINEX")?"BitfinexQuoteFeed":"MEXCQuoteFeed");
                    var klass=Class.forName(className);var parser=klass.getDeclaredMethod("fromArray",org.json.simple.JSONArray.class);parser.setAccessible(true);var feed=klass.getConstructor().newInstance();
                    for(Object row:(org.json.simple.JSONArray)org.json.simple.JSONValue.parse(body))prices.add((LatestSecurityPrice)parser.invoke(feed,row));method=klass.getSimpleName()+".fromArray";
                }else if(provider.equals("GENERIC_HTML_TABLE")){
                    java.util.Locale.setDefault(java.util.Locale.GERMAN);
                    var feed=new name.abuchen.portfolio.online.impl.HTMLTableQuoteFeed();
                    var parser=feed.getClass().getDeclaredMethod("parseFromHTML",String.class,QuoteFeedData.class);parser.setAccessible(true);
                    for(Object value:(java.util.List<?>)parser.invoke(feed,body,data))prices.add((LatestSecurityPrice)value);
                    method="HTMLTableQuoteFeed.parseFromHTML (original parser; Locale.GERMAN)";
                }else if(provider.equals("LEEWAY")){
                    var feed=new name.abuchen.portfolio.online.impl.LeewayQuoteFeed();feed.setApiKey("offline-fixture-no-network");
                    var responseClass=Class.forName("name.abuchen.portfolio.online.impl.LeewayQuoteFeed$ResponseData");var constructor=responseClass.getDeclaredConstructor();constructor.setAccessible(true);Object response=constructor.newInstance();
                    var start=responseClass.getDeclaredField("quoteStartDate");start.setAccessible(true);start.set(response,LocalDate.of(1900,1,1));var json=responseClass.getDeclaredField("json");json.setAccessible(true);json.set(response,body);
                    var cacheField=feed.getClass().getDeclaredField("cache");cacheField.setAccessible(true);Object cache=cacheField.get(feed);var put=cache.getClass().getDeclaredMethod("put",String.class,Object.class);put.setAccessible(true);put.invoke(cache,"OFFLINE",response);
                    data=feed.getHistoricalQuotes(security,false,LocalDate.of(2000,1,1));prices.addAll(data.getLatestPrices());method="LeewayQuoteFeed.getHistoricalQuotes (offline complete-response cache injection)";
                }else if(provider.equals("SIFTING")){
                    var feed=new name.abuchen.portfolio.online.impl.SiftingQuoteFeed();var parser=feed.getClass().getDeclaredMethod("extract",String.class,QuoteFeedData.class);parser.setAccessible(true);parser.invoke(feed,body,data);prices.addAll(data.getLatestPrices());method="SiftingQuoteFeed.extract";
                }else if(provider.equals("CREDITSUISSE_HTML_TABLE")){
                    var feed=new name.abuchen.portfolio.online.impl.CSQuoteFeed();var parser=feed.getClass().getDeclaredMethod("getPrice",String.class);parser.setAccessible(true);
                    for(String line:body.lines().toList())if(!line.isBlank())prices.add((LatestSecurityPrice)parser.invoke(feed,line));method="CSQuoteFeed.getPrice";
                }else if(provider.equals("GENERIC-JSON")){
                    var parser=name.abuchen.portfolio.online.impl.GenericJSONQuoteFeed.class.getDeclaredMethod("parse",String.class,String.class,String.class,String.class,QuoteFeedData.class,java.util.Optional.class,java.util.Optional.class,java.util.Optional.class,java.util.Optional.class,java.util.Optional.class,java.util.Optional.class,java.util.Optional.class);parser.setAccessible(true);
                    java.util.function.Function<String,java.util.Optional<String>> option=key->spec.has(key)?java.util.Optional.of(spec.get(key).getAsString()):java.util.Optional.empty();
                    Object output=parser.invoke(new name.abuchen.portfolio.online.impl.GenericJSONQuoteFeed(),"https://offline.invalid",body,spec.get("datePath").getAsString(),spec.get("closePath").getAsString(),data,option.apply("dateFormat"),option.apply("dateTimezone"),option.apply("dateLocale"),option.apply("lowPath"),option.apply("highPath"),option.apply("factor"),option.apply("volumePath"));
                    for(Object price:(java.util.List<?>)output)prices.add((LatestSecurityPrice)price);method="GenericJSONQuoteFeed.parse";
                }else throw new IllegalArgumentException(provider);
                var result=new LinkedHashMap<String,Object>();result.put("id",spec.get("id").getAsString());result.put("provider",provider);result.put("method",method);result.put("quotes",prices.stream().map(QuoteOracle::quote).toList());result.put("errors",data.getErrors().stream().map(Exception::toString).toList());results.add(result);
            }
            var output=new LinkedHashMap<String,Object>();output.put("cases",results);output.put("network",false);output.put("errors",java.util.List.of());System.out.println(new GsonBuilder().setPrettyPrinting().create().toJson(output));return;
        }
        if (args.length == 2 && args[1].equals("COINGECKO")) {
            var fixture = JsonParser.parseString(xml).getAsJsonObject();
            var parser = name.abuchen.portfolio.online.impl.CoinGeckoQuoteFeed.class.getDeclaredMethod("fromArray", org.json.simple.JSONArray.class);
            parser.setAccessible(true);
            var feed = new name.abuchen.portfolio.online.impl.CoinGeckoQuoteFeed();
            var array = (org.json.simple.JSONArray)org.json.simple.JSONValue.parse(fixture.get("prices").toString());
            var scenarios = new ArrayList<Object>();
            for (var zone : fixture.getAsJsonArray("timeZones")) {
                java.util.TimeZone.setDefault(java.util.TimeZone.getTimeZone(java.time.ZoneId.of(zone.getAsString())));
                var quotes = new ArrayList<Object>();
                for (Object row : array) {
                    var price = (name.abuchen.portfolio.model.LatestSecurityPrice)parser.invoke(feed, row);
                    quotes.add(java.util.Map.of("date",price.getDate().toString(),"value",Long.toString(price.getValue()),"high",Long.toString(price.getHigh()),"low",Long.toString(price.getLow()),"volume",Long.toString(price.getVolume())));
                }
                scenarios.add(java.util.Map.of("timeZone",zone.getAsString(),"quotes",quotes));
            }
            var output = new LinkedHashMap<String,Object>(); output.put("provider","COINGECKO"); output.put("method","CoinGeckoQuoteFeed.fromArray(JSONArray)"); output.put("scenarios",scenarios); output.put("errors",java.util.List.of());
            System.out.println(new GsonBuilder().setPrettyPrinting().create().toJson(output)); return;
        }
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
