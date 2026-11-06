import java.lang.reflect.Constructor;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

import com.google.gson.GsonBuilder;
import name.abuchen.portfolio.ui.views.dataseries.DataSeries;
import name.abuchen.portfolio.ui.views.dataseries.DataSeriesSerializer;
import name.abuchen.portfolio.ui.views.dataseries.DataSeriesSet;
import org.eclipse.swt.graphics.RGB;
import org.eclipse.swtchart.LineStyle;

public class ChartProfileStyleOracle {
    static String color(RGB rgb) {
        return String.format(Locale.ROOT, "#%02x%02x%02x", rgb.red, rgb.green, rgb.blue);
    }

    static DataSeries make(Constructor<DataSeries> constructor, DataSeries.ClientDataSeries aspect)
            throws ReflectiveOperationException {
        return constructor.newInstance(DataSeries.Type.CLIENT, aspect, aspect.name(), new RGB(16, 32, 48));
    }

    static DataSeriesSet registry(boolean returns) throws ReflectiveOperationException {
        // Original serializer can read a registry without bringing up SWT Display/theme.
        var unsafeField = sun.misc.Unsafe.class.getDeclaredField("theUnsafe");
        unsafeField.setAccessible(true);
        var unsafe = (sun.misc.Unsafe) unsafeField.get(null);
        var registry = (DataSeriesSet) unsafe.allocateInstance(DataSeriesSet.class);
        var constructor = DataSeries.class.getDeclaredConstructor(
            DataSeries.Type.class, Object.class, String.class, RGB.class);
        constructor.setAccessible(true);
        var available = new ArrayList<DataSeries>();
        available.add(make(constructor, DataSeries.ClientDataSeries.TOTALS));
        if (returns) {
            var periodic = make(constructor, DataSeries.ClientDataSeries.DELTA_PERCENTAGE);
            periodic.setColorNegative(new RGB(240, 144, 96)); // registry default, not real theme
            periodic.setLineChart(false);
            available.add(periodic);
        } else {
            var flows = make(constructor, DataSeries.ClientDataSeries.TRANSFERALS);
            flows.setLineChart(false);
            available.add(flows);
            var capital = make(constructor, DataSeries.ClientDataSeries.INVESTED_CAPITAL);
            capital.setShowArea(true);
            available.add(capital);
        }
        var field = DataSeriesSet.class.getDeclaredField("availableSeries");
        field.setAccessible(true);
        field.set(registry, available);
        var derived = DataSeriesSet.class.getDeclaredField("availableDerivedSeries");
        derived.setAccessible(true);
        derived.set(registry, new ArrayList<DataSeries>());
        return registry;
    }

    static Map<String, Object> example(String id, String wire, boolean returns)
            throws ReflectiveOperationException {
        var result = new LinkedHashMap<String, Object>();
        result.put("id", id);
        result.put("isReturn", returns);
        result.put("wire", wire);
        try {
            var loaded = new DataSeriesSerializer().fromString(registry(returns), wire);
            var rows = new ArrayList<Map<String, Object>>();
            for (var series : loaded) {
                var row = new LinkedHashMap<String, Object>();
                row.put("id", series.getUUID());
                row.put("stroke", series.getLineStyle().name());
                row.put("width", series.getLineWidth());
                row.put("showArea", series.isShowArea());
                row.put("visible", series.isVisible());
                row.put("color", color(series.getColor()));
                row.put("negativeColor", color(series.getColorNegative()));
                row.put("line", series.isLineChart());
                rows.add(row);
            }
            result.put("rows", rows);
        } catch (RuntimeException error) {
            result.put("error", error.getClass().getSimpleName());
        }
        return result;
    }

    public static void main(String[] args) throws Exception {
        var cases = new ArrayList<Object>();
        int width = 1;
        for (var style : LineStyle.values()) {
            cases.add(example(style.name(),
                "Client-totals;#336699;" + style.name() + ";true;" + width++ + ";true;#aa0022",
                true));
        }
        cases.add(example("hidden", "Client-totals;#336699;DOT;true;3;false;#aa0022", true));
        cases.add(example("wireOrder", "Client-delta_percentage,Client-totals", true));
        cases.add(example("defaults-empty-assets", "", false));
        cases.add(example("defaults-unresolved-performance", "FUTURE_ID", true));
        cases.add(example("legacy-bar-registry-default", "Client-delta_percentage", true));
        cases.add(example("legacy-two-fields", "Client-delta_percentage;#336699", true));
        cases.add(example("legacy-three-fields", "Client-delta_percentage;#336699;DOT", true));
        cases.add(example("legacy-four-fields", "Client-delta_percentage;#336699;DOT;true", true));
        cases.add(example("legacy-six-fields", "Client-delta_percentage;#336699;SOLID;false;3;true", true));
        cases.add(example("legacy-asset-area-default", "Client-invested_capital", false));
        cases.add(example("boolean-case-insensitive", "Client-totals;#336699;SOLID;TRUE;2;False", true));
        cases.add(example("nonboolean-is-false", "Client-totals;#336699;SOLID;yes;2;yes", true));
        cases.add(example("unknown-style", "Client-totals;#336699;FUTURE;false;2;true", true));
        cases.add(example("negative-width-stored", "Client-totals;#336699;DOT;true;-1;true", true));
        cases.add(example("invalid-width", "Client-totals;#336699;DOT;true;2.5;true", true));
        var output = new LinkedHashMap<String, Object>();
        output.put("method", "Original DataSeriesSerializer.fromString with explicit headless series registry");
        output.put("lineStyles", Arrays.stream(LineStyle.values()).map(Enum::name).toList());
        output.put("cases", cases);
        System.out.println(new GsonBuilder().setPrettyPrinting().create().toJson(output));
    }
}
