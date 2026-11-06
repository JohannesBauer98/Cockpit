import java.nio.file.*;
import java.time.LocalDate;
import java.math.BigDecimal;
import java.math.MathContext;
import java.util.*;
import com.google.gson.GsonBuilder;
import name.abuchen.portfolio.model.*;
import name.abuchen.portfolio.money.*;
import name.abuchen.portfolio.snapshot.*;
import name.abuchen.portfolio.snapshot.security.LazySecurityPerformanceSnapshot;
import name.abuchen.portfolio.snapshot.filter.PortfolioClientFilter;
import name.abuchen.portfolio.snapshot.trades.TradeCollector;
import name.abuchen.portfolio.util.Interval;

/** Run the original Portfolio Performance classes. */
public class PortfolioOracle {
    private static final Map<String,NavigableMap<LocalDate,BigDecimal>> rates = new HashMap<>();
    private static BigDecimal eurRate(LocalDate date, String currency) {
        if (currency.equals("EUR")) return BigDecimal.ONE;
        var history = rates.get(currency);
        var entry = history == null ? null : history.floorEntry(date);
        if (entry == null) throw new IllegalArgumentException("The oracle needs an explicit reference rate for " + currency + " on " + date);
        return entry.getValue();
    }
    private record NativeCurrency(String getTermCurrency) implements CurrencyConverter {
        public ExchangeRate getRate(LocalDate date, String currency) {
            if (currency.equals(getTermCurrency)) return new ExchangeRate(date, BigDecimal.ONE);
            return new ExchangeRate(date, eurRate(date, getTermCurrency).divide(eurRate(date, currency), MathContext.DECIMAL128));
        }
        public CurrencyConverter with(String currency) { return new NativeCurrency(currency); }
    }
    public static void main(String[] args) throws Exception {
        if (args.length > 3) {
            var factory = javax.xml.parsers.DocumentBuilderFactory.newInstance();
            factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
            var xml = factory.newDocumentBuilder().parse(Path.of(args[3]).toFile());
            var cubes = xml.getElementsByTagName("Cube");
            for (int i = 0; i < cubes.getLength(); i++) {
                var cube = (org.w3c.dom.Element)cubes.item(i);
                if (!cube.hasAttribute("currency")) continue;
                var parent = (org.w3c.dom.Element)cube.getParentNode();
                rates.computeIfAbsent(cube.getAttribute("currency"), key -> new TreeMap<>()).put(LocalDate.parse(parent.getAttribute("time")), new BigDecimal(cube.getAttribute("rate")));
            }
        }
        int identityPerturb=Integer.parseInt(System.getenv().getOrDefault("PP_ORACLE_HASH_PERTURB","0"));for(int i=0;i<identityPerturb;i++)System.identityHashCode(new Object());
        Client client = ClientFactory.load(Files.newBufferedReader(Path.of(args[0])));
        var clientFilterDefinitions = client.getSettings().getConfigurationSet(ConfigurationSet.WellKnownConfigurationSets.CLIENT_FILTER_DEFINITIONS).getConfigurations().map(c -> Map.of("id", c.getUUID(), "name", c.getName(), "data", c.getData())).toList();
        String weightedFixture = System.getenv("PP_ORACLE_MAKE_WEIGHTED_TRANSFER");
        if (weightedFixture != null) {
            var a=client.getAccounts().get(0);var b=client.getAccounts().get(1);b.setCurrencyCode("USD");for(var t:b.getTransactions())t.setCurrencyCode("USD");
            var cash=new AccountTransferEntry(a,b);cash.setDate(LocalDate.of(2025,2,1).atStartOfDay());cash.getSourceTransaction().setCurrencyCode("EUR");cash.getSourceTransaction().setAmount(10000);cash.getTargetTransaction().setCurrencyCode("USD");cash.getTargetTransaction().setAmount(12000);cash.getSourceTransaction().addUnit(new Transaction.Unit(Transaction.Unit.Type.GROSS_VALUE,Money.of("EUR",10000),Money.of("USD",12000),new BigDecimal("0.8333333333")));cash.insert();
            var securities=new PortfolioTransferEntry(client.getPortfolios().get(0),client.getPortfolios().get(1));securities.setDate(LocalDate.of(2025,4,1).atStartOfDay());securities.setCurrencyCode("EUR");securities.setAmount(10000);securities.setShares(100000000L);securities.setSecurity(client.getSecurities().get(0));securities.insert();ClientFactory.save(client,Path.of(weightedFixture).toFile());
        }
        String unusualFixture = System.getenv("PP_ORACLE_MAKE_UNUSUAL_PAIR");
        if (unusualFixture != null) {
            var entry=new BuySellEntry(client.getPortfolios().get(0),client.getAccounts().get(0));
            entry.setType(PortfolioTransaction.Type.BUY);entry.setDate(LocalDate.of(2024,2,1).atTime(10,0));entry.setCurrencyCode("EUR");entry.setAmount(20000);entry.setShares(200000000L);entry.setSecurity(client.getSecurities().get(0));entry.insert();
            entry.getAccountTransaction().setDateTime(LocalDate.of(2024,2,2).atTime(11,0));entry.getAccountTransaction().setShares(100000000L);entry.getAccountTransaction().addUnit(new Transaction.Unit(Transaction.Unit.Type.FEE,Money.of("EUR",100)));
            ClientFactory.save(client,Path.of(unusualFixture).toFile());
        }
        String transferFixture = System.getenv("PP_ORACLE_MAKE_TRANSFER");
        if (transferFixture != null) {
            var source = new Portfolio("Short transfer source"); source.setReferenceAccount(client.getAccounts().get(0)); client.addPortfolio(source);
            var entry = new PortfolioTransferEntry(source,client.getPortfolios().get(0));
            entry.setDate(LocalDate.of(2024,7,1).atStartOfDay()); entry.setSecurity(client.getSecurities().get(0)); entry.setCurrencyCode("EUR"); entry.setShares(500000000L); entry.insert();
            ClientFactory.save(client, Path.of(transferFixture).toFile());
        }
        String portfolioFilter=System.getenv("PP_ORACLE_PORTFOLIO"), accountFilter=System.getenv("PP_ORACLE_ACCOUNT");
        String portfolioFilters=System.getenv("PP_ORACLE_PORTFOLIOS"), accountFilters=System.getenv("PP_ORACLE_ACCOUNTS");
        if(portfolioFilters!=null || accountFilters!=null) {
            var pids=new HashSet<>(Arrays.asList((portfolioFilters==null?"":portfolioFilters).split(",")));var aids=new HashSet<>(Arrays.asList((accountFilters==null?"":accountFilters).split(",")));
            var selectedPortfolios=client.getPortfolios().stream().filter(x->pids.contains(x.getUUID())).toList();var selectedAccounts=client.getAccounts().stream().filter(x->aids.contains(x.getUUID())).toList();var weights=new HashMap<Object,Integer>();var rawWeights=System.getenv("PP_ORACLE_WEIGHTS");if(rawWeights!=null)for(var item:rawWeights.split(",")){var parts=item.split(":");var id=parts[0];var weight=Integer.parseInt(parts[1]);for(var x:selectedPortfolios)if(x.getUUID().equals(id))weights.put(x,weight);for(var x:selectedAccounts)if(x.getUUID().equals(id))weights.put(x,weight);}client=new PortfolioClientFilter(selectedPortfolios,selectedAccounts,weights).filter(client);
        }
        else if(portfolioFilter!=null) {var p=client.getPortfolios().stream().filter(x->x.getUUID().equals(portfolioFilter)).findFirst().orElseThrow(); client=new PortfolioClientFilter(p,p.getReferenceAccount()).filter(client);}
        else if(accountFilter!=null) {var a=client.getAccounts().stream().filter(x->x.getUUID().equals(accountFilter)).findFirst().orElseThrow();client=new PortfolioClientFilter(Collections.emptyList(),List.of(a)).filter(client);}

        LocalDate date = LocalDate.parse(args[1]);
        var result = new LinkedHashMap<String,Object>();
        if ("1".equals(System.getenv("PP_ORACLE_EVENTS"))) {
            var rows = new ArrayList<Object>();
            for (var security : client.getSecurities()) for (var event : security.getEvents()) {
                var row = new LinkedHashMap<String,Object>();
                row.put("securityId", security.getUUID()); row.put("date", event.getDate().toString());
                row.put("type", event.getType().name()); row.put("details", event.getDetails()); row.put("source", event.getSource());
                row.put("userEditable", event.getType().isUserEditable());
                if (event instanceof SecurityEvent.DividendEvent dividend) {
                    row.put("paymentDate", dividend.getPaymentDate().toString());
                    row.put("amount", Long.toString(dividend.getAmount().getAmount())); row.put("currency", dividend.getAmount().getCurrencyCode());
                }
                rows.add(row);
            }
            result.put("securityEvents", rows);
        }
        result.put("clientFilterDefinitions", clientFilterDefinitions);
        result.put("date", date.toString());
        result.put("baseCurrency", client.getBaseCurrency());
        result.put("units", Map.of("money", "minor units (10^2)", "shares", "10^8", "quote", "10^8"));
        result.put("counts", Map.of("securities", client.getSecurities().size(), "accounts", client.getAccounts().size(), "portfolios", client.getPortfolios().size()));
        var balances = new ArrayList<Object>();
        for (Account account : client.getAccounts()) {
            var snapshot = AccountSnapshot.create(account, new NativeCurrency(account.getCurrencyCode()), date);
            balances.add(Map.of("accountId", account.getUUID(), "currency", account.getCurrencyCode(), "balance", Long.toString(snapshot.getUnconvertedFunds().getAmount())));
        }
        result.put("balances", balances);
        var attributeDefinitions = client.getSettings().getAttributeTypes().filter(t -> t.getTarget() == Security.class).map(t -> Map.of("id",t.getId(),"name",t.getName(),"target",t.getTarget().getName(),"type",t.getType().getName())).toList();
        result.put("securityAttributeDefinitions", attributeDefinitions);
        var securityAttributes = new ArrayList<Object>();
        for (var security : client.getSecurities()) {
            var values = new TreeMap<String,Object>();
            for (var entry : security.getAttributes().getMap().entrySet()) {
                var value = entry.getValue();
                if (value instanceof LocalDate d) values.put(entry.getKey(),Map.of("kind","date","date",d.toString()));
                else if (value instanceof LimitPrice limit) values.put(entry.getKey(),Map.of("kind","limit","operator",limit.getRelationalOperator().name(),"value",Long.toString(limit.getValue())));
                else values.put(entry.getKey(),Map.of("kind","other","value",String.valueOf(value)));
            }
            if(!values.isEmpty()) securityAttributes.add(Map.of("securityId",security.getUUID(),"values",values));
        }
        result.put("securityAttributes",securityAttributes);

        var plans = new ArrayList<Object>();
        for (InvestmentPlan plan : client.getPlans()) { var p = new LinkedHashMap<String,Object>(); p.put("name",plan.getName()); p.put("accountId",plan.getAccount()==null?null:plan.getAccount().getUUID()); p.put("securityId",plan.getSecurity()==null?null:plan.getSecurity().getUUID()); p.put("portfolioId",plan.getPortfolio()==null?null:plan.getPortfolio().getUUID()); p.put("start",plan.getStart().toString()); p.put("interval",plan.getInterval()); p.put("amount",Long.toString(plan.getAmount())); p.put("fees",Long.toString(plan.getFees())); p.put("taxes",Long.toString(plan.getTaxes())); p.put("type",plan.getPlanType()==null?null:plan.getPlanType().toString()); p.put("transactionCount",plan.getTransactions().size()); p.put("nextDate",plan.getDateOfNextTransactionToBeGenerated().toString()); plans.add(p); }
        result.put("plans",plans);
        result.put("dashboards",client.getDashboards().map(d -> Map.of("id",d.getId(),"name",d.getName(),"columns",d.getColumns().size(),"widgets",d.getColumns().stream().mapToInt(c -> c.getWidgets().size()).sum())).toList());
        var holdings = new ArrayList<Object>();
        for (Portfolio portfolio : client.getPortfolios()) {
            var snapshot = PortfolioSnapshot.create(portfolio, new NativeCurrency(client.getBaseCurrency()), date);
            for (SecurityPosition position : snapshot.getPositions()) {
                holdings.add(Map.of("portfolioId", portfolio.getUUID(), "securityId", position.getSecurity().getUUID(), "currency", position.getSecurity().getCurrencyCode(), "shares", Long.toString(position.getShares()), "price", Long.toString(position.getPrice().getValue()), "value", Long.toString(position.calculateValue().getAmount())));
            }
        }
        holdings.sort(Comparator.comparing(Object::toString));
        result.put("holdings", holdings);
        if (args.length > 2) {
            LocalDate start = LocalDate.parse(args[2]);
            if (!start.isBefore(date)) throw new IllegalArgumentException("The start date must precede the end date");
            var converter = new NativeCurrency(client.getBaseCurrency());
            var snapshotStart = ClientSnapshot.create(client, converter, start);
            var snapshotEnd = ClientSnapshot.create(client, converter, date);
            var warnings = new ArrayList<Exception>();
            var index = PerformanceIndex.forClient(client, converter, Interval.of(start, date), warnings);
            var performance = new LinkedHashMap<String,Object>();
            performance.put("startExclusive", start.toString());
            performance.put("endInclusive", date.toString());
            performance.put("rateUnit", "ratio; multiply by 100 for percentage");
            performance.put("irr", Double.toString(ClientIRRYield.create(client, snapshotStart, snapshotEnd).getIrr()));
            performance.put("twr", Double.toString(index.getFinalAccumulatedPercentage()));
            performance.put("startValue", Long.toString(snapshotStart.getMonetaryAssets().getAmount()));
            performance.put("endValue", Long.toString(snapshotEnd.getMonetaryAssets().getAmount()));
            performance.put("warnings", warnings.stream().map(Exception::toString).toList());
            result.put("performance", performance);
            var risk = new LinkedHashMap<String,Object>();
            var drawdown = index.getDrawdown(); var volatility = index.getVolatility();
            risk.put("annualizedVolatility", Double.toString(volatility.getAnnualizedStandardDeviation()));
            risk.put("periodVolatility", Double.toString(volatility.getStandardDeviation()));
            risk.put("downsideDeviation", Double.toString(volatility.getSemiDeviation()));
            risk.put("maxDrawdown", Double.toString(drawdown.getMaxDrawdown()));
            risk.put("maxDrawdownStart", drawdown.getIntervalOfMaxDrawdown().getStart().toString());
            risk.put("maxDrawdownEnd", drawdown.getIntervalOfMaxDrawdown().getEnd().toString());
            risk.put("longestDrawdownDays", drawdown.getMaxDrawdownDuration().getDays());
            risk.put("longestRecoveryDays", drawdown.getLongestRecoveryTime().getDays());
            result.put("risk", risk);
            var attribution=new LinkedHashMap<String,Object>();var perfSnap=new ClientPerformanceSnapshot(client,converter,Interval.of(start,date));
            for(var type:ClientPerformanceSnapshot.CategoryType.values())attribution.put(type.name(),Long.toString(perfSnap.getValue(type).getAmount()));
            result.put("attribution",attribution);
            var averageAttribution=new LinkedHashMap<String,Object>();var averageSnapshot=new ClientPerformanceSnapshot(client,converter,Interval.of(start,date),false);
            for(var type:ClientPerformanceSnapshot.CategoryType.values())averageAttribution.put(type.name(),Long.toString(averageSnapshot.getValue(type).getAmount()));
            result.put("attributionMovingAverage",averageAttribution);
            var attributionPositions=new ArrayList<Object>();
            for(var type:ClientPerformanceSnapshot.CategoryType.values()) {var category=perfSnap.getCategoryByType(type); if(category==null)continue;for(var position:category.getPositions()) {var row=new LinkedHashMap<String,Object>();row.put("category",type.name());row.put("securityId",position.getSecurity()==null?null:position.getSecurity().getUUID());row.put("label",position.getLabel());row.put("value",Long.toString(position.getValue().getAmount()));attributionPositions.add(row);}}
            result.put("attributionPositions",attributionPositions);

            var records = new ArrayList<Object>();
            for (var record : LazySecurityPerformanceSnapshot.create(client, converter, Interval.of(start,date)).getRecords()) {
                var r = new LinkedHashMap<String,Object>(); r.put("securityId", record.getSecurity().getUUID());
                r.put("shares", Long.toString(record.getSharesHeld())); r.put("startValue", Long.toString(record.getOpeningValue().getAmount()));
                r.put("endValue", Long.toString(record.getMarketValue().getAmount())); r.put("dividends", Long.toString(record.getSumOfDividends().getAmount()));
                r.put("irr", Double.toString(record.getIrr())); r.put("twr", Double.toString(record.getTrueTimeWeightedRateOfReturn()));
                if ("1".equals(System.getenv("PP_ORACLE_DEPOT_GAINS"))) {
                    for (var method:List.of(CostMethod.FIFO,CostMethod.MOVING_AVERAGE)) {
                        String key=method==CostMethod.FIFO ? "fifo" : "movingAverage";
                        r.put(key+"Gain",Long.toString(record.getCapitalGainsOnHoldings(method).getAmount()));
                        r.put(key+"GainRatio",Double.toString(record.getCapitalGainsOnHoldingsPercent(method)));
                    }
                }
                r.put("fifoCost",Long.toString(record.getCost(CostMethod.FIFO,TaxesAndFees.INCLUDED).getAmount())); r.put("movingAverageCost",Long.toString(record.getCost(CostMethod.MOVING_AVERAGE,TaxesAndFees.INCLUDED).getAmount())); r.put("fees", Long.toString(record.getFees().getAmount())); r.put("taxes", Long.toString(record.getTaxes().getAmount())); records.add(r);
            }
            result.put("securityPerformance", records);
            if ("1".equals(System.getenv("PP_ORACLE_FIFO_LOTS"))) {
                var allLots=new ArrayList<Object>();var calcType=Class.forName("name.abuchen.portfolio.snapshot.security.CostCalculation");var calcBase=Class.forName("name.abuchen.portfolio.snapshot.security.Calculation");var perform=calcBase.getDeclaredMethod("perform",Class.class,CurrencyConverter.class,Security.class,List.class);perform.setAccessible(true);var fifo=calcType.getDeclaredField("fifo");fifo.setAccessible(true);
                for(var term:System.getenv().getOrDefault("PP_ORACLE_LOT_CURRENCIES",client.getBaseCurrency()).split(",")) {var lotConverter=new NativeCurrency(term);for(var lotRecord:LazySecurityPerformanceSnapshot.create(client,lotConverter,Interval.of(start,date)).getRecords()) {var calculation=perform.invoke(null,calcType,lotConverter,lotRecord.getSecurity(),lotRecord.getLineItems());for(var lot:(List<?>)fifo.get(calculation)){var owner=lot.getClass().getDeclaredField("owner");var sharesField=lot.getClass().getDeclaredField("shares");var gross=lot.getClass().getDeclaredField("grossAmount");var net=lot.getClass().getDeclaredField("netAmount");for(var field:List.of(owner,sharesField,gross,net))field.setAccessible(true);var vehicle=owner.get(lot);if(vehicle instanceof Portfolio portfolio)allLots.add(Map.of("securityId",lotRecord.getSecurity().getUUID(),"portfolioId",portfolio.getUUID(),"currency",term,"shares",Long.toString(sharesField.getLong(lot)),"gross",Long.toString(gross.getLong(lot)),"net",Long.toString(net.getLong(lot))));}}}allLots.sort(Comparator.comparing(Object::toString));result.put("fifoLots",allLots);
            }
            var benchmarks = new ArrayList<Object>();
            for (var security:client.getSecurities()) {var b=PerformanceIndex.forSecurity(index,security);var r=new LinkedHashMap<String,Object>();r.put("securityId",security.getUUID());r.put("start",b.getActualInterval().getStart().toString());r.put("end",b.getActualInterval().getEnd().toString());r.put("return",Double.toString(b.getFinalAccumulatedPercentage()));r.put("irr",Double.toString(b.getPerformanceIRR()));r.put("periodVolatility",Double.toString(b.getVolatility().getStandardDeviation()));r.put("annualizedVolatility",Double.toString(b.getVolatility().getAnnualizedStandardDeviation()));r.put("downsideDeviation",Double.toString(b.getVolatility().getSemiDeviation()));r.put("maxDrawdown",Double.toString(b.getDrawdown().getMaxDrawdown()));benchmarks.add(r);}
            result.put("benchmarks",benchmarks);
        }
        if ("1".equals(System.getenv("PP_ORACLE_TRADES"))) {
            var trades=new ArrayList<Object>();var tradeErrors=new ArrayList<Object>();var collector=new TradeCollector(client,new NativeCurrency(client.getBaseCurrency()));
            for (var security:client.getSecurities()) try { for(var trade:collector.collect(security)) if(trade.getEnd().isPresent()) {var item=new LinkedHashMap<String,Object>();item.put("securityId",security.getUUID());item.put("portfolioId",trade.getPortfolio().getUUID());item.put("start",trade.getStart().toString());item.put("end",trade.getEnd().get().toString());item.put("shares",Long.toString(trade.getShares()));item.put("entryValue",Long.toString(trade.getEntryValue().getAmount()));item.put("exitValue",Long.toString(trade.getExitValue().getAmount()));item.put("profitLoss",Long.toString(trade.getProfitLoss().getAmount()));item.put("return",Double.toString(trade.getReturn()));item.put("irr",Double.toString(trade.getIRR()));item.put("holdingDays",trade.getHoldingPeriod());item.put("long",trade.isLong());item.put("grossEntry",Long.toString(trade.getEntryValueWithoutTaxesAndFees().getAmount()));item.put("grossExit",Long.toString(trade.getExitValueWithoutTaxesAndFees().getAmount()));var averageGross=trade.getEntryValueMovingAverageWithoutTaxesAndFees();item.put("movingAverageGrossEntry",averageGross==null?null:Long.toString(averageGross.getAmount()));trades.add(item);} } catch (Exception e) {tradeErrors.add(Map.of("securityId",security.getUUID(),"type",e.getClass().getSimpleName(),"message",e.getMessage()));}
            result.put("trades",trades); result.put("tradeErrors",tradeErrors);
        }
        if ("1".equals(System.getenv("PP_ORACLE_IRR"))) {
            var cases=new ArrayList<Object>();var dates=List.of(LocalDate.parse("2021-01-01"),LocalDate.parse("2022-01-01"),LocalDate.parse("2023-01-01"));
            for(var values:List.of(List.of(-100d,230d,-132d),List.of(-100d,0d,121d),List.of(-100d,90d,0d),List.of(-100d,0d,1d),List.of(-100d,0d,100000d),List.of(100d,0d,10d),List.of(-100d,0d,0d))) cases.add(Map.of("values",values,"irr",Double.toString(name.abuchen.portfolio.math.IRR.calculate(dates,values))));
            cases.add(Map.of("values",List.of(-100d,100d),"sameDay",true,"irr",Double.toString(name.abuchen.portfolio.math.IRR.calculate(List.of(dates.get(0),dates.get(0)),List.of(-100d,100d)))));result.put("irrCases",cases);
        }
        if ("1".equals(System.getenv("PP_ORACLE_EONIA"))) {
            var converter=new name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter(name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter.InterestRateType.ACT_360);var ratesList=new ArrayList<name.abuchen.portfolio.util.Pair<LocalDate,BigDecimal>>();
            String[][] input={{"2019-09-26","0.1"},{"2019-09-27","0.12"},{"2019-09-30","0.15"},{"2019-10-01","0.2"},{"2019-10-02","0.21"},{"2019-10-03","0"}};
            for(var point:input)ratesList.add(new name.abuchen.portfolio.util.Pair<>(LocalDate.parse(point[0]),new BigDecimal(point[1]).subtract(new BigDecimal("0.085"))));
            var index=converter.convertBigDecimal(ratesList,name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter.Interval.DAILY,name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter.Maturity.OVER_NIGHT);var anchor=index.stream().filter(p->!p.getLeft().isBefore(LocalDate.parse("2019-10-01"))).findFirst().orElseThrow().getRight();var factor=new BigDecimal("10000000000").divide(anchor,20,java.math.RoundingMode.HALF_EVEN);
            var prices=index.stream().filter(p->p.getLeft().isBefore(LocalDate.parse("2019-10-01"))).map(p->Map.of("date",p.getLeft().toString(),"value",Long.toString(name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter.toLatestSecurityPrice(p.getLeft(),p.getRight().multiply(factor)).getValue()))).toList();result.put("eoniaPrices",prices);
        }
        if ("1".equals(System.getenv("PP_ORACLE_PAYMENTS"))) {
            var outputs=new ArrayList<Object>();
            for(var mode:List.of(name.abuchen.portfolio.ui.views.payments.PaymentsViewModel.Mode.DIVIDENDS,name.abuchen.portfolio.ui.views.payments.PaymentsViewModel.Mode.INTEREST,name.abuchen.portfolio.ui.views.payments.PaymentsViewModel.Mode.EARNINGS,name.abuchen.portfolio.ui.views.payments.PaymentsViewModel.Mode.TAXES,name.abuchen.portfolio.ui.views.payments.PaymentsViewModel.Mode.FEES,name.abuchen.portfolio.ui.views.payments.PaymentsViewModel.Mode.SAVING,name.abuchen.portfolio.ui.views.payments.PaymentsViewModel.Mode.TRADES,name.abuchen.portfolio.ui.views.payments.PaymentsViewModel.Mode.ALL)) for(boolean gross:List.of(false,true)) for(var costMethod:List.of(CostMethod.FIFO,CostMethod.MOVING_AVERAGE)) {
                var model=new name.abuchen.portfolio.ui.views.payments.PaymentsViewModel(new NativeCurrency(client.getBaseCurrency()),client);model.configure(2024,mode,gross,false,costMethod);var rows=new ArrayList<Object>();for(var line:model.getLines())for(int i=0;i<line.getNoOfMonths();i++)if(line.getValue(i)!=0)rows.add(Map.of("vehicleId",line.getVehicle().getUUID(),"month",LocalDate.of(2024,1,1).plusMonths(i).toString().substring(0,7),"amount",Long.toString(line.getValue(i))));rows.sort(Comparator.comparing(Object::toString));outputs.add(Map.of("mode",mode.name(),"gross",gross,"costMethod",costMethod.name(),"rows",rows));
            }result.put("payments",outputs);result.put("paymentsDate",LocalDate.now().toString());
        }
        if ("1".equals(System.getenv("PP_ORACLE_INTEREST_LONG"))) {
            var converter=new name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter(name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter.InterestRateType.ACT_360);var results=new ArrayList<Object>();
            for(var maturity:List.of(name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter.Maturity.OVER_NIGHT,name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter.Maturity.TEN_YEARS)) {
                var ratesList=new ArrayList<name.abuchen.portfolio.util.Pair<LocalDate,BigDecimal>>();for(int i=0;i<240;i++)ratesList.add(new name.abuchen.portfolio.util.Pair<>(LocalDate.parse("2000-01-01").plusMonths(i),BigDecimal.valueOf((i%41)-20,1)));
                var rows=converter.convert(ratesList,name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter.Interval.MONTHLY,maturity).stream().map(p->Map.of("date",p.getDate().toString(),"value",Long.toString(p.getValue()))).toList();results.add(Map.of("maturity",maturity.name(),"prices",rows));
            }result.put("longInterestRatePrices",results);
        }
        if ("1".equals(System.getenv("PP_ORACLE_INTEREST"))) {
            var converter=new name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter(name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter.InterestRateType.ACT_360);var results=new ArrayList<Object>();
            for(var maturity:name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter.Maturity.values()) for(var interval:name.abuchen.portfolio.online.InterestRateToSecurityPricesConverter.Interval.values()) {
                var ratesList=new ArrayList<name.abuchen.portfolio.util.Pair<LocalDate,BigDecimal>>();ratesList.add(new name.abuchen.portfolio.util.Pair<>(LocalDate.parse("2024-01-02"),new BigDecimal("-0.25")));ratesList.add(new name.abuchen.portfolio.util.Pair<>(LocalDate.parse("2024-01-05"),new BigDecimal("1.75")));ratesList.add(new name.abuchen.portfolio.util.Pair<>(LocalDate.parse("2024-03-01"),new BigDecimal("3.25")));ratesList.add(new name.abuchen.portfolio.util.Pair<>(LocalDate.parse("2024-07-01"),new BigDecimal("2.50")));
                var rows=converter.convert(ratesList,interval,maturity).stream().map(p->Map.of("date",p.getDate().toString(),"value",Long.toString(p.getValue()))).toList();results.add(Map.of("maturity",maturity.name(),"interval",interval.name(),"prices",rows));
            }result.put("interestRatePrices",results);
        }
        if ("1".equals(System.getenv("PP_ORACLE_FX_TOLERANCE"))) {
            var cases = new ArrayList<Object>();
            for (var sample : List.of(new String[]{"10000","12500","0.8"},new String[]{"10000","12500","0.803"},new String[]{"10000","12500","0.81"},new String[]{"1","2","0.8"},new String[]{"0","1","0.5"})) {
                boolean valid=Transaction.Unit.isWithinRoundingTolerance(Money.of("EUR",Long.parseLong(sample[0])),Money.of("USD",Long.parseLong(sample[1])),new BigDecimal(sample[2]));cases.add(Map.of("amount",sample[0],"forex",sample[1],"rate",sample[2],"valid",valid));
            } result.put("fxUnitTolerance",cases);
        }
        if ("1".equals(System.getenv("PP_ORACLE_LINEAR_REBALANCE"))) {
            double[][][] matrices={{{1,0},{0,1}},{{1,1},{2,2}},{{1,1,0},{0,1,1}},{{1,0},{0,1},{1,1}},{{1,0,0.25},{0,1,0.75}},{{1,0,0.75},{0,1,0.25}},{{1,0,0.6},{0,1,0.4}},{{1,1,1},{2,2,2},{0,0,0}}};
            long[][] targets={{300,700},{1000,2100},{500,800},{300,500,1000},{-35000,55479},{-2798,4500},{-24175,24175},{900,1800,200}};long[] totals={1000,1000,1300,800,20479,1702,0,900};var results=new ArrayList<Object>();
            for(int index=0;index<matrices.length;index++){var matrix=matrices[index];var values=new ArrayList<Account>();for(int i=0;i<matrix[0].length;i++)values.add(new Account("v"+i));var solver=new name.abuchen.portfolio.math.Rebalancer.FixedSumRebalancer(Money.of("EUR",totals[index]));for(int i=0;i<matrix.length;i++){var terms=new LinkedHashMap<InvestmentVehicle,Double>();for(int k=0;k<values.size();k++)if(matrix[i][k]!=0)terms.put(values.get(k),matrix[i][k]);solver.addConstraint(new name.abuchen.portfolio.math.Rebalancer.RebalancingConstraint(terms,Money.of("EUR",targets[index][i])));}var solution=solver.solve();var items=new ArrayList<Object>();for(var v:values){var money=solution.getMoney(v);if(money!=null)items.add(Map.of("id",v.getName(),"cents",money.getAmount(),"exact",solution.isExact(v),"ambiguous",solution.isAmbigous(v)));}results.add(Map.of("matrix",matrix,"target",targets[index],"total",totals[index],"items",items));}result.put("linearRebalancing",results);
        }
        if ("1".equals(System.getenv("PP_ORACLE_SVD"))) {
            double[][][] matrices={{{1,0},{0,1}},{{1,1},{2,2}},{{1,1,0},{0,1,1}},{{1,0},{0,1},{1,1}},{{0,0},{0,0}},{{1,0,0.25},{0,1,0.75}},{{1,0,0.75},{0,1,0.25}},{{1,0,0.6},{0,1,0.4}},{{0.0001,1},{1,0.0001}},{{1,1,1},{2,2,2},{0,0,0}},{{1,0,1},{0,1,1},{1,1,0},{1,1,1}}};
            double[][] targets={{3,7},{10,21},{5,8},{3,5,10},{10,20},{-35000,55479},{-2798,4500},{-24175,24175},{1,2},{9,18,2},{4,5,6,8}};var results=new ArrayList<Object>();
            for(int caseIndex=0;caseIndex<matrices.length;caseIndex++){double[][] a=matrices[caseIndex];double[] b=targets[caseIndex];int rows=Math.max(a.length,a[0].length),cols=a[0].length;double[][] padded=new double[rows][cols];double[] rhs=Arrays.copyOf(b,rows);for(int i=0;i<a.length;i++)padded[i]=Arrays.copyOf(a[i],cols);var svd=new org.apache.commons.math3.linear.SingularValueDecomposition(new org.apache.commons.math3.linear.Array2DRowRealMatrix(padded));var answer=svd.getSolver().solve(new org.apache.commons.math3.linear.ArrayRealVector(rhs)).toArray();double tolerance=Math.max(Math.max(a.length,cols)*svd.getSingularValues()[0]*0x1.0p-50,Math.sqrt(org.apache.commons.math3.util.Precision.SAFE_MIN));var ambiguity=new ArrayList<Boolean>();for(int i=0;i<cols;i++){boolean flag=false;for(int k=svd.getRank();k<cols;k++)flag|=Math.abs(svd.getV().getEntry(i,k))>=tolerance;ambiguity.add(flag);}results.add(Map.of("matrix",a,"target",b,"solution",answer,"rounded",Arrays.stream(answer).mapToLong(Math::round).toArray(),"rank",svd.getRank(),"ambiguous",ambiguity));}result.put("svdCases",results);
        }
        if ("1".equals(System.getenv("PP_ORACLE_QUOTE_QUALITY"))) {
            var qualityRows=new ArrayList<Object>();
            for(var calendar:List.of("default","empty","first-of-the-month","unknown")) {
                var security=new Security("Quality","EUR");security.setFeed("MANUAL");security.setCalendar(calendar);
                for(var day:List.of("2025-01-02","2025-01-06","2025-01-11","2025-01-12","2025-01-14"))security.addPrice(new SecurityPrice(LocalDate.parse(day),100000000L));
                var quality=new QuoteQualityMetrics(security);var row=new LinkedHashMap<String,Object>();row.put("calendar",calendar);row.put("start",quality.getCheckInterval().orElseThrow().getStart().toString());row.put("end",quality.getCheckInterval().orElseThrow().getEnd().toString());row.put("actual",quality.getActualNumberOfQuotes());row.put("expected",quality.getExpectedNumberOfQuotes());row.put("completeness",quality.getCompleteness());row.put("missing",quality.getMissingIntervals().stream().map(i->Map.of("start",i.getStart().toString(),"end",i.getEnd().toString())).toList());row.put("unexpected",quality.getUnexpectedIntervals().stream().map(i->Map.of("start",i.getStart().toString(),"end",i.getEnd().toString())).toList());qualityRows.add(row);
            }
            var today=LocalDate.now();var liveSecurity=new Security("Live quality","EUR");liveSecurity.setFeed("YAHOO");for(int offset:new int[]{-10,-8,-1})liveSecurity.addPrice(new SecurityPrice(today.plusDays(offset),100000000L));var live=new QuoteQualityMetrics(liveSecurity);var row=new LinkedHashMap<String,Object>();row.put("calendar","default");row.put("feed","YAHOO");row.put("asOf",today.toString());row.put("quoteDates",liveSecurity.getPrices().stream().map(p->p.getDate().toString()).toList());row.put("start",live.getCheckInterval().orElseThrow().getStart().toString());row.put("end",live.getCheckInterval().orElseThrow().getEnd().toString());row.put("actual",live.getActualNumberOfQuotes());row.put("expected",live.getExpectedNumberOfQuotes());row.put("completeness",live.getCompleteness());row.put("missing",live.getMissingIntervals().stream().map(i->Map.of("start",i.getStart().toString(),"end",i.getEnd().toString())).toList());row.put("unexpected",live.getUnexpectedIntervals().stream().map(i->Map.of("start",i.getStart().toString(),"end",i.getEnd().toString())).toList());qualityRows.add(row);
            result.put("quoteQuality",qualityRows);
        }
        if ("1".equals(System.getenv("PP_ORACLE_PLAN_PRECISION"))) {
            var method=InvestmentPlan.class.getDeclaredMethod("createSecurityTx",CurrencyConverter.class,LocalDate.class);method.setAccessible(true);var rows=new ArrayList<Object>();
            long[][] cases={{7774124L,1386180291L},{9432762L,16318L},{9105808L,294266L},{6297679L,114132L},{7570047L,24263934L},{10100L,12512500000L}};
            for(var sample:cases){var security=new Security("Precision","EUR");security.addPrice(new SecurityPrice(LocalDate.parse("2025-01-02"),sample[1]));var account=new Account("Cash");account.setCurrencyCode("EUR");var portfolio=new Portfolio("Portfolio");portfolio.setReferenceAccount(account);var plan=new InvestmentPlan("Precision");plan.setSecurity(security);plan.setPortfolio(portfolio);plan.setAccount(account);plan.setAmount(sample[0]);plan.setType(InvestmentPlan.Type.PURCHASE_OR_DELIVERY);var pair=(TransactionPair<?>)method.invoke(plan,new NativeCurrency("EUR"),LocalDate.parse("2025-01-02"));rows.add(Map.of("amount",Long.toString(sample[0]),"price",Long.toString(sample[1]),"shares",Long.toString(pair.getTransaction().getShares())));}
            result.put("planPrecision",rows);
        }
        if ("1".equals(System.getenv("PP_ORACLE_SPLIT_PRECISION"))) {
            var split=new name.abuchen.portfolio.ui.wizards.splits.StockSplitModel(client,client.getSecurities().get(0));var scenarios=new ArrayList<Object>();
            for(var ratio:List.of(new String[]{"1","3"},new String[]{"7","3"},new String[]{"3","7"})) {
                split.setNewShares(new BigDecimal(ratio[0]));split.setOldShares(new BigDecimal(ratio[1]));
                for(long value:new long[]{1L,100000000L,123456789012345678L,999999999999999999L}) scenarios.add(Map.of("newShares",ratio[0],"oldShares",ratio[1],"input",Long.toString(value),"shares",Long.toString(split.calculateNewStock(value)),"quote",Long.toString(split.calculateNewQuote(value))));
            }
            result.put("splitPrecision",scenarios);
        }
        if ("1".equals(System.getenv("PP_ORACLE_REBALANCE"))) {
            var taxonomy=new Taxonomy("Rebalance test"); var root=new Classification("root","Root");root.setWeight(10000);taxonomy.setRootNode(root);
            int rebalanceWeight=Integer.parseInt(System.getenv().getOrDefault("PP_ORACLE_REBALANCE_WEIGHT","6000"));result.put("rebalanceStockWeight",rebalanceWeight);
            var stocks=new Classification(root,"stocks","Stocks");stocks.setWeight(rebalanceWeight);root.addChild(stocks);stocks.addAssignment(new Classification.Assignment(client.getSecurities().get(0),"1".equals(System.getenv("PP_ORACLE_REBALANCE_INEXACT"))?5000:("1".equals(System.getenv("PP_ORACLE_REBALANCE_OVERLAP"))?7500:10000)));if("1".equals(System.getenv("PP_ORACLE_REBALANCE_MULTI")) || "2".equals(System.getenv("PP_ORACLE_REBALANCE_MULTI")))stocks.addAssignment(new Classification.Assignment(client.getAccounts().get(1),10000));if("2".equals(System.getenv("PP_ORACLE_REBALANCE_MULTI")))stocks.addAssignment(new Classification.Assignment(client.getAccounts().get(2),10000));
            var cash=new Classification(root,"cash","Cash");cash.setWeight("1".equals(System.getenv("PP_ORACLE_REBALANCE_INEXACT"))?4000:10000-rebalanceWeight);root.addChild(cash);cash.addAssignment(new Classification.Assignment(client.getAccounts().get(0),10000));if("1".equals(System.getenv("PP_ORACLE_REBALANCE_OVERLAP")))cash.addAssignment(new Classification.Assignment(client.getSecurities().get(0),2500));
            if("1".equals(System.getenv("PP_ORACLE_REBALANCE_INEXACT"))){var other=new Classification(root,"other","Other");other.setWeight(4000);root.addChild(other);other.addAssignment(new Classification.Assignment(client.getSecurities().get(0),5000));}
            if("1".equals(System.getenv("PP_ORACLE_REBALANCE_PARENT")))root.addAssignment(new Classification.Assignment(client.getAccounts().get(1),10000));
            if("1".equals(System.getenv("PP_ORACLE_REBALANCE_EXCLUDE_PARENT")))taxonomy.setUsedForRebalancing(client.getAccounts().get(1),false);
            if("1".equals(System.getenv("PP_ORACLE_REBALANCE_EXCLUDE_STOCK")))taxonomy.setUsedForRebalancing(client.getSecurities().get(0),false);
            var model=new name.abuchen.portfolio.ui.views.taxonomy.TaxonomyModel(new ExchangeRateProviderFactory(client),client,taxonomy);var scenarios=new ArrayList<Object>();
            long[] rebalanceAmounts = "1".equals(System.getenv("PP_ORACLE_REBALANCE_ROUNDING")) ? java.util.stream.LongStream.rangeClosed(-50,50).toArray() : new long[]{0,10000,-10000};
            for(long amount:rebalanceAmounts) {model.setAmountToInvest(Money.of(client.getBaseCurrency(),amount));var solution=model.getRebalancingSolution();var rows=new ArrayList<Object>();for(var vehicle:solution.getInvestmentVehicles())rows.add(Map.of("id",vehicle.getUUID(),"change",Long.toString(solution.getMoney(vehicle).getAmount()),"exact",solution.isExact(vehicle),"ambiguous",solution.isAmbigous(vehicle)));rows.sort(Comparator.comparing(Object::toString));scenarios.add(Map.of("amount",Long.toString(amount),"items",rows));}result.put("rebalance",scenarios);result.put("rebalanceDate",LocalDate.now().toString());
        }
        if ("1".equals(System.getenv("PP_ORACLE_TAXONOMY"))) {
            var taxonomy=new Taxonomy("Allocation test"); var root=new Classification("root","Root"); root.setWeight(10000); taxonomy.setRootNode(root);
            var stocks=new Classification(root,"stocks","Stocks"); stocks.setWeight(6000); root.addChild(stocks);
            var cash=new Classification(root,"cash","Cash"); cash.setWeight(4000); root.addChild(cash);
            stocks.addAssignment(new Classification.Assignment(client.getSecurities().get(0),7500));
            root.addAssignment(new Classification.Assignment(client.getAccounts().get(0),5000));
            cash.addAssignment(new Classification.Assignment(client.getAccounts().get(0),5000));
            var model=new name.abuchen.portfolio.ui.views.taxonomy.TaxonomyModel(new ExchangeRateProviderFactory(client),client,taxonomy);
            var allocations=new ArrayList<Object>();model.visitAll(n->{if(n.isClassification() && n.getClassification().getId()!=null){var row=new LinkedHashMap<String,Object>();row.put("id",n.getClassification().getId());row.put("actual",Long.toString(n.getActual().getAmount()));if(n.getTarget()!=null)row.put("target",Long.toString(n.getTarget().getAmount()));allocations.add(row);}});result.put("taxonomyAllocation",allocations);result.put("taxonomyDate",LocalDate.now().toString());
        }
        if ("1".equals(System.getenv("PP_ORACLE_GENERATE"))) {
            var generated = new ArrayList<Object>();
            for (var plan : client.getPlans()) for (var pair : plan.generateTransactions(new NativeCurrency(client.getBaseCurrency()))) {
                var t=pair.getTransaction(); var g=new LinkedHashMap<String,Object>(); g.put("date",t.getDateTime().toString()); g.put("currency",t.getCurrencyCode()); g.put("amount",Long.toString(t.getAmount())); g.put("shares",Long.toString(t.getShares())); g.put("type",t instanceof PortfolioTransaction pt?pt.getType().name():((AccountTransaction)t).getType().name());
                if (t.getCrossEntry()!=null) { var peer=t.getCrossEntry().getCrossTransaction(t); g.put("peerShares",Long.toString(peer.getShares())); g.put("peerUnits",peer.getUnits().count()); } generated.add(g);
            } result.put("generatedPlans",generated);
        }
        System.out.println(new GsonBuilder().setPrettyPrinting().create().toJson(result));
    }
}
