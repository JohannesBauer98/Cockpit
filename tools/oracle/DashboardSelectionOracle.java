import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.function.Supplier;

import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Control;

import com.google.gson.GsonBuilder;

import name.abuchen.portfolio.model.ClientFactory;
import name.abuchen.portfolio.model.Dashboard;
import name.abuchen.portfolio.ui.views.dashboard.DashboardResources;
import name.abuchen.portfolio.ui.views.dashboard.EnumBasedConfig;
import name.abuchen.portfolio.ui.views.dashboard.WidgetDelegate;
import name.abuchen.portfolio.ui.views.dashboard.charts.ClientDataSeriesChartWidget;
import name.abuchen.portfolio.ui.views.dashboard.charts.ClientDataSeriesChartWidget.ClientDataSeriesType;

public class DashboardSelectionOracle
{
    private static class HeadlessDelegate extends WidgetDelegate<Void>
    {
        HeadlessDelegate(Dashboard.Widget widget)
        {
            super(widget, null);
        }

        @Override
        public Composite createControl(Composite parent, DashboardResources resources)
        {
            throw new UnsupportedOperationException();
        }

        @Override
        public Control getTitleControl()
        {
            throw new UnsupportedOperationException();
        }

        @Override
        public Supplier<Void> getUpdateTask()
        {
            throw new UnsupportedOperationException();
        }

        @Override
        public void update(Void data)
        {
            throw new UnsupportedOperationException();
        }
    }

    public static void main(String[] args) throws Exception
    {
        try (var reader = Files.newBufferedReader(Path.of(args[0])))
        {
            var client = ClientFactory.load(reader);
            var widgets = client.getDashboards().findFirst().orElseThrow().getColumns().stream()
                            .flatMap(column -> column.getWidgets().stream()).toList();
            var key = Dashboard.Config.CLIENT_DATA_SERIES.name();
            var configClass = Class.forName(ClientDataSeriesChartWidget.class.getName() + "$AspectConfig");
            var configConstructor = configClass.getDeclaredConstructor(WidgetDelegate.class);
            configConstructor.setAccessible(true);
            var rows = new ArrayList<Map<String, Object>>();
            for (var widget : widgets)
            {
                if (!"CLIENT_DATA_SERIES_CHART".equals(widget.getType()))
                    throw new IllegalArgumentException(widget.getType());

                var configuration = widget.getConfiguration();
                var aspect = (EnumBasedConfig<?>) configConstructor.newInstance(new HeadlessDelegate(widget));
                var row = new LinkedHashMap<String, Object>();
                row.put("label", widget.getLabel());
                row.put("hasSelection", configuration.containsKey(key));
                row.put("stored", configuration.get(key));
                row.put("loaded", aspect.getValues().stream().map(Enum::name).toList());
                rows.add(row);
            }
            var options = Arrays.stream(ClientDataSeriesType.values()).map(Enum::name).toList();
            var result = new LinkedHashMap<String, Object>();
            result.put("options", options);
            result.put("widgets", rows);
            System.out.println(new GsonBuilder().serializeNulls().create().toJson(result));
        }
    }
}
