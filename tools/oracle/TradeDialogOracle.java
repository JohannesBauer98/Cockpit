import java.math.BigDecimal;
import name.abuchen.portfolio.model.Client;
import name.abuchen.portfolio.model.PortfolioTransaction;

/** Invoke the original signed PP dialog model without defining a class in its signed package. */
public class TradeDialogOracle {
    private static Object call(Object model, String name, Class<?> parameter, Object value) throws Exception {
        for (Class<?> owner = model.getClass(); owner != null; owner = owner.getSuperclass()) {
            try {
                var method = parameter == null ? owner.getDeclaredMethod(name) : owner.getDeclaredMethod(name, parameter);
                method.setAccessible(true);
                return parameter == null ? method.invoke(model) : method.invoke(model, value);
            } catch (NoSuchMethodException ignored) {
                // Public setters are inherited from a package-private base class.
            }
        }
        throw new NoSuchMethodException(name);
    }

    private static void scenario(String type, String quote, String fee, String tax, String rate, long shares) throws Exception {
        var constructor = Class.forName("name.abuchen.portfolio.ui.dialogs.transactions.BuySellModel")
                .getDeclaredConstructor(Client.class, PortfolioTransaction.Type.class);
        constructor.setAccessible(true);
        var model = constructor.newInstance(new Client(), PortfolioTransaction.Type.valueOf(type));
        call(model, "setShares", long.class, shares);
        call(model, "setQuote", BigDecimal.class, new BigDecimal(quote));
        call(model, "setFees", long.class, new BigDecimal(fee).movePointRight(2).longValueExact());
        call(model, "setTaxes", long.class, new BigDecimal(tax).movePointRight(2).longValueExact());
        call(model, "setExchangeRate", BigDecimal.class, new BigDecimal(rate));
        System.out.print("{\"type\":\"" + type + "\",\"shares\":\"" + BigDecimal.valueOf(shares, 8).toPlainString()
                + "\",\"quote\":\"" + quote + "\",\"fees\":\"" + fee + "\",\"taxes\":\"" + tax
                + "\",\"exchangeRate\":\"" + rate + "\",\"grossCents\":\"" + call(model, "getGrossValue", null, null)
                + "\",\"convertedGrossCents\":\"" + call(model, "getConvertedGrossValue", null, null)
                + "\",\"totalCents\":\"" + call(model, "getTotal", null, null) + "\"}");
    }

    public static void main(String[] args) throws Exception {
        System.out.print("{\"cases\":[");
        boolean first = true;
        for (String type : new String[]{"BUY", "SELL"}) {
            for (String rate : new String[]{"1", "0.91"}) {
                if (!first) System.out.print(",");
                first = false;
                scenario(type, "17.952", "1", "0.25", rate, 1000000000L);
            }
        }
        System.out.print(","); scenario("BUY", "1.005", "0", "0", "1", 100000000L);
        System.out.print(","); scenario("BUY", "1.125", "0", "0", "1", 100000000L);
        System.out.print(","); scenario("BUY", "17.952", "1", "0", "1", 1000000000L);
        System.out.println("]}");
    }
}
