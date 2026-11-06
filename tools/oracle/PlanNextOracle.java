import java.time.*;
import java.util.*;
import com.google.gson.GsonBuilder;
import name.abuchen.portfolio.model.*;
/** Original PP scheduling using actual InvestmentPlan.next implementation. */
public class PlanNextOracle {
 public static void main(String[] args) {
  java.util.Locale.setDefault(java.util.Locale.GERMANY);
  var out=new ArrayList<Object>();
  for (String start:List.of("2024-01-31","2024-02-29","2024-03-18","2025-01-15","2025-01-01"))
   for (int interval:new int[]{1,2,3,6,12,101,102,104})
    for (int shift:new int[]{-20,-7,0,1,3,15,27}) {
     LocalDate date=LocalDate.parse(start);var plan=new InvestmentPlan("Synthetic");plan.setStart(date);plan.setInterval(interval);
     var t=new AccountTransaction();t.setDateTime(date.plusDays(shift).atStartOfDay());plan.getTransactions().add(t);
     try { out.add(Map.of("start",start,"interval",interval,"last",date.plusDays(shift).toString(),"next",plan.getDateOfNextTransactionToBeGenerated().toString())); }
     catch(Exception e){out.add(Map.of("start",start,"interval",interval,"last",date.plusDays(shift).toString(),"error",e.toString()));}
    }
  System.out.println(new GsonBuilder().setPrettyPrinting().create().toJson(out));
 }
}
