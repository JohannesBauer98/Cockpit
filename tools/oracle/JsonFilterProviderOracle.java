import java.util.*;
import com.google.gson.*;
import name.abuchen.portfolio.online.QuoteFeedData;
import name.abuchen.portfolio.online.impl.GenericJSONQuoteFeed;
import name.abuchen.portfolio.model.LatestSecurityPrice;
public class JsonFilterProviderOracle {
  public static void main(String[] args) throws Exception {
    String body="""
    {"rows":[{"date":"2025-01-01","close":10,"x":0,"active":false},{"date":"2025-01-02","close":20,"x":1,"active":true},{"date":"2025-01-03","close":30,"x":2,"active":true},{"date":"2025-01-04","close":40,"x":"1","active":false},{"date":"2025-01-05","close":50,"x":"01","active":true},{"date":"2025-01-06","close":60,"x":null},{"date":"2025-01-07","close":70},{"date":"2025-01-08","close":80,"a]b":"yes","v":"x]y"}],"single":{"date":"2025-01-09","close":90,"x":1}}
    """;
    String[] filters={"@.x == 1","@.x == '01'","@.x != null","@.x == null","@.x","!@.x","@.x > 1","@.x == 0 || @.x == 1 && @.active == true","(@.x == 0 || @.x == 1) && @.active == true","@['a]b'] == 'yes'","@.v == 'x]y'","@.active == false","OBJECT_SELF"};
    var method=GenericJSONQuoteFeed.class.getDeclaredMethod("parse",String.class,String.class,String.class,String.class,QuoteFeedData.class,Optional.class,Optional.class,Optional.class,Optional.class,Optional.class,Optional.class,Optional.class);method.setAccessible(true);
    var cases=new ArrayList<Object>();for(String f:filters){String base=f.equals("OBJECT_SELF") ? "$.single[?(@.x == 1)]" : "$.rows[?("+f+")]";var data=new QuoteFeedData();var r=new LinkedHashMap<String,Object>();r.put("filter",f);r.put("datePath",base+".date");r.put("closePath",base+".close");
      var prices=(List<?>)method.invoke(new GenericJSONQuoteFeed(),"https://offline.invalid",body,base+".date",base+".close",data,Optional.empty(),Optional.empty(),Optional.empty(),Optional.empty(),Optional.empty(),Optional.empty(),Optional.empty());
      var values=new ArrayList<Object>();for(Object p:prices){var q=(LatestSecurityPrice)p;values.add(Map.of("date",q.getDate().toString(),"scaled",Long.toString(q.getValue())));}r.put("prices",values);r.put("errors",data.getErrors().stream().map(Exception::toString).toList());cases.add(r);}
    System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(Map.of("body",body,"cases",cases,"method","GenericJSONQuoteFeed.parse")));
  }
}
