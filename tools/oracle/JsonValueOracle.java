import java.util.*;
import com.google.gson.*;
import name.abuchen.portfolio.online.QuoteFeedData;
import name.abuchen.portfolio.online.impl.GenericJSONQuoteFeed;
import name.abuchen.portfolio.model.LatestSecurityPrice;
public class JsonValueOracle {
  record Input(String id,String date,String close,String high,String low,String volume,String factor) {}
  public static void main(String[] args) throws Exception {
    var items=new ArrayList<Input>();
    for(String[] a:new String[][]{{"integer","1234"},{"decimal","1234.56"},{"exponent","1e3"},{"small","0.000000015"},{"zero","0"},{"negative","-12.5"},{"tooLarge","92233720369"},{"true","true"},{"null","null"}})items.add(new Input("number-"+a[0],"\"2025-01-02\"",a[1],null,null,null,null));
    for(String x:new String[]{"1,234.56","1.234,56","1e3","1E3","1E+3","1e+3","1e-3","5E-1",".5","0.5","+1","-1","0","N/A","null","NaN",".","1 234"," 12","12 USD","12.345678905","999999999999999999999999999999"})items.add(new Input("string-"+x,"\"2025-01-02\"",new Gson().toJson(x),null,null,null,null));
    for(String f:new String[]{"0.01","-1","0","1e-3","100000000000000000000"})items.add(new Input("factor-"+f,"\"2025-01-02\"","123.45",null,null,null,f));
    for(String x:new String[]{"1.23456789499999","1.234567894999999","1.2345678949999999","1.23456789499999999","1.234567894999999999","1.234567894999999999999999999","1.2345678950000001","0.00000000499999999999999","0.00000000500000000000001"}) items.add(new Input("precision-"+x,"\"2025-01-02\"",x,null,null,null,null));
    for(String x:new String[]{"0.000000000000001","0.00000000000001","0.0000000000000000000000001","1.00000000000000","1735776000.00000","1735776000.00001","1735776000.000001","1735776000.0000001","1735776000.00000000000000001"})items.add(new Input("date-precision-"+x,x,"12",null,null,null,null));
    for(String x:new String[]{"1735776000.9","1735776000000.9","20090.9","-1.9","\"1735776000.9\"","1735776000","\"1735776000\""})items.add(new Input("date-"+x,x,"12",null,null,null,null));
    items.add(new Input("aux-null","\"2025-01-02\"","10","null","null","null",null));
    items.add(new Input("aux-na","\"2025-01-02\"","10","\"N/A\"","\"N/A\"","\"-1\"",null));
    items.add(new Input("aux-numeric","\"2025-01-02\"","10","12.5","9.5","12.9",null));
    items.add(new Input("aux-string","\"2025-01-02\"","10","\"1,234.56\"","\".5\"","\"12.5\"",null));
    items.add(new Input("aux-negative","\"2025-01-02\"","10","-2","-1","-2",null));
    var method=GenericJSONQuoteFeed.class.getDeclaredMethod("parse",String.class,String.class,String.class,String.class,QuoteFeedData.class,Optional.class,Optional.class,Optional.class,Optional.class,Optional.class,Optional.class,Optional.class);method.setAccessible(true);
    var result=new ArrayList<Object>();for(var item:items){
      String body="[{\"date\":"+item.date+",\"close\":"+item.close+(item.high==null?"":",\"high\":"+item.high+",\"low\":"+item.low+",\"volume\":"+item.volume)+"}]";
      var data=new QuoteFeedData();var row=new LinkedHashMap<String,Object>();row.put("id",item.id);row.put("body",body);row.put("factor",item.factor);row.put("aux",item.high!=null);
      try{var ctx=com.jayway.jsonpath.JsonPath.parse(body); Object dateRaw=((java.util.List<?>)ctx.read("$[*].date")).get(0);Object closeRaw=((java.util.List<?>)ctx.read("$[*].close")).get(0);row.put("dateType",dateRaw==null?"null":dateRaw.getClass().getName());row.put("closeType",closeRaw==null?"null":closeRaw.getClass().getName()); var prices=(List<?>)method.invoke(new GenericJSONQuoteFeed(),"https://offline.invalid",body,"$[*].date","$[*].close",data,Optional.empty(),Optional.empty(),Optional.empty(),item.high==null?Optional.empty():Optional.of("$[*].low"),item.high==null?Optional.empty():Optional.of("$[*].high"),Optional.ofNullable(item.factor),item.high==null?Optional.empty():Optional.of("$[*].volume"));
        var values=new ArrayList<Object>();for(Object p:prices){var q=(LatestSecurityPrice)p;values.add(Map.of("date",q.getDate().toString(),"scaled",Long.toString(q.getValue()),"high",Long.toString(q.getHigh()),"low",Long.toString(q.getLow()),"volume",Long.toString(q.getVolume())));}row.put("prices",values);row.put("errors",data.getErrors().stream().map(e->e.getClass().getSimpleName()).toList());
      }catch(Exception e){Throwable t=e instanceof java.lang.reflect.InvocationTargetException?e.getCause():e;row.put("exception",t.getClass().getName()+": "+t.getMessage());}result.add(row);
    }System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(Map.of("cases",result,"method","GenericJSONQuoteFeed.parse full offline")));
  }
}
