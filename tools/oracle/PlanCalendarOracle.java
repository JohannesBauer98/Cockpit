import java.time.LocalDate;
import name.abuchen.portfolio.model.InvestmentPlan;
import name.abuchen.portfolio.model.Security;
public class PlanCalendarOracle {
 public static void main(String[] args) {
  java.util.Locale.setDefault(java.util.Locale.GERMANY);
  var plan=new InvestmentPlan("Synthetic"); plan.setStart(LocalDate.parse("2025-07-04"));
  var stock=new Security();stock.setCalendar("nyse");plan.setSecurity(stock);
  System.out.println("{\"calendar\":\"nyse\",\"start\":\"2025-07-04\",\"next\":\""+plan.getDateOfNextTransactionToBeGenerated()+"\"}");
 }
}
