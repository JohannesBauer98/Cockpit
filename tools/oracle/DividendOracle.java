import java.lang.reflect.*;
import java.nio.file.*;
import java.util.*;
import java.time.LocalDate;
import name.abuchen.portfolio.model.ClientFactory;
import name.abuchen.portfolio.model.Client;
import name.abuchen.portfolio.money.Money;
import com.google.gson.*;
import name.abuchen.portfolio.model.Security;
import name.abuchen.portfolio.model.SecurityEvent;
import name.abuchen.portfolio.model.SecurityEvent.DividendEvent;
import name.abuchen.portfolio.online.impl.DivvyDiaryDividendFeed;

/** Offline oracle: calls the unmodified PP 0.90.0 provider with a populated PageCache. */
public class DividendOracle {
  static Map<String,Object> describe(SecurityEvent event) {
    var row = new LinkedHashMap<String,Object>();
    row.put("date", event.getDate() == null ? null : event.getDate().toString());
    row.put("type", event.getType().name());
    row.put("details", event.getDetails());
    row.put("source", event.getSource());
    if (event instanceof DividendEvent d) {
      row.put("paymentDate", d.getPaymentDate() == null ? null : d.getPaymentDate().toString());
      row.put("amount", d.getAmount() == null ? null : Long.toString(d.getAmount().getAmount()));
      row.put("currency", d.getAmount() == null ? null : d.getAmount().getCurrencyCode());
    }
    return row;
  }
  static List<Object> accountTransactions(Client client) {
    var rows = new ArrayList<Object>();
    for (var account : client.getAccounts()) for (var transaction : account.getTransactions()) {
      var row = new LinkedHashMap<String,Object>();
      row.put("id", transaction.getUUID());row.put("type",transaction.getType().name());
      row.put("date",transaction.getDateTime() == null ? null : transaction.getDateTime().toString());
      row.put("exDate",transaction.getExDate() == null ? null : transaction.getExDate().toString());
      rows.add(row);
    }
    return rows;
  }
  static DividendEvent dividend(String ex, String pay, long amount, String source) {
    return new DividendEvent(ex == null ? null : LocalDate.parse(ex), pay == null ? null : LocalDate.parse(pay), Money.of("EUR", amount), source);
  }
  static Map<String,Object> merge(String id, List<SecurityEvent> existing, List<DividendEvent> incoming) {
    var security = new Security("Fixture", "EUR");
    existing.forEach(security::addEvent);
    boolean dirty = false;
    if (!incoming.isEmpty()) {
      var current = new ArrayList<DividendEvent>();
      for (var event : security.getEvents()) if (event.getType() == SecurityEvent.Type.DIVIDEND_PAYMENT) current.add((DividendEvent)event);
      for (var event : incoming) if (current.contains(event)) current.remove(event); else { security.addEvent(event); dirty = true; }
      security.removeEventIf(current::contains);
      dirty |= !current.isEmpty();
    }
    return Map.of("id", id, "existing", existing.stream().map(DividendOracle::describe).toList(), "incoming", incoming.stream().map(DividendOracle::describe).toList(), "events", security.getEvents().stream().map(DividendOracle::describe).toList(), "changed", dirty);
  }
  static Map<String,Object> match(String id, String booking, List<DividendEvent> events) {
    var result = new LinkedHashMap<String,Object>();result.put("id",id);result.put("booking",booking);result.put("events",events.stream().map(DividendOracle::describe).toList());
    result.put("exDate", DividendEvent.findExDateByPaymentDate(booking == null ? null : LocalDate.parse(booking), events).map(Object::toString).orElse(null));return result;
  }
  public static void main(String[] args) throws Exception {
    JsonObject input = JsonParser.parseString(Files.readString(Path.of(args[0]))).getAsJsonObject();
    var answer = new ArrayList<Object>();
    for (var value : input.getAsJsonArray("cases")) {
      var fixture = value.getAsJsonObject();
      var row = new LinkedHashMap<String,Object>();
      row.put("id", fixture.get("id").getAsString());
      try {
        var feed = new DivvyDiaryDividendFeed();
        feed.setApiKey("offline-fixture");
        var cacheField = DivvyDiaryDividendFeed.class.getDeclaredField("cache");
        cacheField.setAccessible(true);
        var cache = cacheField.get(feed);
        var put = cache.getClass().getDeclaredMethod("put", String.class, Object.class);
        put.setAccessible(true);
        String isin = "DE0000000001";
        put.invoke(cache, isin, fixture.get("body").getAsString());
        var security = new Security("Fixture", "EUR");
        security.setIsin(isin);
        var events = new ArrayList<Object>();
        for (DividendEvent event : feed.getDividendPayments(security)) {
          var item = new LinkedHashMap<String,Object>();
          item.put("date", event.getDate() == null ? null : event.getDate().toString());
          item.put("paymentDate", event.getPaymentDate() == null ? null : event.getPaymentDate().toString());
          item.put("amount", event.getAmount() == null ? null : Long.toString(event.getAmount().getAmount()));
          item.put("currency", event.getAmount() == null ? null : event.getAmount().getCurrencyCode());
          item.put("source", event.getSource());
          item.put("type", event.getType().name());
          events.add(item);
        }
        row.put("events", events);
      } catch (Exception exception) {
        Throwable error = exception instanceof InvocationTargetException && exception.getCause() != null ? exception.getCause() : exception;
        row.put("events", Collections.emptyList());
        row.put("error", error.getClass().getSimpleName());
      }
      answer.add(row);
    }
    var oldEvent=dividend("2025-01-01","2025-01-05",125,"divvydiary.com");
    var obsolete=dividend("2024-01-01","2024-01-05",100,"divvydiary.com");
    var note=new SecurityEvent(LocalDate.parse("2024-01-02"),SecurityEvent.Type.NOTE,"keep","manual");
    var fresh=dividend("2025-04-01","2025-04-05",200,"divvydiary.com");
    var merges=List.of(merge("empty",List.of(note,oldEvent),List.of()),merge("retain_replace",List.of(note,oldEvent,obsolete),List.of(dividend("2025-01-01","2025-01-05",125,"divvydiary.com"),fresh)),merge("duplicate_existing",List.of(oldEvent,dividend("2025-01-01","2025-01-05",125,"divvydiary.com")),List.of(dividend("2025-01-01","2025-01-05",125,"divvydiary.com"))),merge("duplicate_incoming",List.of(oldEvent),List.of(dividend("2025-01-01","2025-01-05",125,"divvydiary.com"),dividend("2025-01-01","2025-01-05",125,"divvydiary.com"))),merge("source_change",List.of(oldEvent),List.of(dividend("2025-01-01","2025-01-05",125,"other"))));
    var matches=List.of(match("missing_booking",null,List.of(oldEvent)),match("within_five","2025-01-10",List.of(oldEvent)),match("outside_five","2025-01-11",List.of(oldEvent)),match("tie_earlier","2025-01-10",List.of(dividend("2025-01-09","2025-01-12",10,"x"),dividend("2025-01-03","2025-01-08",10,"x"))),match("missing_dates","2025-01-10",List.of(dividend(null,"2025-01-10",10,"x"),dividend("2025-01-01",null,10,"x"))),match("leap_day","2024-03-01",List.of(dividend("2024-02-27","2024-02-29",10,"x"))),match("year_boundary","2025-01-01",List.of(dividend("2024-12-20","2024-12-27",10,"x"))),match("same_payment_stable","2025-03-10",List.of(dividend("2025-03-01","2025-03-09",10,"x"),dividend("2025-03-02","2025-03-09",20,"x"))));
    var output=new LinkedHashMap<String,Object>();output.put("cases",answer);output.put("matching",matches);output.put("merge",merges);
    if(args.length >= 3) {var client=ClientFactory.load(Files.newBufferedReader(Path.of(args[1])));var before=client.getSecurities().stream().flatMap(s->s.getEvents().stream()).map(DividendOracle::describe).toList();var beforeTransactions=accountTransactions(client);ClientFactory.save(client,Path.of(args[2]).toFile());var reloaded=ClientFactory.load(Files.newBufferedReader(Path.of(args[2])));var after=reloaded.getSecurities().stream().flatMap(s->s.getEvents().stream()).map(DividendOracle::describe).toList();output.put("xmlRoundTrip",Map.of("before",before,"after",after,"accountTransactionsBefore",beforeTransactions,"accountTransactionsAfter",accountTransactions(reloaded)));}
    System.out.println(new GsonBuilder().serializeNulls().disableHtmlEscaping().create().toJson(output));
  }
}
