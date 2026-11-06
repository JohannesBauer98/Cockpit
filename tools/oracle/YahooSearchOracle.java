import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.Locale;
import com.google.gson.GsonBuilder;
import com.google.gson.JsonParser;
import name.abuchen.portfolio.online.impl.YahooSearchProvider;
import name.abuchen.portfolio.util.WebAccess;

/** Executes the actual original two-endpoint search and aggregation, without network. */
public class YahooSearchOracle {
    public static void main(String[] args) throws Exception {
        Locale.setDefault(Locale.GERMAN);
        var input=JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonObject();
        var cases=new ArrayList<Object>();
        for(var item:input.getAsJsonArray("cases")) {
            var spec=item.getAsJsonObject();
            WebAccess.fixture(spec.get("lookup").getAsString(),spec.get("symbols").getAsString());
            var rows=new ArrayList<Object>(); boolean more=false;
            for(var result:new YahooSearchProvider().search(spec.get("query").getAsString())) {
                if(result.getSymbol()==null) { more=true; continue; }
                var row=new LinkedHashMap<String,Object>();
                row.put("provider",result.getFeedId()); row.put("symbol",result.getSymbol());
                row.put("name",result.getName()); row.put("currency",result.getCurrencyCode());
                row.put("isin",result.getIsin()); row.put("wkn",result.getWkn());
                row.put("exchange",result.getExchange()); row.put("securityType",result.getType());
                rows.add(row);
            }
            var output=new LinkedHashMap<String,Object>(); output.put("id",spec.get("id").getAsString());
            output.put("results",rows); output.put("moreResultsAvailable",more);
            output.put("requests",WebAccess.requests()); cases.add(output);
        }
        var output=new LinkedHashMap<String,Object>();
        output.put("method","YahooSearchProvider.search (unchanged provider/parser bytecode; fixture-only WebAccess)");
        output.put("cases",cases); output.put("network",false); output.put("errors",java.util.List.of());
        System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output));
    }
}
