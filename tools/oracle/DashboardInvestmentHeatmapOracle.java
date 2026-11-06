import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import com.google.gson.Gson;
import name.abuchen.portfolio.model.ClientFactory;
import name.abuchen.portfolio.model.Dashboard;
import name.abuchen.portfolio.snapshot.filter.PortfolioClientFilter;
import name.abuchen.portfolio.ui.views.dashboard.DashboardData;
import name.abuchen.portfolio.ui.views.dashboard.heatmap.HeatmapModel;
import name.abuchen.portfolio.ui.views.dashboard.heatmap.InvestmentHeatmapWidget;

/** Read the original investment widget without starting SWT. */
public class DashboardInvestmentHeatmapOracle
{
    public static void main(String[] args) throws Exception
    {
        try (var reader = Files.newBufferedReader(Path.of(args[0])))
        {
            var client = ClientFactory.load(reader);
            if (args[6].equals("portfolio"))
                client = new PortfolioClientFilter(client.getPortfolios().get(0)).filter(client);
            else if (args[6].equals("weighted"))
            {
                var portfolio = client.getPortfolios().get(0);
                client = new PortfolioClientFilter(List.of(portfolio), List.of(), Map.of(portfolio, 5000))
                                .filter(client);
            }
            var data = new DashboardData(client);
            var dashboard = new Dashboard("public-oracle");
            var column = new Dashboard.Column();
            var widget = new Dashboard.Widget();
            widget.setType("HEATMAP_INVESTMENTS");
            widget.getConfiguration().put("REPORTING_PERIOD", "F" + args[1] + "_" + args[2]);
            String[] keys = { "EARNING_TYPE", "NET_GROSS", "LAYOUT" };
            for (int i = 0; i < keys.length; i++)
                if (!args[3 + i].equals("-"))
                    widget.getConfiguration().put(keys[i], args[3 + i]);
            column.getWidgets().add(widget);
            dashboard.getColumns().add(column);
            data.setDashboard(dashboard);
            var model = new InvestmentHeatmapWidget(widget, data).getUpdateTask().get();
            var rows = model.getRows().map(row -> Map.of("label", row.getLabel(), "values",
                            row.getData().map(value -> value == null ? null : value.toString()).toList())).toList();
            var rates = new LinkedHashMap<String, String>();
            var converter = data.getCurrencyConverter();
            for (var portfolio : client.getPortfolios())
                for (var row : portfolio.getTransactions())
                    if (!row.getCurrencyCode().equals(converter.getTermCurrency()))
                    {
                        var day = row.getDateTime().toLocalDate();
                        var rate = converter.getRate(day, row.getCurrencyCode());
                        rates.put(day + "|" + row.getCurrencyCode(), rate.getValue().toPlainString());
                    }
            System.out.println(new Gson().toJson(Map.of("headers",
                            model.getHeader().map(HeatmapModel.Header::getLabel).toList(), "rows", rows,
                            "rates", rates)));
        }
    }
}
