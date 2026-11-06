import java.util.*;
import com.jayway.jsonpath.*;
import com.google.gson.GsonBuilder;

public class JsonFilterEdgeOracle {
  public static void main(String[] args) {
    String body="""
      {"rows":[{"id":"bigA","v":9007199254740992},{"id":"bigB","v":9007199254740993},{"id":"bigC","v":9223372036854775807},{"id":"overflow","v":9223372036854775808},{"id":"preciseA","v":0.12345678901234567890123456789},{"id":"preciseB","v":0.12345678901234567890123456788},{"id":"expA","v":1e3},{"id":"expB","v":1e-30},{"id":"accent1","v":"é"},{"id":"accent2","v":"é"},{"id":"quote","a]b":"yes","v":"x]y"}],"object":{"a":{"id":"oa","v":1},"b":{"id":"ob","v":2}},"single":{"id":"single","v":1}}
      """;
    String[] expressions={
      "$.rows[?(@.v == 9007199254740992)].id", "$.rows[?(@.v == 9007199254740993)].id", "$.rows[?(@.v > 9007199254740992)].id", "$.rows[?(@.v == 9223372036854775807)].id", "$.rows[?(@.v == 9223372036854775808)].id", "$.rows[?(@.v == 0.12345678901234567890123456789)].id", "$.rows[?(@.v == 0.12345678901234567890123456788)].id", "$.rows[?(@.v == 1e3)].id", "$.rows[?(@.v == 1e-30)].id", "$.rows[?(@.v == 'é')].id", "$.rows[?(@.v == 'é')].id", "$.rows[?(@['a]b'] == 'yes')].id", "$.rows[?(@.v == 'x]y')].id", "$.object[?(@.v == 1)].id", "$.single[?(@.v == 1)].id", "$.object.*[?(@.v == 1)].id"};
    var config=Configuration.defaultConfiguration().addOptions(Option.ALWAYS_RETURN_LIST).addOptions(Option.DEFAULT_PATH_LEAF_TO_NULL);
    var ctx=JsonPath.parse(body,config); var rows=new ArrayList<Object>();
    for(String query:expressions){var out=new LinkedHashMap<String,Object>();out.put("path",query);try {out.put("result",ctx.read(query));}catch(Exception e){out.put("error",e.getClass().getName()+": "+e.getMessage());}rows.add(out);}
    var scalars=new ArrayList<Object>();for(int i=0;i<8;i++){Object v=((List<?>)ctx.read("$.rows["+i+"].v")).get(0);scalars.add(Map.of("index",i,"type",v.getClass().getName(),"value",v.toString()));}
    System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(Map.of("body",body,"cases",rows,"valueTypes",scalars,"options",List.of("ALWAYS_RETURN_LIST","DEFAULT_PATH_LEAF_TO_NULL"))));
  }
}
