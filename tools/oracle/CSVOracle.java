import name.abuchen.portfolio.datatransfer.csv.CSVExtractor;
import java.util.*;
import java.nio.file.*;
import com.google.gson.*;
import name.abuchen.portfolio.model.*;
import name.abuchen.portfolio.datatransfer.Extractor;
import name.abuchen.portfolio.datatransfer.csv.CSVImporter.*;
public class CSVOracle {
  static Object transaction(Transaction t) {
    var m = new LinkedHashMap<String,Object>();
    m.put("type",t instanceof AccountTransaction a ? a.getType().name() : ((PortfolioTransaction)t).getType().name());
    m.put("date",t.getDateTime().toString());m.put("amount",Long.toString(t.getAmount()));m.put("currency",t.getCurrencyCode());m.put("shares",Long.toString(t.getShares()));m.put("note",t.getNote());m.put("securityCurrency",t.getSecurity()==null?null:t.getSecurity().getCurrencyCode());m.put("isin",t.getSecurity()==null?null:t.getSecurity().getIsin());m.put("grossAmount",Long.toString(t.getGrossValue().getAmount()));
    m.put("units",t.getUnits().map(u->{var q=new LinkedHashMap<String,Object>();q.put("type",u.getType().name());q.put("amount",Long.toString(u.getAmount().getAmount()));q.put("currency",u.getAmount().getCurrencyCode());q.put("forexAmount",u.getForex()==null?null:Long.toString(u.getForex().getAmount()));q.put("forexCurrency",u.getForex()==null?null:u.getForex().getCurrencyCode());q.put("exchangeRate",u.getExchangeRate()==null?null:u.getExchangeRate().toPlainString());return q;}).toList());return m;
  }
  public static void main(String[] args) throws Exception {
    if(args[0].equals("--currencies")){System.out.println(new GsonBuilder().create().toJson(name.abuchen.portfolio.money.CurrencyUnit.getAvailableCurrencyUnits().stream().map(name.abuchen.portfolio.money.CurrencyUnit::getCurrencyCode).sorted().toList()));return;}
    var input=JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonArray();var out=new ArrayList<Object>();
    for(var e:input){var scenario=e.getAsJsonObject();var client=new Client();
      if(scenario.has("existingCurrency")){var s=new Security();s.setName("Existing synthetic security");s.setIsin("US0378331005");s.setCurrencyCode(scenario.get("existingCurrency").getAsString());client.addSecurity(s);}
      var ctor=Class.forName("name.abuchen.portfolio.datatransfer.csv."+(scenario.has("extractor") && scenario.get("extractor").getAsString().equals("account") ? "CSVAccountTransactionExtractor" : "CSVPortfolioTransactionExtractor")).getDeclaredConstructor(Client.class);ctor.setAccessible(true);var extractor=(CSVExtractor)ctor.newInstance(client);var columns=new LinkedHashMap<String,Column>();var fields=new ArrayList<Object>();int i=0;
      for(var f:extractor.getFields()){var columnCtor=Column.class.getDeclaredConstructor(int.class,String.class);columnCtor.setAccessible(true);var c=columnCtor.newInstance(i++,f.getName());c.setField(f);if(f instanceof DateField)c.setFormat(f.textToFormat("yyyy-MM-dd"));else if(f instanceof AmountField)c.setFormat(f.textToFormat(scenario.has("format") && scenario.get("format").getAsString().equals("de") ? "0.000,00" : "0,000.00"));else if(!(f instanceof EnumField)&&!f.getAvailableFieldFormats().isEmpty())c.setFormat(f.getAvailableFieldFormats().get(0));columns.put(f.getCode(),c);fields.add(Map.of("code",f.getCode(),"name",f.getName()));}
      var values=new String[i];Arrays.fill(values,"");var provided=scenario.getAsJsonObject("values");
      for(var field:columns.entrySet())if(provided.has(field.getKey()))values[field.getValue().getColumnIndex()]=provided.get(field.getKey()).getAsString();
      var errors=new ArrayList<Exception>();var result=new LinkedHashMap<String,Object>();result.put("id",scenario.get("id").getAsString());result.put("fields",fields);
      try{var items=extractor.extract(0,Collections.singletonList(values),columns,errors);var rows=new ArrayList<Object>();for(var item:items){var subject=item.getSubject();var failure=Objects.toString(item.getFailureMessage(),"");if(subject instanceof BuySellEntry b)rows.add(Map.of("portfolio",transaction(b.getPortfolioTransaction()),"account",transaction(b.getAccountTransaction()),"failure",failure));else if(subject instanceof PortfolioTransaction t)rows.add(Map.of("portfolio",transaction(t),"failure",failure));else if(subject instanceof AccountTransaction t)rows.add(Map.of("account",transaction(t),"failure",failure));else if(subject instanceof AccountTransferEntry a)rows.add(Map.of("source",transaction(a.getSourceTransaction()),"target",transaction(a.getTargetTransaction()),"failure",failure));else if(subject instanceof PortfolioTransferEntry a)rows.add(Map.of("source",transaction(a.getSourceTransaction()),"target",transaction(a.getTargetTransaction()),"failure",failure));}result.put("entries",rows);}catch(Exception ex){errors.add(ex);}
      result.put("errors",errors.stream().map(Exception::toString).toList());out.add(result);
    }
    System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(out));
  }
}
