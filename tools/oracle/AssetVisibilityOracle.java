import name.abuchen.portfolio.model.Account;
import name.abuchen.portfolio.model.Client;
import name.abuchen.portfolio.model.Portfolio;
import name.abuchen.portfolio.model.Security;

public class AssetVisibilityOracle
{
    public static void main(String[] args)
    {
        var client = new Client();
        var activeSecurity = new Security("Active security", "EUR");
        var retiredSecurity = new Security("Retired security", "EUR");
        var activeAccount = new Account("Active account");
        var retiredAccount = new Account("Retired account");
        var activePortfolio = new Portfolio("Active portfolio");
        var retiredPortfolio = new Portfolio("Retired portfolio");
        retiredSecurity.setRetired(true);
        retiredAccount.setRetired(true);
        retiredPortfolio.setRetired(true);
        client.addSecurity(activeSecurity);
        client.addSecurity(retiredSecurity);
        client.addAccount(activeAccount);
        client.addAccount(retiredAccount);
        client.addPortfolio(activePortfolio);
        client.addPortfolio(retiredPortfolio);

        System.out.printf("""
            {
              "activeSecurities": %s,
              "allSecurities": %s,
              "activeAccounts": %s,
              "allAccounts": %s,
              "activePortfolios": %s,
              "allPortfolios": %s
            }
            """,
            client.getActiveSecurities().stream().map(s -> quote(s.getName())).toList(),
            client.getSecurities().stream().map(s -> quote(s.getName())).toList(),
            client.getActiveAccounts().stream().map(a -> quote(a.getName())).toList(),
            client.getAccounts().stream().map(a -> quote(a.getName())).toList(),
            client.getActivePortfolios().stream().map(p -> quote(p.getName())).toList(),
            client.getPortfolios().stream().map(p -> quote(p.getName())).toList());
    }

    private static String quote(String name)
    {
        return '"' + name + '"';
    }
}
