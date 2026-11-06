import java.math.BigDecimal;
import java.math.MathContext;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.TreeMap;
import javax.xml.parsers.DocumentBuilderFactory;
import org.w3c.dom.Element;

import com.google.gson.Gson;
import name.abuchen.portfolio.model.ClientFactory;
import name.abuchen.portfolio.money.CurrencyConverter;
import name.abuchen.portfolio.money.ExchangeRate;
import name.abuchen.portfolio.snapshot.PerformanceIndex;
import name.abuchen.portfolio.util.Interval;

/** Liest die Tagesreihen des Original-Widgets aus dem unveränderten PP-PerformanceIndex. */
public class DashboardClientSeriesOracle
{
    private static final Map<String, TreeMap<LocalDate, BigDecimal>> rates = new HashMap<>();

    private static void loadRates(Path path) throws Exception
    {
        var factory = DocumentBuilderFactory.newInstance();
        factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
        var items = factory.newDocumentBuilder().parse(path.toFile()).getElementsByTagName("Cube");
        for (int i = 0; i < items.getLength(); i++)
        {
            var entry = (Element) items.item(i);
            if (entry.hasAttribute("currency"))
            {
                var date = LocalDate.parse(((Element) entry.getParentNode()).getAttribute("time"));
                rates.computeIfAbsent(entry.getAttribute("currency"), key -> new TreeMap<>())
                                .put(date, new BigDecimal(entry.getAttribute("rate")));
            }
        }
    }

    private static BigDecimal euroRate(LocalDate date, String currency)
    {
        if (currency.equals("EUR"))
            return BigDecimal.ONE;
        var history = rates.get(currency);
        var rate = history == null ? null : history.floorEntry(date);
        if (rate == null)
            throw new IllegalArgumentException("Oracle benötigt einen Wechselkurs für " + currency + " am " + date);
        return rate.getValue();
    }

    private record ReferenceCurrency(String getTermCurrency) implements CurrencyConverter
    {
        public ExchangeRate getRate(LocalDate date, String currency)
        {
            if (currency.equals(getTermCurrency))
                return new ExchangeRate(date, BigDecimal.ONE);
            return new ExchangeRate(date, euroRate(date, getTermCurrency)
                            .divide(euroRate(date, currency), MathContext.DECIMAL128));
        }

        public CurrencyConverter with(String currency)
        {
            return new ReferenceCurrency(currency);
        }
    }

    private static long[] add(long[] left, long[] right)
    {
        long[] result = left.clone();
        for (int i = 0; i < result.length; i++)
            result[i] = Math.addExact(result[i], right[i]);
        return result;
    }

    private static long[] accumulated(long[] values)
    {
        long[] result = values.clone();
        for (int i = 1; i < result.length; i++)
            result[i] = Math.addExact(result[i - 1], result[i]);
        return result;
    }

    public static void main(String[] args) throws Exception
    {
        if (args.length > 5)
            loadRates(Path.of(args[5]));
        var client = ClientFactory.load(Files.newBufferedReader(Path.of(args[0])));
        var currency = new ReferenceCurrency(client.getBaseCurrency());
        var interval = Interval.of(LocalDate.parse(args[2]), LocalDate.parse(args[1]));
        var warnings = new ArrayList<Exception>();
        var scope = args[3];
        var id = args[4];
        var index = switch (scope)
        {
            case "client" -> PerformanceIndex.forClient(client, currency, interval, warnings);
            case "account" -> PerformanceIndex.forAccount(client, currency, client.getAccounts().stream()
                            .filter(account -> account.getUUID().equals(id)).findFirst().orElseThrow(),
                            interval, warnings);
            case "portfolio", "portfolioWithAccount" -> {
                var portfolio = client.getPortfolios().stream().filter(p -> p.getUUID().equals(id))
                                .findFirst().orElseThrow();
                yield scope.equals("portfolio")
                                ? PerformanceIndex.forPortfolio(client, currency, portfolio, interval, warnings)
                                : PerformanceIndex.forPortfolioPlusAccount(client, currency, portfolio, interval, warnings);
            }
            default -> throw new IllegalArgumentException("Unbekannter Bereich " + scope);
        };

        var series = new LinkedHashMap<String, long[]>();
        var earnings = add(index.getDividends(), index.getInterest());
        series.put("TOTALS", index.getTotals());
        series.put("TRANSFERALS", index.getTransferals());
        series.put("TRANSFERALS_ACCUMULATED", accumulated(index.getTransferals()));
        series.put("INVESTED_CAPITAL", index.calculateInvestedCapital());
        series.put("ABSOLUTE_INVESTED_CAPITAL", index.calculateAbsoluteInvestedCapital());
        series.put("ABSOLUTE_DELTA", index.calculateDelta());
        series.put("ABSOLUTE_DELTA_ALL_RECORDS", index.calculateAbsoluteDelta());
        series.put("DIVIDENDS", index.getDividends());
        series.put("DIVIDENDS_ACCUMULATED", accumulated(index.getDividends()));
        series.put("INTEREST", index.getInterest());
        series.put("INTEREST_ACCUMULATED", accumulated(index.getInterest()));
        series.put("INTEREST_CHARGE", index.getInterestCharge());
        series.put("INTEREST_CHARGE_ACCUMULATED", accumulated(index.getInterestCharge()));
        series.put("EARNINGS", earnings);
        series.put("EARNINGS_ACCUMULATED", accumulated(earnings));
        series.put("FEES", index.getFees());
        series.put("FEES_ACCUMULATED", accumulated(index.getFees()));
        series.put("TAXES", index.getTaxes());
        series.put("TAXES_ACCUMULATED", accumulated(index.getTaxes()));

        var dates = Arrays.stream(index.getDates()).map(LocalDate::toString).toList();
        System.out.println(new Gson().toJson(Map.of("dates", dates, "series", series)));
    }
}
