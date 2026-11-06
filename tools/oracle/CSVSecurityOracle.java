import java.nio.file.*;
import java.util.*;
import com.google.gson.*;
import name.abuchen.portfolio.datatransfer.*;
import name.abuchen.portfolio.datatransfer.actions.InsertAction;
import name.abuchen.portfolio.datatransfer.csv.*;
import name.abuchen.portfolio.datatransfer.csv.CSVImporter.*;
import name.abuchen.portfolio.model.*;
public class CSVSecurityOracle {
 public static void main(String[] args)throws Exception {
  Locale.setDefault(Locale.GERMANY);
  var cases=JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonArray(); var output=new ArrayList<Object>();
  for(var value:cases){var c=value.getAsJsonObject();var client=new Client();
   if(c.has("baseCurrency"))client.setBaseCurrency(c.get("baseCurrency").getAsString());
   if(c.has("existing")){var e=c.getAsJsonObject("existing");var s=new Security();s.setName(e.get("name").getAsString());s.setIsin(e.get("isin").getAsString());s.setCurrencyCode(e.get("currency").getAsString());s.setTickerSymbol(e.get("ticker").getAsString());s.setFeed(e.get("feed").getAsString());s.setNote(e.get("note").getAsString());client.addSecurity(s);}
   if(c.has("additional")) for(var value2:c.getAsJsonArray("additional")){var e=value2.getAsJsonObject();var s=new Security();s.setName(e.get("name").getAsString());s.setIsin(e.get("isin").getAsString());s.setCurrencyCode(e.get("currency").getAsString());s.setTickerSymbol(e.get("ticker").getAsString());s.setFeed(e.get("feed").getAsString());s.setNote(e.get("note").getAsString());client.addSecurity(s);}
   var attrTypes = new ArrayList<AttributeType>();
   if(c.has("attributes")) for(var spec:c.getAsJsonArray("attributes")) {var a=spec.getAsJsonObject();var t=new AttributeType(a.get("id").getAsString());t.setName(a.get("name").getAsString());t.setColumnLabel(a.get("name").getAsString());t.setTarget(Security.class);if(a.get("kind").getAsString().equals("date")){t.setType(java.time.LocalDate.class);t.setConverter(AttributeType.DateConverter.class);}else{t.setType(LimitPrice.class);t.setConverter(AttributeType.LimitPriceConverter.class);}client.getSettings().addAttributeType(t);attrTypes.add(t);}
   var ctor=Class.forName("name.abuchen.portfolio.datatransfer.csv.CSVSecurityExtractor").getDeclaredConstructor(Client.class);ctor.setAccessible(true);var extractor=(CSVExtractor)ctor.newInstance(client);var columns=new LinkedHashMap<String,Column>();var fields=new ArrayList<Object>();int i=0;
   for(var f:extractor.getFields()){var cc=Column.class.getDeclaredConstructor(int.class,String.class);cc.setAccessible(true);var col=cc.newInstance(i++,f.getName());col.setField(f);if(f instanceof DateField)col.setFormat(f.textToFormat("yyyy-MM-dd"));else if(f instanceof AmountField)col.setFormat(f.textToFormat("0,000.00"));else if(!(f instanceof EnumField)&&!f.getAvailableFieldFormats().isEmpty())col.setFormat(f.getAvailableFieldFormats().get(0));columns.put(f.getCode(),col);fields.add(Map.of("code",f.getCode(),"name",f.getName()));}
   var data=new ArrayList<String[]>();for(var r:c.getAsJsonArray("rows")){var map=r.getAsJsonObject();var row=new String[i];Arrays.fill(row,"");for(var col:columns.entrySet())if(map.has(col.getKey()))row[col.getValue().getColumnIndex()]=map.get(col.getKey()).getAsString();data.add(row);}
   var errors=new ArrayList<Exception>();var result=new LinkedHashMap<String,Object>();result.put("id",c.get("id").getAsString());result.put("fields",fields);
   try {var items=extractor.extract(0,data,columns,errors);var status=new ArrayList<Object>();for(var item:items){var entry=new LinkedHashMap<String,Object>();entry.put("item",item.getClass().getSimpleName());entry.put("failure",item.getFailureMessage());if(!item.isFailure()){var res=item.apply(new InsertAction(client),null);entry.put("status",res.getCode().name());}status.add(entry);}result.put("items",status);}catch(Exception e){errors.add(e);}
   var securities=new ArrayList<Object>();for(var s:client.getSecurities()){var a=new LinkedHashMap<String,Object>();a.put("name",s.getName());a.put("isin",s.getIsin());a.put("wkn",s.getWkn());a.put("ticker",s.getTickerSymbol());a.put("currency",s.getCurrencyCode());a.put("feed",s.getFeed());a.put("note",s.getNote());var attrs=new LinkedHashMap<String,Object>();for(var t:attrTypes){var v=s.getAttributes().get(t);if(v instanceof java.time.LocalDate d)attrs.put(t.getId(),Map.of("kind","date","date",d.toString()));else if(v instanceof LimitPrice l)attrs.put(t.getId(),Map.of("kind","limit","operator",l.getRelationalOperator().name(),"value",Long.toString(l.getValue())));}a.put("attributes",attrs);a.put("prices",s.getPrices().stream().map(p->Map.of("date",p.getDate().toString(),"value",Long.toString(p.getValue()))).toList());securities.add(a);}result.put("securities",securities);result.put("errors",errors.stream().map(Exception::toString).toList());output.add(result);
  }
  System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(output));
 }
}
