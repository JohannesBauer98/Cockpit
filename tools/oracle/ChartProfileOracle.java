import java.nio.file.*;
import java.util.*;
import com.google.gson.GsonBuilder;
import name.abuchen.portfolio.model.ClientFactory;
import name.abuchen.portfolio.ui.views.dataseries.DataSeries;
import name.abuchen.portfolio.ui.views.dataseries.DataSeriesSet;
import name.abuchen.portfolio.ui.views.dataseries.DataSeriesSerializer;
import org.eclipse.swt.graphics.RGB;

/** Executes the original serializer headlessly using an explicitly built series registry. */
public class ChartProfileOracle {
  public static void main(String[] args) throws Exception {
    var client=ClientFactory.load(Files.newBufferedReader(Path.of(args[0])));
    var unsafeField=sun.misc.Unsafe.class.getDeclaredField("theUnsafe");unsafeField.setAccessible(true);
    var unsafe=(sun.misc.Unsafe)unsafeField.get(null);
    var constructor=DataSeries.class.getDeclaredConstructor(DataSeries.Type.class,Object.class,String.class,RGB.class);constructor.setAccessible(true);
    var output=new ArrayList<Object>();
    for(String key:List.of("PerformanceChartView-PICKER","StatementOfAssetsHistoryView-PICKER")) {
      if (!client.getSettings().hasConfigurationSet(key)) continue;
      for(var configuration:client.getSettings().getConfigurationSet(key).getConfigurations().toList()) {
        var registry=(DataSeriesSet)unsafe.allocateInstance(DataSeriesSet.class);
        var list=new ArrayList<DataSeries>();
        list.add(constructor.newInstance(DataSeries.Type.CLIENT,DataSeries.ClientDataSeries.TOTALS,"Totals",new RGB(0,0,0)));
        for(var security:client.getSecurities()) list.add(constructor.newInstance(DataSeries.Type.SECURITY_BENCHMARK,security,"Benchmark",new RGB(0,0,0)));
        var field=DataSeriesSet.class.getDeclaredField("availableSeries");field.setAccessible(true);field.set(registry,list);
        var derived=DataSeriesSet.class.getDeclaredField("availableDerivedSeries");derived.setAccessible(true);derived.set(registry,new ArrayList<DataSeries>());
        var loaded=new DataSeriesSerializer().fromString(registry,configuration.getData());
        var rows=new ArrayList<Object>();for(var series:loaded)rows.add(Map.of("id",series.getUUID(),"visible",series.isVisible(),"width",series.getLineWidth(),"style",series.getLineStyle().name()));
        var row=new LinkedHashMap<String,Object>();row.put("set",key);row.put("id",configuration.getUUID());row.put("name",configuration.getName());row.put("data",configuration.getData());row.put("loadedSeries",rows);output.add(row);
      }
    }
    System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(Map.of("profiles",output,"method","ClientFactory + DataSeriesSerializer.fromString with explicit headless original series registry")));
  }
}
