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
        var activePortfolio = new Portfolio("Active portfolio");
        var retiredPortfolio = new Portfolio("Retired portfolio");
        retiredSecurity.setRetired(true);
        retiredPortfolio.setRetired(true);
        client.addSecurity(activeSecurity);
        client.addSecurity(retiredSecurity);
        client.addPortfolio(activePortfolio);
        client.addPortfolio(retiredPortfolio);

        System.out.printf("""
            {
              "activeSecurities": %s,
              "allSecurities": %s,
              "activePortfolios": %s,
              "allPortfolios": %s
            }
            """,
            client.getActiveSecurities().stream().map(s -> quote(s.getName())).toList(),
            client.getSecurities().stream().map(s -> quote(s.getName())).toList(),
            client.getActivePortfolios().stream().map(p -> quote(p.getName())).toList(),
            client.getPortfolios().stream().map(p -> quote(p.getName())).toList());
    }

    private static String quote(String name)
    {
        return '"' + name + '"';
    }
}
