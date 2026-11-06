import java.util.*;
import com.jayway.jsonpath.*;
import com.google.gson.GsonBuilder;

public class JsonFilterOracle {
  public static void main(String[] args) {
    String body="""
      {"rows":[{"id":"n0","x":0,"active":false},{"id":"n1","x":1,"active":true},{"id":"n2","x":2,"active":true},{"id":"s1","x":"1","active":false},{"id":"s2","x":"2","active":true},{"id":"s01","x":"01"},{"id":"s10","x":"1.0"},{"id":"s100","x":"1.00"},{"id":"smzero","x":"-0.0"},{"id":"szero","x":"0"},{"id":"szeroDecimal","x":"0.0"},{"id":"shundred","x":"100.00"},{"id":"sci","x":"1e0"},{"id":"decimal","x":1.0},{"id":"null","x":null},{"id":"missing"},{"id":"bool","x":true},{"id":"escaped","x":"a'b\\\\c","meta":{"tag":"ok"},"weird key":"yes","a.b":"v"}]}
      """;
    String[] queries={
      "$.rows[?(@.x == 1)].id", "$.rows[?(@.x == 1.00)].id", "$.rows[?(@.x == -0.0)].id", "$.rows[?(@.x == 0)].id", "$.rows[?(@.x == 100.00)].id", "$.rows[?(@.x == '01')].id", "$.rows[?(@.x == 1.0)].id", "$.rows[?(@.x === '1')].id", "$.rows[?(@.x !== 1)].id", "$.rows[?(@.x > null)].id", "$.rows[?(@.x < null)].id", "$.rows[?(@.x == '1')].id", "$.rows[?(@.x != 1)].id", "$.rows[?(@.x > 1)].id", "$.rows[?(@.x >= 1)].id", "$.rows[?(@.x < 1)].id", "$.rows[?(@.x <= 1)].id", "$.rows[?(@.x > '1')].id", "$.rows[?(@.x == null)].id", "$.rows[?(@.x != null)].id", "$.rows[?(@.x)].id", "$.rows[?(!@.x)].id", "$.rows[?(@.x == true)].id", "$.rows[?(@.active)].id", "$.rows[?(@.active == true)].id", "$.rows[?(@.active == false)].id",
      "$.rows[?(@.x == 1 || @.x == 2)].id", "$.rows[?(@.x >= 1 && @.active == true)].id", "$.rows[?(@.x == 0 || @.x == 1 && @.active == true)].id", "$.rows[?((@.x == 0 || @.x == 1) && @.active == true)].id", "$.rows[?(@.meta.tag == 'ok')].id", "$.rows[?(@['weird key'] == 'yes')].id", "$.rows[?(@['a.b'] == 'v')].id", "$.rows[?(@.meta)].id", "$.rows[?(@.meta != null)].id", "$.rows[?(@.meta.tag)].id", "$.rows[?(!@.meta.tag)].id", "$.rows[?(@.x == 'a\\tb')].id", "$.rows[?(@.x == 'a\\u0027b')].id", "$.rows[?(((@.x == 1)))].id", "$.rows[?(@.x == 1 || (@.x == 2 && @.active == true))].id", "$.rows[?(@['meta']['tag'] == 'ok')].id", "$.rows[?(@.x == \"1\")].id", "$.rows[?(@.x == 'a\\'b\\\\c')].id", "$.rows[?(@.x =~ /1/)].id", "$.rows[?(@.x in [1,2])].id", "$.rows[?(@.x == 1 &&)].id", "$.rows[?(@.x === 1)].id"
    };
    var output=new ArrayList<Object>();
    for (String query:queries) {
      var row=new LinkedHashMap<String,Object>();row.put("path",query);
      try {var config=Configuration.defaultConfiguration().addOptions(Option.ALWAYS_RETURN_LIST).addOptions(Option.DEFAULT_PATH_LEAF_TO_NULL); var context=JsonPath.parse(body,config); row.put("result",context.read(query));}
      catch(Exception e){row.put("error",e.getClass().getName()+": "+e.getMessage());}
      output.add(row);
    }
    System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(Map.of("body",body,"options",List.of("ALWAYS_RETURN_LIST","DEFAULT_PATH_LEAF_TO_NULL"),"cases",output)));
  }
}
