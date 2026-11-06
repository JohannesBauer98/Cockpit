package name.abuchen.portfolio.util;

import java.io.IOException;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Test-only two-response transport. Original Yahoo provider/parser bytecode is unchanged. */
public final class WebAccess {
    private static String lookup, symbols;
    private static final List<Map<String, Object>> requests = new ArrayList<>();
    private final String host, path;
    private final Map<String, String> parameters = new LinkedHashMap<>();
    public static final class WebAccessException extends IOException {
        private static final long serialVersionUID = 1L;
        public WebAccessException(String message) { super(message); }
    }
    public static void fixture(String a, String b) { lookup=a; symbols=b; requests.clear(); }
    public static List<Map<String,Object>> requests() { return List.copyOf(requests); }
    public WebAccess(String host, String path) { this.host=host; this.path=path; }
    public WebAccess addParameter(String key, String value) { parameters.put(key,value); return this; }
    public WebAccess addUserAgent(String value) { return this; }
    public String get() throws IOException {
        String expected = requests.isEmpty() ? "/v1/finance/lookup" : "/v1/finance/search";
        if (!host.equals("query2.finance.yahoo.com") || !path.equals(expected) || requests.size() >= 2)
            throw new IOException("Unexpected fixture request");
        requests.add(Map.of("host",host,"path",path,"parameters",Map.copyOf(parameters)));
        return requests.size()==1 ? lookup : symbols;
    }
}
