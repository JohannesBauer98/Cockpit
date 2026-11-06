import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.Arrays;
import java.util.Map;

import com.google.gson.Gson;
import name.abuchen.portfolio.model.Client;
import name.abuchen.portfolio.model.Portfolio;
import name.abuchen.portfolio.model.PortfolioTransaction;
import name.abuchen.portfolio.model.Security;
import name.abuchen.portfolio.model.Transaction.Unit;
import name.abuchen.portfolio.model.TransactionPair;
import name.abuchen.portfolio.money.Money;
import name.abuchen.portfolio.ui.views.actions.RevertDeliveryAction;

/** Führt die unveränderte UI-Aktion auf synthetischen Lieferungen aus. */
public class DeliveryReversalOracle
{
    private static final String EUR = "EUR";

    private record Input(String id, PortfolioTransaction.Type type, long net, long fee, long tax,
                    boolean foreign) {}

    private static Object compare(Input input)
    {
        var client = new Client();
        var portfolio = new Portfolio();
        client.addPortfolio(portfolio);
        var security = new Security("Synthetic", input.foreign() ? "USD" : EUR);
        client.addSecurity(security);
        var row = new PortfolioTransaction();
        row.setType(input.type());
        row.setMonetaryAmount(Money.of(EUR, input.net()));
        row.setDateTime(LocalDateTime.of(2025, 4, 2, 11, 13));
        row.setSecurity(security);
        row.setShares(125000000L);
        row.setNote("Lieferbeleg");
        row.setSource("synthetisch.pdf");
        if (input.fee() > 0)
            row.addUnit(new Unit(Unit.Type.FEE, Money.of(EUR, input.fee())));
        if (input.tax() > 0)
            row.addUnit(new Unit(Unit.Type.TAX, Money.of(EUR, input.tax())));
        if (input.foreign())
            row.addUnit(new Unit(Unit.Type.GROSS_VALUE, row.getGrossValue(), Money.of("USD", 10000),
                            new BigDecimal("0.9")));
        portfolio.addTransaction(row);

        var originalGross = row.getGrossValueAmount();
        var originalUnits = row.getUnits().toList();
        var action = new RevertDeliveryAction(client, new TransactionPair<>(portfolio, row));
        action.run();
        var result = Map.of("id", input.id(), "type", row.getType().name(), "net", Long.toString(row.getAmount()),
                        "gross", Long.toString(row.getGrossValueAmount()), "grossPreserved",
                        row.getGrossValueAmount() == originalGross, "metadataPreserved",
                        row.getSecurity() == security && row.getShares() == 125000000L
                                        && row.getDateTime().equals(LocalDateTime.of(2025, 4, 2, 11, 13))
                                        && "Lieferbeleg".equals(row.getNote()) && "synthetisch.pdf".equals(row.getSource())
                                        && row.getUnits().toList().equals(originalUnits)
                                        && portfolio.getTransactions().get(0) == row);
        action.run();
        if (row.getType() != input.type() || row.getAmount() != input.net())
            throw new IllegalStateException("Involution failed for " + input.id());
        return result;
    }

    public static void main(String[] args)
    {
        var in = PortfolioTransaction.Type.DELIVERY_INBOUND;
        var out = PortfolioTransaction.Type.DELIVERY_OUTBOUND;
        var cases = new Input[] {
            new Input("einfach-ein", in, 10000, 0, 0, false),
            new Input("einfach-aus", out, 5000, 0, 0, false),
            new Input("kosten-ein", in, 10750, 350, 400, false),
            new Input("kosten-aus", out, 9250, 350, 400, false),
            new Input("fx-ein", in, 9400, 200, 200, true),
            new Input("fx-aus", out, 8600, 200, 200, true),
            new Input("null-aus", in, 200, 50, 50, false),
        };
        System.out.println(new Gson().toJson(Arrays.stream(cases).map(DeliveryReversalOracle::compare).toList()));
    }
}
