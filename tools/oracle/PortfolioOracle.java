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

/** Führt ausschließlich Originalklassen aus Portfolio Performance aus. */
public class PortfolioOracle {
    private static final Map<String,NavigableMap<LocalDate,BigDecimal>> rates = new HashMap<>();
    private static BigDecimal eurRate(LocalDate date, String currency) {
        if (currency.equals("EUR")) return BigDecimal.ONE;
        var history = rates.get(currency);
        var entry = history == null ? null : history.floorEntry(date);
        if (entry == null) throw new IllegalArgumentException("Oracle benötigt explizite FX-Referenz: " + currency + " am " + date);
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
        Client client = ClientFactory.load(Files.newBufferedReader(Path.of(args[0])));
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
        if(portfolioFilter!=null) {var p=client.getPortfolios().stream().filter(x->x.getUUID().equals(portfolioFilter)).findFirst().orElseThrow(); client=new PortfolioClientFilter(p,p.getReferenceAccount()).filter(client);}
        else if(accountFilter!=null) {var a=client.getAccounts().stream().filter(x->x.getUUID().equals(accountFilter)).findFirst().orElseThrow();client=new PortfolioClientFilter(Collections.emptyList(),List.of(a)).filter(client);}

        LocalDate date = LocalDate.parse(args[1]);
        var result = new LinkedHashMap<String,Object>();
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
            if (!start.isBefore(date)) throw new IllegalArgumentException("Beginn muss vor Ende liegen");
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
                r.put("fifoCost",Long.toString(record.getCost(CostMethod.FIFO,TaxesAndFees.INCLUDED).getAmount())); r.put("movingAverageCost",Long.toString(record.getCost(CostMethod.MOVING_AVERAGE,TaxesAndFees.INCLUDED).getAmount())); r.put("fees", Long.toString(record.getFees().getAmount())); r.put("taxes", Long.toString(record.getTaxes().getAmount())); records.add(r);
            }
            result.put("securityPerformance", records);
            var benchmarks = new ArrayList<Object>();
            for (var security:client.getSecurities()) {var b=PerformanceIndex.forSecurity(index,security);var r=new LinkedHashMap<String,Object>();r.put("securityId",security.getUUID());r.put("start",b.getActualInterval().getStart().toString());r.put("end",b.getActualInterval().getEnd().toString());r.put("return",Double.toString(b.getFinalAccumulatedPercentage()));r.put("irr",Double.toString(b.getPerformanceIRR()));r.put("periodVolatility",Double.toString(b.getVolatility().getStandardDeviation()));r.put("annualizedVolatility",Double.toString(b.getVolatility().getAnnualizedStandardDeviation()));r.put("downsideDeviation",Double.toString(b.getVolatility().getSemiDeviation()));r.put("maxDrawdown",Double.toString(b.getDrawdown().getMaxDrawdown()));benchmarks.add(r);}
            result.put("benchmarks",benchmarks);
        }
        if ("1".equals(System.getenv("PP_ORACLE_TRADES"))) {
            var trades=new ArrayList<Object>();var tradeErrors=new ArrayList<Object>();var collector=new TradeCollector(client,new NativeCurrency(client.getBaseCurrency()));
            for (var security:client.getSecurities()) try { for(var trade:collector.collect(security)) if(trade.getEnd().isPresent()) {var item=new LinkedHashMap<String,Object>();item.put("securityId",security.getUUID());item.put("portfolioId",trade.getPortfolio().getUUID());item.put("start",trade.getStart().toString());item.put("end",trade.getEnd().get().toString());item.put("shares",Long.toString(trade.getShares()));item.put("entryValue",Long.toString(trade.getEntryValue().getAmount()));item.put("exitValue",Long.toString(trade.getExitValue().getAmount()));item.put("profitLoss",Long.toString(trade.getProfitLoss().getAmount()));item.put("return",Double.toString(trade.getReturn()));item.put("irr",Double.toString(trade.getIRR()));item.put("holdingDays",trade.getHoldingPeriod());trades.add(item);} } catch (Exception e) {tradeErrors.add(Map.of("securityId",security.getUUID(),"type",e.getClass().getSimpleName(),"message",e.getMessage()));}
            result.put("trades",trades); result.put("tradeErrors",tradeErrors);
        }
        if ("1".equals(System.getenv("PP_ORACLE_FX_TOLERANCE"))) {
            var cases = new ArrayList<Object>();
            for (var sample : List.of(new String[]{"10000","12500","0.8"},new String[]{"10000","12500","0.803"},new String[]{"10000","12500","0.81"},new String[]{"1","2","0.8"},new String[]{"0","1","0.5"})) {
                boolean valid=Transaction.Unit.isWithinRoundingTolerance(Money.of("EUR",Long.parseLong(sample[0])),Money.of("USD",Long.parseLong(sample[1])),new BigDecimal(sample[2]));cases.add(Map.of("amount",sample[0],"forex",sample[1],"rate",sample[2],"valid",valid));
            } result.put("fxUnitTolerance",cases);
        }
        if ("1".equals(System.getenv("PP_ORACLE_REBALANCE"))) {
            var taxonomy=new Taxonomy("Rebalance test"); var root=new Classification("root","Root");root.setWeight(10000);taxonomy.setRootNode(root);
            var stocks=new Classification(root,"stocks","Stocks");stocks.setWeight(6000);root.addChild(stocks);stocks.addAssignment(new Classification.Assignment(client.getSecurities().get(0),10000));
            var cash=new Classification(root,"cash","Cash");cash.setWeight(4000);root.addChild(cash);cash.addAssignment(new Classification.Assignment(client.getAccounts().get(0),10000));
            var model=new name.abuchen.portfolio.ui.views.taxonomy.TaxonomyModel(new ExchangeRateProviderFactory(client),client,taxonomy);var scenarios=new ArrayList<Object>();
            for(long amount:new long[]{0,10000,-10000}) {model.setAmountToInvest(Money.of(client.getBaseCurrency(),amount));var solution=model.getRebalancingSolution();var rows=new ArrayList<Object>();for(var vehicle:solution.getInvestmentVehicles())rows.add(Map.of("id",vehicle.getUUID(),"change",Long.toString(solution.getMoney(vehicle).getAmount()),"exact",solution.isExact(vehicle),"ambiguous",solution.isAmbigous(vehicle)));rows.sort(Comparator.comparing(Object::toString));scenarios.add(Map.of("amount",Long.toString(amount),"items",rows));}result.put("rebalance",scenarios);result.put("rebalanceDate",LocalDate.now().toString());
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
