import java.nio.file.Files;
import java.nio.file.Path;
import java.lang.reflect.InvocationTargetException;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import com.google.gson.GsonBuilder;
import com.google.gson.JsonParser;
import org.json.simple.JSONObject;
import org.json.simple.JSONArray;
import org.json.simple.JSONValue;
import name.abuchen.portfolio.model.*;
import name.abuchen.portfolio.online.SecuritySearchProvider.ResultItem;

/** Calls unchanged original parser methods and result-to-Security conversion, without HTTP. */
public final class SearchProviderOracle {
    private static Object latest(Security security) {
        var price=security.getLatest(); if(price==null)return null;
        var row=new LinkedHashMap<String,Object>();row.put("date",price.getDate().toString());
        row.put("value",Long.toString(price.getValue()));row.put("high",Long.toString(price.getHigh()));
        row.put("low",Long.toString(price.getLow()));row.put("volume",Long.toString(price.getVolume()));return row;
    }
    private static Object result(ResultItem item) {
        var row=new LinkedHashMap<String,Object>();row.put("feedId",item.getFeedId());row.put("symbol",item.getSymbol());
        row.put("name",item.getName());row.put("currencyCode",item.getCurrencyCode());row.put("isin",item.getIsin());
        row.put("wkn",item.getWkn());row.put("exchange",item.getExchange());row.put("securityType",item.getType());
        var client=new Client();client.setBaseCurrency("EUR");var security=item.create(client);
        var created=new LinkedHashMap<String,Object>();created.put("currency",security.getCurrencyCode());
        created.put("feed",security.getFeed());created.put("latestFeed",security.getLatestFeed());
        created.put("ticker",security.getTickerSymbol());created.put("name",security.getName());
        created.put("isin",security.getIsin());created.put("wkn",security.getWkn());created.put("latest",latest(security));
        var properties=new LinkedHashMap<String,String>();security.getProperties().filter(p->p.getType()==SecurityProperty.Type.FEED).forEach(p->properties.put(p.getName(),p.getValue()));
        created.put("feedProperties",properties);row.put("createdSecurity",created);return row;
    }
    @SuppressWarnings("unchecked")
    public static void main(String[] args) throws Exception {
        Locale.setDefault(Locale.GERMAN);
        var cases=new ArrayList<Object>();
        for(var element:JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonObject().getAsJsonArray("cases")) {
            var spec=element.getAsJsonObject();var row=new LinkedHashMap<String,Object>();
            String provider=spec.get("provider").getAsString(), body=spec.get("body").getAsString();
            row.put("id",spec.get("id").getAsString());row.put("provider",provider);
            var answers=new ArrayList<ResultItem>();
            try {
                if(provider.equals("TWELVEDATA")) {
                    var type=Class.forName("name.abuchen.portfolio.online.impl.TwelveDataSearchProvider");
                    var method=type.getDeclaredMethod("extract",List.class,String.class);method.setAccessible(true);
                    method.invoke(type.getConstructor().newInstance(),answers,body);
                } else if(provider.equals("LEEWAY")) {
                    var type=Class.forName("name.abuchen.portfolio.online.impl.LeewaySearchProvider");
                    var method=type.getDeclaredMethod("extract",String.class);method.setAccessible(true);
                    answers.addAll((List<ResultItem>)method.invoke(type.getConstructor().newInstance(),body));
                } else if(provider.equals("COINGECKO")) {
                    var type=Class.forName("name.abuchen.portfolio.online.impl.CoinGeckoQuoteFeed");
                    var parse=type.getDeclaredMethod("extractCoins",String.class);parse.setAccessible(true);
                    var filter=Class.forName("name.abuchen.portfolio.online.impl.CoinGeckoSearchProvider").getDeclaredMethod("filter",List.class,String.class);filter.setAccessible(true);
                    answers.addAll((List<ResultItem>)filter.invoke(null,parse.invoke(null,body),spec.get("query").getAsString()));
                } else {
                    String className=switch(provider) {
                        case "FINNHUB-CANDLE" -> "FinnhubSearchProvider";
                        case "EODHISTORICALDATA" -> "EODHistoricalDataSearchProvider";
                        case "DIVVYDIARY" -> "DivvyDiarySearchProvider";
                        default -> throw new IllegalArgumentException(provider);
                    };
                    var method=Class.forName("name.abuchen.portfolio.online.impl."+className+"$Result").getDeclaredMethod("from",JSONObject.class);method.setAccessible(true);
                    Object json=JSONValue.parse(body);
                    var items=new ArrayList<Object>();
                    if(provider.equals("DIVVYDIARY")) items.add(json);
                    else if(provider.equals("FINNHUB-CANDLE")) items.addAll((JSONArray)((JSONObject)json).get("result"));
                    else items.addAll((JSONArray)json);
                    for(var item:items) if(item instanceof JSONObject object) {
                        var optional=(Optional<?>)method.invoke(null,object);
                        if(optional.isPresent())answers.add((ResultItem)optional.get());
                    }
                }
                row.put("results",answers.stream().map(SearchProviderOracle::result).toList());
            } catch(Exception error) {
                Throwable cause=error instanceof InvocationTargetException?((InvocationTargetException)error).getCause():error;
                row.put("error",cause.getClass().getSimpleName());
            }
            cases.add(row);
        }
        var output=new LinkedHashMap<String,Object>();output.put("cases",cases);output.put("network",false);
        var fixture=JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonObject();
        if(fixture.has("isins")) {
            var validations=new ArrayList<Object>();
            for(var value:fixture.getAsJsonArray("isins")) {
                String isin=value.isJsonNull()?null:value.getAsString();
                var row=new LinkedHashMap<String,Object>();row.put("isin",isin);row.put("valid",name.abuchen.portfolio.util.Isin.isValid(isin));validations.add(row);
            }
            output.put("isinValidation",validations);
        }
        output.put("scope","Original parser/filter/result.create methods; no authenticated HTTP or search aggregation claim");
        System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output));
    }
}
