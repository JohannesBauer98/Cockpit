import java.util.*;
import com.google.gson.*;
import name.abuchen.portfolio.online.QuoteFeedData;
import name.abuchen.portfolio.online.impl.GenericJSONQuoteFeed;
import name.abuchen.portfolio.model.LatestSecurityPrice;

public class JsonUnicodeOracle {
    public static void main(String[] args) throws Exception {
        String body = """
          {"rows":[
            {"date":"2025-01-01","close":10,"x":"é","é":7,"city":"München"},
            {"date":"2025-01-02","close":20,"x":"é","é":8,"city":"Zürich"},
            {"date":"2025-01-03","close":30,"x":"😀","日本":"はい"},
            {"date":"2025-01-04","close":40,"x":"","Währung":"EUR"},
            {"date":"2025-01-05","close":50,"x":"Straße"},
            {"date":"2025-01-06","close":60,"x":"中文"},
            {"date":"2025-01-07","close":70,"x":"line\\nbreak"},
            {"date":"2025-01-08","close":80,"x":"\\u00e9"}
          ]}
          """;
        String[] filters = {
          "@.x == 'é'", "@.x == 'é'", "@.x != 'é'", "@.x == '😀'",
          "@.x < ''", "@.x > ''", "@.x >= 'é'", "@.x <= 'é'",
          "@['é'] == 7", "@['é'] == 8", "@['é']", "@['é']", "!@['é']",
          "@.city == 'München'", "@['日本'] == 'はい'", "@['Währung'] == 'EUR'",
          "@.x == '中文'", "@.x == 'Straße'", "@.x"
        };
        var method = GenericJSONQuoteFeed.class.getDeclaredMethod("parse", String.class, String.class,
            String.class, String.class, QuoteFeedData.class, Optional.class, Optional.class,
            Optional.class, Optional.class, Optional.class, Optional.class, Optional.class);
        method.setAccessible(true);
        var cases = new ArrayList<Object>();
        for (String filter : filters) {
            String base = "$.rows[?(" + filter + ")]";
            cases.add(run(method, body, base + ".date", base + ".close", filter));
        }
        String exactPath = "{\"é\":[{\"date\":\"2025-01-01\",\"close\":10,\"x\":1}]}";
        cases.add(run(method, exactPath, "$['é'][?(@.x == 1)].date", "$['é'][?(@.x == 1)].close", "projection-exact-key"));
        cases.add(run(method, exactPath, "$['é'][?(@.x == 1)].date", "$['é'][?(@.x == 1)].close", "projection-different-key"));
        String[] prefixCases = {
          "{\"rows\":1}|$.rows.x[?(@.v == 1)]|scalar-field",
          "{\"rows\":null}|$.rows.x[?(@.v == 1)]|null-field",
          "{\"rows\":1}|$.rows[0][?(@.v == 1)]|scalar-index",
          "{\"rows\":null}|$.rows[0][?(@.v == 1)]|null-index",
          "{\"rows\":[]}|$.rows[0][?(@.v == 1)]|empty-index",
          "{\"rows\":[[]]}|$.rows[2][?(@.v == 1)]|outside-index",
          "{\"rows\":[1,{\"x\":[]}]}|$.rows[*].x[?(@.v == 1)]|wildcard-scalar-field",
          "{\"rows\":[null,{\"x\":[]}]}|$.rows[*].x[?(@.v == 1)]|wildcard-null-field",
          "{\"rows\":[{\"x\":[]},{}]}|$.rows[*].x[?(@.v == 1)]|wildcard-missing-field",
          "{\"rows\":[1,[]]}|$.rows[*][0][?(@.v == 1)]|wildcard-scalar-index",
          "{\"rows\":1}|$.rows[?(@.v == 1)]|scalar-filter",
          "{\"rows\":null}|$.rows[?(@.v == 1)]|null-filter"
        };
        for (String specimen : prefixCases) {
          String[] parts = specimen.split("\\|", -1);
          cases.add(run(method, parts[0], parts[1] + ".date", parts[1] + ".close", "prefix:" + parts[2]));
        }
        String collisions = """
          {"rows":[{"date":"2025-01-01","close":10,"é":1,"é":2}]}
          """;
        for (String filter : List.of("@['é'] == 1", "@['é'] == 2")) {
            String base = "$.rows[?(" + filter + ")]";
            var result = run(method, collisions, base + ".date", base + ".close", "collision:" + filter);
            result.put("nativePolicy", "reject-canonical-key-collision"); cases.add(result);
        }
        String duplicate = """
          {"rows":[{"date":"2025-01-01","close":10,"é":1,"\\u00e9":2}]}
          """;
        cases.add(run(method, duplicate, "$.rows[?(@['é'] == 2)].date",
            "$.rows[?(@['é'] == 2)].close", "same-exact-key-last-wins"));
        System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create()
            .toJson(Map.of("method", "GenericJSONQuoteFeed.parse", "cases", cases)));
    }
    private static Map<String,Object> run(java.lang.reflect.Method method, String body,
        String datePath, String closePath, String id) throws Exception {
        var data = new QuoteFeedData();
        var values = (List<?>)method.invoke(new GenericJSONQuoteFeed(), "https://offline.invalid", body,
            datePath, closePath, data, Optional.empty(), Optional.empty(), Optional.empty(),
            Optional.empty(), Optional.empty(), Optional.empty(), Optional.empty());
        var prices = new ArrayList<Object>();
        for (Object value : values) {
            var price = (LatestSecurityPrice)value;
            prices.add(Map.of("date", price.getDate().toString(), "scaled", Long.toString(price.getValue())));
        }
        var output = new LinkedHashMap<String,Object>();
        output.put("id", id); output.put("body", body); output.put("datePath", datePath);
        output.put("closePath", closePath); output.put("prices", prices);
        output.put("errors", data.getErrors().stream().map(Exception::toString).toList());
        return output;
    }
}
