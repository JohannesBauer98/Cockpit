import java.time.LocalDate;
import java.time.Period;
import java.util.*;
import name.abuchen.portfolio.model.Security;
import name.abuchen.portfolio.model.SecurityPrice;
import name.abuchen.portfolio.model.LatestSecurityPrice;
import name.abuchen.portfolio.online.impl.variableurl.Factory;
import name.abuchen.portfolio.online.impl.variableurl.urls.*;
import name.abuchen.portfolio.online.impl.variableurl.iterators.DateIterator;
import name.abuchen.portfolio.online.impl.variableurl.macros.Today;
import com.google.gson.GsonBuilder;

public class VariableURLOracle {
  static Map<String,Object> example(String input, Security security, int limit) {
    var url=Factory.fromString(input); url.setSecurity(security);
    var result=new LinkedHashMap<String,Object>();
    result.put("input",input); result.put("type",url.getClass().getSimpleName());
    result.put("maxFailedAttempts",url.getMaxFailedAttempts());
    var iter=url.iterator();var values=new ArrayList<String>();
    while(values.size()<limit && iter.hasNext()) values.add(iter.next());
    result.put("values",values); return result;
  }
  static Map<String,Object> fixedDate(String input,String start,String stop,int step) {
    var url=Factory.fromString(input); var s=new Security(); url.setSecurity(s);
    var values=new ArrayList<String>();
    new DateIterator((DateURL)url,LocalDate.parse(start),LocalDate.parse(stop),step).forEachRemaining(values::add);
    return Map.of("input",input,"start",start,"stopExclusive",stop,"step",step,"values",values,"maxFailedAttempts",url.getMaxFailedAttempts());
  }
  public static void main(String[] args) throws Exception {
    Locale.setDefault(Locale.GERMAN);
    var now=LocalDate.now();var s=new Security();s.setIsin("LU0635178014");s.setWkn("ETF127");s.setTickerSymbol("E127");s.setCurrencyCode("EUR");
    var history=new Security();history.setCurrencyCode("EUR");history.addPrice(new SecurityPrice(LocalDate.parse("2024-02-29"),100));
    var cases=new ArrayList<Object>();
    for(String input:List.of("https://example.org/{ISIN}/{WKN}/{TICKER}/{CURRENCY}","https://example.org/{TODAY}","https://example.org/{TODAY:yyyyMMdd:-P1Y}","https://example.org/{TODAY:unixtime:-P2M}","https://example.org/{TODAY::P1W}","https://example.org/{TODAY:}","https://example.org/{TODAY::}","https://example.org/{TODAY:yyyy-MM-dd:P}","https://example.org/{TODAY:yyyy-MM-dd:P1Q}","https://example.org/{TODAY:yyyy-MM-dd:-P1M2D}","https://example.org/{TODAY:yyyy-MM-dd:--P1Y}","https://example.org/{TODAY:dd.MM.yyyy}","https://example.org/{TODAY:MMMM-yyyy}","https://example.org/{PAGE}/{PAGE}","https://example.org/{DATE:yyyy-MM}/{ISIN}","https://example.org/{DATE:yyyy}","https://example.org/{DATE:yyyy-MM-dd}","https://example.org/{DATE:yyyy-MM}/{PAGE}","https://example.org/{UNKNOWN}/{ISIN}","https://example.org/{TODAY:yyyy-MM-dd:PQ}","https://example.org/{DATE:yyyy-MM}/{DATE:yyyy}","https://example.org/{ISIN")) cases.add(example(input,s,4));
    cases.add(example("https://example.org/{DATE:yyyy-MM}",history,4));
    cases.add(example("https://example.org/{ISIN}/{WKN}/{TICKER}",new Security(),1));
    var historyCases=new ArrayList<Object>();
    for (var row:List.of(new String[]{"today", "0"},new String[]{"tomorrow","1"},new String[]{"future","3"},new String[]{"latestOnly","latest"},new String[]{"unsorted","unsorted"})) {
      var security=new Security();security.setCurrencyCode("EUR");
      if(row[1].equals("latest")) security.setLatest(new LatestSecurityPrice(now.minusMonths(4),100));
      else if(row[1].equals("unsorted")) {
        var field=Security.class.getDeclaredField("prices");field.setAccessible(true);
        @SuppressWarnings("unchecked") var prices=(List<SecurityPrice>)field.get(security);
        prices.add(new SecurityPrice(now.minusMonths(1),100));prices.add(new SecurityPrice(now.minusMonths(3),100));prices.add(new SecurityPrice(now.minusMonths(2),100));
      } else security.addPrice(new SecurityPrice(now.plusDays(Integer.parseInt(row[1])),100));
      var evidence=example("https://example.org/{DATE:yyyy-MM}",security,3);
      evidence.put("scenario",row[0]);historyCases.add(evidence);
    }
    var patternCases=new ArrayList<Object>();
    for(String pattern:List.of("yyyy-MM","yyyyMM","yyyy","yyyy''MM","yyyy-'Q'Q","yyyy-ww","yyyy-'year'-MMM","YYYY-ww","MMMM-yyyy","yyyy-MM-dd")) {
      var item=example("https://example.org/{DATE:"+pattern+"}",s,2);item.put("pattern",pattern);patternCases.add(item);
    }
    var dates=List.of(fixedDate("x/{DATE:yyyy-MM}","2024-03-31","2023-12-31",-1),fixedDate("x/{DATE:yyyy-MM}","2024-01-31","2024-05-01",1),fixedDate("x/{DATE:yyyy}","2025-01-02","2022-12-31",-1),fixedDate("x/{DATE:yyyy''MM}","2024-03-01","2023-12-31",-1),fixedDate("x/{DATE:yyyy-'Q'Q}","2024-06-30","2023-12-31",-1),fixedDate("x/{DATE:yyyy-ww}","2024-01-10","2023-12-20",-1),fixedDate("x/{DATE:yyyy-MM}/{DATE:yyyy}","2024-03-01","2023-12-31",-1),fixedDate("x/{DATE:yyyy-'year'-MMM}","2024-03-01","2023-12-31",-1));
    var period=new ArrayList<Object>();
    for(var row:List.of(new String[]{"2024-02-29","P1Y"},new String[]{"2024-03-31","-P1M"},new String[]{"2023-01-31","P1M"},new String[]{"2024-02-29","P1W"})) period.add(Map.of("date",row[0],"period",row[1],"result",LocalDate.parse(row[0]).plus(Period.parse(row[1])).toString()));
    var output=new LinkedHashMap<String,Object>(); output.put("localToday",now.toString());output.put("timezone",TimeZone.getDefault().getID());output.put("locale",Locale.getDefault().toLanguageTag()); output.put("cases",cases);output.put("historyCases",historyCases);output.put("patternCases",patternCases);output.put("fixedDateIterator",dates);output.put("periodArithmeticReference",period);
    output.put("limitations","Today.resolve and DateURL.iterator use LocalDate.now; fixedDateIterator calls original DateIterator directly; fixed Period examples call same Java LocalDate/Period primitives, not Today.resolve with an injected clock.");
    System.out.println(new GsonBuilder().serializeNulls().create().toJson(output));
  }
}
