import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import com.google.gson.Gson;
import name.abuchen.portfolio.model.Client;
import name.abuchen.portfolio.model.ClientFactory;
import name.abuchen.portfolio.model.Dashboard;
import name.abuchen.portfolio.money.ExchangeRateProviderFactory;
import name.abuchen.portfolio.snapshot.ReportingPeriod;
import name.abuchen.portfolio.snapshot.filter.PortfolioClientFilter;
import name.abuchen.portfolio.ui.views.dashboard.DashboardData;
import name.abuchen.portfolio.ui.views.dashboard.heatmap.HeatmapModel;
import name.abuchen.portfolio.ui.views.dashboard.heatmap.YearlyPerformanceHeatmapWidget;
import name.abuchen.portfolio.ui.views.dataseries.DataSeries;
import name.abuchen.portfolio.ui.views.dataseries.DataSeriesCache;
import name.abuchen.portfolio.ui.views.dataseries.DataSeriesSet;
import org.eclipse.swt.graphics.RGB;

/** Führt das unveränderte Heatmap-Widget aus, ohne SWT-Display oder Kontodaten zu laden. */
public class DashboardYearlyHeatmapOracle
{
    private static DataSeriesSet registry(Client client) throws ReflectiveOperationException
    {
        var unsafeField = sun.misc.Unsafe.class.getDeclaredField("theUnsafe");
        unsafeField.setAccessible(true);
        var unsafe = (sun.misc.Unsafe) unsafeField.get(null);
        var registry = (DataSeriesSet) unsafe.allocateInstance(DataSeriesSet.class);
        var constructor = DataSeries.class.getDeclaredConstructor(
                        DataSeries.Type.class, Object.class, String.class, RGB.class);
        constructor.setAccessible(true);
        var color = new RGB(20, 125, 115);
        var rows = new ArrayList<DataSeries>();
        rows.add(constructor.newInstance(DataSeries.Type.CLIENT, DataSeries.ClientDataSeries.TOTALS, "Client", color));
        for (var account : client.getAccounts())
            rows.add(constructor.newInstance(DataSeries.Type.ACCOUNT, account, "Account", color));
        for (var portfolio : client.getPortfolios())
        {
            rows.add(constructor.newInstance(DataSeries.Type.PORTFOLIO, portfolio, "Portfolio", color));
            rows.add(constructor.newInstance(DataSeries.Type.PORTFOLIO_PLUS_ACCOUNT, portfolio, "Portfolio + Account", color));
        }
        for (var security : client.getSecurities())
        {
            rows.add(constructor.newInstance(DataSeries.Type.SECURITY, security, "Security", color));
            rows.add(constructor.newInstance(DataSeries.Type.SECURITY_BENCHMARK, security, "Benchmark", color));
        }
        var available = DataSeriesSet.class.getDeclaredField("availableSeries");
        available.setAccessible(true);
        available.set(registry, rows);
        var derived = DataSeriesSet.class.getDeclaredField("availableDerivedSeries");
        derived.setAccessible(true);
        derived.set(registry, List.of());
        return registry;
    }

    private static DashboardData dashboardData(Client client) throws ReflectiveOperationException
    {
        // Der Testkonstruktor initialisiert den Core, überspringt aber das an SWT
        // gebundene Registry-Setup. Cache und Widget bleiben Originalklassen.
        var data = new DashboardData(client);
        var registry = DashboardData.class.getDeclaredField("dataSeriesSet");
        registry.setAccessible(true);
        registry.set(data, registry(client));
        var cache = DashboardData.class.getDeclaredField("dataSeriesCache");
        cache.setAccessible(true);
        cache.set(data, new DataSeriesCache(client, new ExchangeRateProviderFactory(client)));
        return data;
    }

    public static void main(String[] args) throws Exception
    {
        var client = ClientFactory.load(Files.newBufferedReader(Path.of(args[0])));
        if (args[5].equals("weighted"))
            client = new PortfolioClientFilter(client.getPortfolios(), client.getAccounts(),
                            Map.of(client.getPortfolios().getFirst(), 5000, client.getAccounts().getFirst(), 7500))
                            .filter(client);

        var data = dashboardData(client);
        var dashboard = new Dashboard("public-oracle");
        var column = new Dashboard.Column();
        var widget = new Dashboard.Widget();
        widget.setType("HEATMAP_YEARLY");
        if (!args[3].equals("-"))
            widget.getConfiguration().put("DATA_SERIES", args[3]);
        if (!args[4].equals("-"))
            widget.getConfiguration().put("LAYOUT", args[4]);
        column.getWidgets().add(widget);
        dashboard.getColumns().add(column);
        data.setDashboard(dashboard);
        data.setDefaultReportingPeriod(new ReportingPeriod.FromXtoY(LocalDate.parse(args[1]), LocalDate.parse(args[2])));
        var model = new YearlyPerformanceHeatmapWidget(widget, data).getUpdateTask().get();
        var rows = model.getRows().map(row -> Map.of("label", row.getLabel(), "values", row.getData().toList())).toList();
        System.out.println(new Gson().toJson(Map.of(
                        "headers", model.getHeader().map(HeatmapModel.Header::getLabel).toList(),
                        "rows", rows)));
    }
}
