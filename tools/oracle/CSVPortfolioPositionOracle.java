import java.nio.file.*;
import java.util.*;
import com.google.gson.*;
import name.abuchen.portfolio.datatransfer.*;
import name.abuchen.portfolio.datatransfer.actions.InsertAction;
import name.abuchen.portfolio.datatransfer.csv.*;
import name.abuchen.portfolio.datatransfer.csv.CSVImporter.*;
import name.abuchen.portfolio.model.*;

/** Original PP CSV extract followed by the actual InsertAction. */
public class CSVPortfolioPositionOracle {
  static void uuid(Object obj, String value) throws Exception {
    var f=obj.getClass().getDeclaredField("uuid");f.setAccessible(true);f.set(obj,value);
  }
  static Object transaction(Transaction t, String owner) {
    var row=new LinkedHashMap<String,Object>();
    row.put("ownerId",owner);row.put("type",t instanceof AccountTransaction a?a.getType().name():((PortfolioTransaction)t).getType().name());
    row.put("date",t.getDateTime().toString());row.put("amount",Long.toString(t.getAmount()));row.put("currency",t.getCurrencyCode());row.put("shares",Long.toString(t.getShares()));row.put("note",t.getNote());
    row.put("securityId",t.getSecurity()==null?null:t.getSecurity().getUUID());row.put("isin",t.getSecurity()==null?null:t.getSecurity().getIsin());row.put("securityCurrency",t.getSecurity()==null?null:t.getSecurity().getCurrencyCode());
    row.put("units",t.getUnits().map(u->{var q=new LinkedHashMap<String,Object>();q.put("type",u.getType().name());q.put("amount",Long.toString(u.getAmount().getAmount()));q.put("currency",u.getAmount().getCurrencyCode());q.put("forexAmount",u.getForex()==null?null:Long.toString(u.getForex().getAmount()));q.put("forexCurrency",u.getForex()==null?null:u.getForex().getCurrencyCode());q.put("exchangeRate",u.getExchangeRate()==null?null:u.getExchangeRate().toPlainString());return q;}).toList());return row;
  }
  public static void main(String[] args) throws Exception {
    var input=JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonArray();var out=new ArrayList<Object>();
    for(var element:input) {
      var scenario=element.getAsJsonObject();var client=new Client();
      var primary=new Account();uuid(primary,"account-primary");primary.setName("Primary");primary.setCurrencyCode(scenario.get("primaryCurrency").getAsString());client.addAccount(primary);
      var secondary=new Account();uuid(secondary,"account-secondary");secondary.setName("Secondary");secondary.setCurrencyCode(scenario.get("secondaryCurrency").getAsString());client.addAccount(secondary);
      var p=new Portfolio();uuid(p,"portfolio-primary");p.setName("Primary portfolio");p.setReferenceAccount(primary);client.addPortfolio(p);
      var q=new Portfolio();uuid(q,"portfolio-secondary");q.setName("Secondary portfolio");q.setReferenceAccount(secondary);client.addPortfolio(q);
      if(scenario.has("existingCurrency")){var security=new Security();uuid(security,"security-existing");security.setName("Existing");security.setIsin("US0378331005");security.setCurrencyCode(scenario.get("existingCurrency").getAsString());client.addSecurity(security);}
      boolean account=scenario.get("extractor").getAsString().equals("account");
      var ctor=Class.forName("name.abuchen.portfolio.datatransfer.csv."+(account?"CSVAccountTransactionExtractor":"CSVPortfolioExtractor")).getDeclaredConstructor(Client.class);ctor.setAccessible(true);var extractor=(CSVExtractor)ctor.newInstance(client);
      var columns=new LinkedHashMap<String,Column>();int i=0;
      for(var f:extractor.getFields()){var cc=Column.class.getDeclaredConstructor(int.class,String.class);cc.setAccessible(true);var c=cc.newInstance(i++,f.getName());c.setField(f);if(f instanceof DateField)c.setFormat(f.textToFormat("yyyy-MM-dd"));else if(f instanceof AmountField)c.setFormat(f.textToFormat("0,000.00"));else if(!(f instanceof EnumField)&&!f.getAvailableFieldFormats().isEmpty())c.setFormat(f.getAvailableFieldFormats().get(0));columns.put(f.getCode(),c);}
      var values=new String[i];Arrays.fill(values,"");var provided=scenario.getAsJsonObject("values");for(var e:columns.entrySet())if(provided.has(e.getKey()))values[e.getValue().getColumnIndex()]=provided.get(e.getKey()).getAsString();
      var errors=new ArrayList<Exception>();var result=new LinkedHashMap<String,Object>();result.put("id",scenario.get("id").getAsString());
      try {
        var items=extractor.extract(0,Collections.singletonList(values),columns,errors);
        var context=new ImportAction.Context(){public Account getAccount(String c){return primary;}public Account getSecondaryAccount(String c){return secondary;}public Portfolio getPortfolio(){return p;}public Portfolio getSecondaryPortfolio(){return q;}};
        var statuses=new ArrayList<Object>();for(var item:items){if(item.getSecurity()!=null && !client.getSecurities().contains(item.getSecurity())) uuid(item.getSecurity(),"security-new");var status=item.apply(new InsertAction(client),context);statuses.add(Map.of("code",status.getCode().name(),"message",Objects.toString(status.getMessage(),"")));}
        result.put("statuses",statuses);
      }catch(Exception ex){errors.add(ex);}
      var rows=new ArrayList<Object>();for(var a:List.of(primary,secondary))for(var t:a.getTransactions())rows.add(transaction(t,a.getUUID()));for(var a:List.of(p,q))for(var t:a.getTransactions())rows.add(transaction(t,a.getUUID()));
      var securities=new ArrayList<Object>();for(var sec:client.getSecurities()){var a=new LinkedHashMap<String,Object>();a.put("id",sec.getUUID());a.put("name",sec.getName());a.put("isin",sec.getIsin());a.put("currency",sec.getCurrencyCode());a.put("ticker",sec.getTickerSymbol());a.put("feed",sec.getFeed());a.put("prices",sec.getPrices().stream().map(price -> Map.of("date",price.getDate().toString(),"value",Long.toString(price.getValue()))).toList());securities.add(a);}result.put("securities",securities);result.put("transactions",rows);result.put("errors",errors.stream().map(e -> e.toString().replaceAll("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", "<transaction-id>")).toList());result.put("securityCount",client.getSecurities().size());out.add(result);
    }
    System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(out));
  }
}
