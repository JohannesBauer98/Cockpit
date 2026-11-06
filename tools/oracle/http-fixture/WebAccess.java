package name.abuchen.portfolio.util;

import java.io.IOException;
import java.net.URISyntaxException;
import java.util.LinkedHashMap;
import java.util.Map;

/** Test-only transport replacement. Contains no quote parsing and cannot access a network. */
public final class WebAccess {
    private static String expectedHost, expectedPath, response;
    private static Map<String, String> parameters;
    private static int calls;
    private final String host, path;
    public static final class WebAccessException extends IOException {
        private static final long serialVersionUID = 1L;
        private final int status;
        public WebAccessException(String message, int status) { super(message); this.status = status; }
        public int getHttpErrorCode() { return status; }
    }
    public static void fixture(String expectedHost, String expectedPath, String response) {
        WebAccess.expectedHost = expectedHost;
        WebAccess.expectedPath = expectedPath;
        WebAccess.response = response;
        WebAccess.parameters = new LinkedHashMap<>();
        calls = 0;
    }
    public static int calls() { return calls; }
    public static Map<String, String> parameters() { return Map.copyOf(parameters); }
    public WebAccess(String host, String path) { this.host = host; this.path = path; }
    public WebAccess addParameter(String key, String value) { parameters.put(key, value); return this; }
    public String getURL() throws URISyntaxException { return "https://offline.invalid" + path; }
    public String get() throws IOException {
        if (!host.equals(expectedHost) || !path.equals(expectedPath) || calls != 0 || response == null)
            throw new IOException("Unexpected fixture request");
        calls++;
        return response;
    }
}
