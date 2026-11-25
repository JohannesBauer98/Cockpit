import ReferenceCases
import Foundation
import PortfolioCore

func runCoreChecks() throws -> Int {
func close(_ actual:Double?,_ expected:Double,_ tolerance:Double=1e-8)->Bool {guard let actual else{return false};return abs(actual-expected)<tolerance}
let s=Security(id:"s",name:"Aktie",currency:"EUR",prices:[Price(date:"2025-01-01",value:"100"),Price(date:"2025-06-30",value:"125.125")]);let a=Account(id:"a",name:"Konto",currency:"EUR");let p=Portfolio(id:"p",name:"Depot",referenceAccountId:"a")
func t(_ id:String,_ owner:String,_ type:String,_ date:String,_ amount:String,_ shares:String="0",_ security:String?=nil)->Transaction {Transaction(id:id,ownerType:owner,ownerId:owner=="account" ? "a":"p",type:type,date:date,amount:amount,currency:"EUR",shares:shares,securityId:security)}
var doc=PortfolioDocument(securities:[s],accounts:[a],portfolios:[p],transactions:[t("a1","account","DEPOSIT","2025-01-01T00:00","2000"),t("a2","account","BUY","2025-01-02T10:00","1005","10","s"),t("a3","account","SELL","2025-05-01T10:00","300","2.5","s"),t("a4","account","DIVIDENDS","2025-06-01T10:00","12.34","0","s"),t("a5","account","FEES","2025-06-02T10:00","1.23"),t("p1","portfolio","BUY","2025-01-02T10:00","1005","10","s"),t("p2","portfolio","SELL","2025-05-01T10:00","300","2.5","s")])
doc.transactions[5].units=[TransactionUnit(type:"FEE",amount:"5",currency:"EUR")]
let o=try calculateOverview(doc,options:OverviewOptions(date:"2025-06-30",from:"2024-12-31"));try require(o.totalValue=="2244.55","PP reference total");try require(o.holdings.first?.shares=="7.5","PP reference shares");try require(o.holdings.first?.value=="938.44","PP reference value");try require(o.holdings.first?.costBasis=="753.75","PP FIFO cost");try require(close(o.irr,26.35435760737739),"PP IRR \(String(describing:o.irr))");try require(close(o.twr,12.2275),"PP TWR \(String(describing:o.twr))")
let foreign=PortfolioDocument(accounts:[Account(id:"usd",name:"USD",currency:"USD")],transactions:[Transaction(id:"fx",ownerType:"account",ownerId:"usd",type:"DEPOSIT",date:"2025-01-02T00:00",amount:"120",currency:"USD",shares:"0")],exchangeRates:[ExchangeRate(date:"2025-01-01",baseCurrency:"EUR",currency:"USD",rate:"1.2")]);let f=try calculateOverview(foreign,options:OverviewOptions(date:"2025-01-10"));try require(f.totalValue=="100","historical FX")
let risk=calculateRisk(o.timeline);try require(close(risk.annualizedVolatilityPercent,12.459522832444593),"PP Volatilität");try require(close(risk.maxDrawdownPercent,0.25),"PP Drawdown");try require(risk.longestDrawdownDays==120 && risk.longestRecoveryDays==119,"PP Drawdown-Zeiten");let benchmark=try calculateBenchmark(doc,securityId:"s",from:"2024-12-31",date:"2025-06-30");try require(close(benchmark.changePercent,25.125),"PP Benchmark");try require(close(benchmark.annualizedReturnPercent,57.54048693902616),"PP annualisierter Benchmark");let attribution=try calculateAttribution(doc,options:OverviewOptions(date:"2025-06-30",from:"2024-12-31"));try require(attribution.totalChange=="244.55" && attribution.earningsGross=="12.34" && attribution.fees=="6.23" && attribution.investmentAndCurrencyChange=="238.44","PP attribution")
var planDoc=doc;let plan=InvestmentPlan(id:"plan",name:"Plan",securityId:"s",portfolioId:"p",accountId:"a",start:"2026-11-05T00:00",amount:"101",fees:"1",type:"PURCHASE_OR_DELIVERY");planDoc.plans=[plan];var counter=0;let generated=try generatePlanTransactions(planDoc,planId:"plan",until:"2026-11-05"){counter+=1;return "generated-\(counter)"};try require(generated.dates==["2026-11-05"] && generated.transactions.count==2,"PP Sparplanausführung");try require(generated.transactions[0].shares=="0.7992008" && generated.transactions[1].shares=="0" && generated.transactions[1].units.isEmpty,"PP Sparplanmenge und Gegenbuchung")
let securityPerformance=try calculateSecurityPerformance(doc,options:OverviewOptions(date:"2025-06-30",from:"2024-12-31"));try require(securityPerformance.first?.endValue=="938.44" && securityPerformance.first?.dividends=="12.34" && securityPerformance.first?.fees=="5","PP security values");try require(close(securityPerformance.first?.irr,62.78798350525432) && close(securityPerformance.first?.twr,32.87887090414596),"PP security returns")
let trades=try collectClosedTrades(doc,options:OverviewOptions(date:"2025-06-30"));try require(trades.trades.first?.entryValue=="251.25" && trades.trades.first?.exitValue=="300" && trades.trades.first?.profitLoss=="48.75" && trades.trades.first?.holdingDays==119,"PP trade amounts");try require(close(trades.trades.first?.irr,72.27531165719041),"PP trade IRR")
let split=try previewStockSplit(doc,securityId:"s",exDate:"2025-03-01",newShares:"2",oldShares:"1");try require(split.document.transactions.first(where:{$0.id=="p1"})?.shares=="20" && split.document.securities[0].prices[0].value=="50","PP stock split pre-date adjustments");try require(split.document.transactions.first(where:{$0.id=="p2"})?.shares=="2.5" && split.document.securities[0].events?.first?.details=="2:1","PP split boundaries and event")
let weekly=InvestmentPlan(id:"weekly",name:"weekly",start:"2016-01-01T00:00",interval:101,amount:"1",type:"DEPOSIT");let weeklyDates=try schedulePlan(weekly,transactions:[],until:"2016-04-01");try require(Array(weeklyDates.prefix(2))==["2016-01-04","2016-01-08"] && weeklyDates.suffix(2)==["2016-03-29","2016-04-01"],"PP weekly holiday reference")
let fxSecurity=Security(id:"fxs",name:"FX",currency:"USD",prices:[Price(date:"2024-01-01",value:"125"),Price(date:"2025-01-01",value:"150")]);let fxUnit=TransactionUnit(type:"GROSS_VALUE",amount:"100",currency:"EUR",forexAmount:"125",forexCurrency:"USD",exchangeRate:"0.8");let fxTx=Transaction(id:"fxt",ownerType:"portfolio",ownerId:"fxp",type:"DELIVERY_INBOUND",date:"2024-01-01T00:00",amount:"100",currency:"EUR",shares:"1",securityId:"fxs",units:[fxUnit]);let fxDoc=PortfolioDocument(baseCurrency:"USD",securities:[fxSecurity],accounts:[Account(id:"fxa",name:"Cash",currency:"EUR")],portfolios:[Portfolio(id:"fxp",name:"Depot",referenceAccountId:"fxa")],transactions:[fxTx],exchangeRates:[ExchangeRate(date:"2023-12-29",baseCurrency:"EUR",currency:"USD",rate:"1.105")]);let fxPerformance=try calculateSecurityPerformance(fxDoc,options:OverviewOptions(date:"2025-01-01",from:"2023-12-31"));try require(close(fxPerformance.first?.irr,19.940237326908994) && close(fxPerformance.first?.twr,35.746606334841613),"PP security transaction FX")
try require(attribution.realizedGain=="50" && attribution.unrealizedGain=="188.44" && attribution.currencyGain=="0","PP capital attribution")
let shortDoc=PortfolioDocument(securities:[Security(id:"shortS",name:"Short",currency:"EUR",prices:[Price(date:"2024-01-01",value:"100"),Price(date:"2025-01-01",value:"80")])],portfolios:[Portfolio(id:"shortP",name:"Depot")],transactions:[Transaction(id:"open",ownerType:"portfolio",ownerId:"shortP",type:"SELL",date:"2024-01-01T00:00",amount:"1000",currency:"EUR",shares:"10",securityId:"shortS"),Transaction(id:"cover",ownerType:"portfolio",ownerId:"shortP",type:"BUY",date:"2025-01-01T00:00",amount:"800",currency:"EUR",shares:"10",securityId:"shortS")]);let shorts=try collectClosedTrades(shortDoc,options:OverviewOptions(date:"2025-01-01"));try require(shorts.trades.first?.isLong==false && shorts.trades.first?.profitLoss=="200" && shorts.trades.first?.holdingDays==366 && close(shorts.trades.first?.irr,19.940237326908994),"PP short trade")
let shortOpen=try calculateOverview(shortDoc,options:OverviewOptions(date:"2024-06-30",from:"2023-12-31"));try require(shortOpen.holdings.first?.shares=="-10" && shortOpen.holdings.first?.value=="-1000" && shortOpen.holdings.first?.costBasis=="0" && shortOpen.invested=="0" && shortOpen.holdings.first?.gain=="-1000","PP open short valuation")
let calendarChecks=try isMarketHoliday("2025-12-31",calendar:"de") && isMarketHoliday("2025-01-09",calendar:"nyse") && isMarketHoliday("2024-03-29",calendar:"nyse") && !isMarketHoliday("2025-12-24",calendar:"TARGET2") && !isMarketHoliday("2024-04-01",calendar:"minimum");try require(calendarChecks,"PP calendar variants")
var allocationDoc=doc;allocationDoc.taxonomies=[Taxonomy(id:"tax",name:"All",root:Classification(id:"root",name:"All",children:[Classification(id:"equity",name:"Aktien",weight:"6000",assignments:[ClassificationAssignment(vehicleId:"s",weight:"10000")]),Classification(id:"cash",name:"Cash",weight:"4000",assignments:[ClassificationAssignment(vehicleId:"a",weight:"10000")])]))];let allocation=try calculateTaxonomyAllocation(allocationDoc,taxonomyId:"tax",options:OverviewOptions(date:"2025-06-30",from:"2024-12-31"));try require(allocation.items.first(where:{$0.categoryId=="equity"})?.actualValue=="938.44" && allocation.items.first(where:{$0.categoryId=="equity"})?.targetValue=="1346.73" && allocation.items.first(where:{$0.categoryId=="cash"})?.difference=="408.29","target allocation math")
var uncovered = allocationDoc
uncovered.taxonomies[0].root.children[0].assignments[0].weight = "7500"
uncovered.taxonomies[0].root.children[1].assignments.removeAll()
let uncoveredReport = try calculateTaxonomyAllocation(uncovered, taxonomyId: "tax", options: .init(date: "2025-06-30"))
let unassignedCash = uncoveredReport.unassignedPositions.first { $0.id == "a" }
let unassignedSecurity = uncoveredReport.unassignedPositions.first { $0.id == "s" }
try require(unassignedCash?.kind == .account && unassignedCash?.remainingWeight == "10000"
  && unassignedCash?.value == "1306.11" && unassignedSecurity?.kind == .security
  && unassignedSecurity?.remainingWeight == "2500" && unassignedSecurity?.value == "234.61"
  && uncoveredReport.unassignedValue == "1540.72", "Allocation details include fully unassigned cash and the unassigned part of a holding")
let cashOnlyUncovered = try calculateTaxonomyAllocation(uncovered, taxonomyId: "tax",
  options: .init(date: "2025-06-30", accountId: "a"))
try require(cashOnlyUncovered.unassignedPositions.map(\.id) == ["a"], "Unassigned positions honor the selected reporting scope")
uncovered.taxonomies[0].root.assignments = [ClassificationAssignment(vehicleId: "a", weight: "10000")]
let coveredAtRoot = try calculateTaxonomyAllocation(uncovered, taxonomyId: "tax", options: .init(date: "2025-06-30"))
try require(coveredAtRoot.unassignedPositions.map(\.id) == ["s"] && coveredAtRoot.unassignedValue == "234.61",
  "An asset assigned directly to the root is covered even when it has no top-level chart slice")
var noQuote=doc;noQuote.securities[0].prices=[];let noQuoteOverview=try calculateOverview(noQuote,options:OverviewOptions(date:"2025-01-02",from:"2024-12-31"));try require(noQuoteOverview.holdings.first?.price=="100" && noQuoteOverview.holdings.first?.value=="1000","PP transaction price fallback")
let averageDoc=PortfolioDocument(securities:[Security(id:"avgS",name:"A",currency:"EUR",prices:[Price(date:"2024-01-01",value:"15")])],accounts:[Account(id:"avgA",name:"A",currency:"EUR")],portfolios:[Portfolio(id:"avgP",name:"P",referenceAccountId:"avgA")],transactions:[Transaction(id:"ad",ownerType:"account",ownerId:"avgA",type:"DEPOSIT",date:"2024-01-01T00:00",amount:"1000",currency:"EUR",shares:"0"),Transaction(id:"ab1",ownerType:"account",ownerId:"avgA",type:"BUY",date:"2024-01-02T00:00",amount:"100",currency:"EUR",shares:"0"),Transaction(id:"ab2",ownerType:"account",ownerId:"avgA",type:"BUY",date:"2024-01-03T00:00",amount:"120",currency:"EUR",shares:"0"),Transaction(id:"as",ownerType:"account",ownerId:"avgA",type:"SELL",date:"2024-01-04T00:00",amount:"75",currency:"EUR",shares:"0"),Transaction(id:"pb1",ownerType:"portfolio",ownerId:"avgP",type:"BUY",date:"2024-01-02T00:00",amount:"100",currency:"EUR",shares:"10",securityId:"avgS"),Transaction(id:"pb2",ownerType:"portfolio",ownerId:"avgP",type:"BUY",date:"2024-01-03T00:00",amount:"120",currency:"EUR",shares:"10",securityId:"avgS"),Transaction(id:"ps",ownerType:"portfolio",ownerId:"avgP",type:"SELL",date:"2024-01-04T00:00",amount:"75",currency:"EUR",shares:"5",securityId:"avgS")]);let avg=try calculateAttribution(averageDoc,options:OverviewOptions(date:"2024-01-10",from:"2023-12-31",costMethod:"movingAverage"));try require(avg.realizedGain=="20" && avg.unrealizedGain=="60","PP moving-average attribution")
var malformed=doc;malformed.transactions[0].amount="123junk";var rejectedMalformed=false;do{_ = try calculateOverview(malformed,options:OverviewOptions(date:"2025-06-30",from:"2024-12-31"))}catch{rejectedMalformed=true};var duplicated=doc;duplicated.accounts.append(duplicated.accounts[0]);var rejectedDuplicate=false;do{_ = try calculateOverview(duplicated,options:OverviewOptions(date:"2025-06-30",from:"2024-12-31"))}catch{rejectedDuplicate=true};try require(rejectedMalformed && rejectedDuplicate,"invalid financial input rejected")
let noCash=try calculateOverview(doc,options:OverviewOptions(date:"2025-06-30",from:"2024-12-31",portfolioId:"p",includeReferenceAccount:false));let jan2=o.timeline.first{$0.date=="2025-01-02"};let june1=o.timeline.first{$0.date=="2025-06-01"};let dash=calculateDashboardRiskMetrics(o);try require(noCash.totalValue=="938.44" && close(noCash.irr,62.78798350525432) && close(noCash.twr,32.87887090414596),"PP portfolio-only performance");try require(jan2?.buys==1005 && jan2?.fees==5 && june1?.earningsGross==12.34 && june1?.earningsNet==12.34 && june1?.dividendsNet==12.34 && june1?.interestNet==0,"PP daily data series");try require(close(dash.sharpeRatio,2.115197986455039) && close(dash.turnoverPercent,14.972318897120343),"PP dashboard risk metrics")
let centsDoc=PortfolioDocument(accounts:[Account(id:"cents",name:"Cent",currency:"EUR")],transactions:[Transaction(id:"centTx",ownerType:"account",ownerId:"cents",type:"DEPOSIT",date:"2025-01-02T00:00",amount:"0.07",currency:"EUR",shares:"0")]);let cents=try calculateAttribution(centsDoc,options:OverviewOptions(date:"2025-01-03",from:"2025-01-01"));try require(cents.endValue=="0.07" && cents.netExternalFlows=="0.07" && cents.totalChange=="0","decimal timeline reconciliation")
var openDoc=doc;openDoc.transactions.append(Transaction(id:"laterDelivery",ownerType:"portfolio",ownerId:"p",type:"DELIVERY_INBOUND",date:"2026-01-01T10:00",amount:"100",currency:"EUR",shares:"1",securityId:"s"));let open=try collectClosedTrades(openDoc,options:OverviewOptions(date:"2026-11-05"));try require(open.openTrades.first?.shares=="8.5" && open.openTrades.first?.entryValue=="853.75" && open.openTrades.first?.marketValue=="1063.56" && open.openTrades.first?.holdingDays==629 && close(open.openTrades.first?.irr,13.5385146609581),"PP open trade")
try require(close(calculateAverageHoldingPeriod(open),513.0384615384615),"PP weighted holding duration")
var propertyDoc=doc;propertyDoc.properties=["risk-free-rate-of-return":"0.025"];try require(riskFreeRatePercent(propertyDoc)==2.5 && riskFreeRatePercent(doc)==0,"PP risk-free rate property")
let exchange=try exchangeRate(foreign,from:"USD",to:"EUR",date:"2025-01-10");let interestDoc=PortfolioDocument(accounts:[Account(id:"interestA",name:"A",currency:"EUR")],transactions:[Transaction(id:"dep",ownerType:"account",ownerId:"interestA",type:"DEPOSIT",date:"2025-01-01T00:00",amount:"100",currency:"EUR",shares:"0"),Transaction(id:"credit",ownerType:"account",ownerId:"interestA",type:"INTEREST",date:"2025-01-02T00:00",amount:"3",currency:"EUR",shares:"0",units:[TransactionUnit(type:"TAX",amount:"0.5",currency:"EUR")]),Transaction(id:"charge",ownerType:"account",ownerId:"interestA",type:"INTEREST_CHARGE",date:"2025-01-02T00:00",amount:"1",currency:"EUR",shares:"0")]);let interest=try calculateOverview(interestDoc,options:OverviewOptions(date:"2025-01-02",from:"2024-12-31")).timeline.last;try require(exchange=="0.8333333333" && interest?.interestCreditsGross==3.5 && interest?.interestCreditsNet==3 && interest?.interestCharges==1 && interest?.interestNet==2,"exchange and interest series")
var crossing=shortDoc;crossing.transactions[1].shares="15";crossing.transactions[1].amount="1200";let crossingLong=try collectClosedTrades(crossing,options:OverviewOptions(date:"2025-01-01"));try require(crossingLong.trades.first?.shares=="10" && crossingLong.trades.first?.exitValue=="800" && crossingLong.trades.first?.profitLoss=="200" && close(crossingLong.trades.first?.irr,19.940237326908994) && crossingLong.openTrades.first?.isLong==true && crossingLong.openTrades.first?.shares=="5" && crossingLong.openTrades.first?.entryValue=="400","short cover crossing to long conserves quantity and cash")
var crossingBack=crossing;crossingBack.transactions.append(Transaction(id:"reverse",ownerType:"portfolio",ownerId:"shortP",type:"SELL",date:"2025-01-02T12:00",amount:"720",currency:"EUR",shares:"9",securityId:"shortS"));let crossingShort=try collectClosedTrades(crossingBack,options:OverviewOptions(date:"2025-01-02"));try require(crossingShort.trades.last?.shares=="5" && crossingShort.trades.last?.entryValue=="400" && crossingShort.trades.last?.exitValue=="400" && crossingShort.openTrades.first?.isLong==false && crossingShort.openTrades.first?.shares=="4" && crossingShort.openTrades.first?.entryValue=="320","long sale crossing to short conserves quantity and cash")
var partial=doc;partial.transactions.append(t("part-delivery","portfolio","DELIVERY_INBOUND","2026-01-01T10:00","100","1","s"));partial.transactions.append(t("part-removal","account","REMOVAL","2026-01-01T10:00","999.99"));partial.taxonomies=[Taxonomy(id:"partial",name:"Partial",root:Classification(id:"root",name:"Root",children:[Classification(id:"stocks",name:"Stocks",weight:"6000",assignments:[ClassificationAssignment(vehicleId:"s",weight:"7500")]),Classification(id:"cash",name:"Cash",weight:"4000",assignments:[ClassificationAssignment(vehicleId:"a",weight:"5000")])],assignments:[ClassificationAssignment(vehicleId:"a",weight:"5000")]))];let partialAllocation=try calculateTaxonomyAllocation(partial,taxonomyId:"partial",options:OverviewOptions(date:"2026-11-05"));try require(partialAllocation.items.first(where:{$0.categoryId=="root"})?.actualValue=="1103.79" && partialAllocation.items.first(where:{$0.categoryId=="root"})?.targetValue=="1103.79" && partialAllocation.items.first(where:{$0.categoryId=="stocks"})?.targetValue=="570.44" && partialAllocation.items.first(where:{$0.categoryId=="cash"})?.targetValue=="380.29","PP partial taxonomy allocations and direct parent assignment")
let shortAttribution=try calculateAttribution(shortDoc,options:OverviewOptions(date:"2024-06-30",from:"2023-12-31"));try require(shortAttribution.realizedGain=="0" && shortAttribution.unrealizedGain=="-1000","PP opened short attribution")
var partialShort=shortDoc;partialShort.transactions[1].shares="5";partialShort.transactions[1].amount="400";let partialShortAttribution=try calculateAttribution(partialShort,options:OverviewOptions(date:"2025-01-01",from:"2024-06-30"));try require(partialShortAttribution.realizedGain=="0" && partialShortAttribution.unrealizedGain=="200","PP partially covered short attribution")
var reopened=shortDoc;reopened.transactions.append(Transaction(id:"reopen-long",ownerType:"portfolio",ownerId:"shortP",type:"BUY",date:"2025-01-02T12:00",amount:"160",currency:"EUR",shares:"2",securityId:"shortS"));for method in ["fifo","movingAverage"] {let afterCover=try calculateOverview(reopened,options:OverviewOptions(date:"2025-01-02",costMethod:method));let throughZero=try calculateOverview(crossing,options:OverviewOptions(date:"2025-01-01",costMethod:method));try require(afterCover.holdings.first?.shares=="2" && afterCover.holdings.first?.costBasis=="960" && throughZero.holdings.first?.shares=="5" && throughZero.holdings.first?.costBasis=="1200","PP all-history cost after short cover: \(method)")}
let securityContribution=attribution.bySecurity.first{$0.securityId=="s"};try require(securityContribution?.realizedGain=="50" && securityContribution?.unrealizedGain=="188.44" && securityContribution?.earningsGross=="12.34" && securityContribution?.fees=="5","PP per-security attribution positions")
let indexedFX=try PortfolioFX(foreign);try require(try indexedFX.rate(from:"USD",to:"EUR",date:"2025-01-10")==exchange,"indexed historical FX lookup")
var transferShort=shortDoc;transferShort.portfolios.append(Portfolio(id:"shortP2",name:"Other"));transferShort.transactions += [Transaction(id:"short-out",ownerType:"portfolio",ownerId:"shortP2",type:"TRANSFER_OUT",date:"2024-07-01T00:00",amount:"0",currency:"EUR",shares:"5",securityId:"shortS",crossEntryId:"short-transfer"),Transaction(id:"short-in",ownerType:"portfolio",ownerId:"shortP",type:"TRANSFER_IN",date:"2024-07-01T00:00",amount:"0",currency:"EUR",shares:"5",securityId:"shortS",crossEntryId:"short-transfer")];let transferredShort=try calculateAttribution(transferShort,options:OverviewOptions(date:"2024-12-31",from:"2024-06-30"));let transferredShortAverage=try calculateAttribution(transferShort,options:OverviewOptions(date:"2024-12-31",from:"2024-06-30",costMethod:"movingAverage"));try require(transferredShort.realizedGain=="0" && transferredShort.unrealizedGain=="0" && transferredShortAverage.realizedGain=="0" && transferredShortAverage.unrealizedGain=="0","PP short transfer attribution")
let crossingAttribution=try calculateAttribution(crossing,options:OverviewOptions(date:"2025-01-01",from:"2023-12-31"));let crossingExisting=try calculateAttribution(crossing,options:OverviewOptions(date:"2025-01-01",from:"2024-06-30"));var crossingLongDoc=crossing;crossingLongDoc.transactions[0].type="BUY";crossingLongDoc.transactions[1].type="SELL";let crossingLongAttribution=try calculateAttribution(crossingLongDoc,options:OverviewOptions(date:"2025-01-01",from:"2023-12-31"));try require(crossingAttribution.realizedGain=="0" && crossingAttribution.unrealizedGain=="-800" && crossingExisting.unrealizedGain=="200" && crossingLongAttribution.realizedGain=="-200" && crossingLongAttribution.unrealizedGain=="-400","PP attribution across position direction change")
let averageCrossing=try calculateAttribution(crossing,options:OverviewOptions(date:"2025-01-01",from:"2023-12-31",costMethod:"movingAverage"));let averageLongCrossing=try calculateAttribution(crossingLongDoc,options:OverviewOptions(date:"2025-01-01",from:"2023-12-31",costMethod:"movingAverage"));try require(averageCrossing.unrealizedGain=="-800" && averageLongCrossing.realizedGain=="0" && averageLongCrossing.unrealizedGain=="-400","PP moving-average attribution across direction change")
for method in ["fifo","movingAverage"] {let coveredShort=try calculateOverview(partialShort,options:OverviewOptions(date:"2025-01-01",costMethod:method));try require(coveredShort.holdings.first?.shares=="-5" && coveredShort.holdings.first?.costBasis=="400" && coveredShort.holdings.first?.gain=="-800","PP partial short-cover all-history basis: \(method)")}
let coveredFlat=try calculateOverview(shortDoc,options:OverviewOptions(date:"2025-01-01",costMethod:"movingAverage"));try require(coveredFlat.invested=="0" && coveredFlat.holdings.isEmpty,"closed short does not add cost to empty overview")
var missingIncomeFX=foreign;missingIncomeFX.exchangeRates=[];missingIncomeFX.transactions.append(Transaction(id:"income-fx",ownerType:"account",ownerId:"usd",type:"INTEREST",date:"2025-01-03T00:00",amount:"1",currency:"USD",shares:"0"));let missingIncome=try calculateOverview(missingIncomeFX,options:OverviewOptions(date:"2025-01-10"));try require(missingIncome.earnings==nil && missingIncome.warnings.contains(where:{$0.contains("Erträge")}),"missing income exchange rate does not produce a partial earnings total")
let incomeBoundary=try calculateOverview(interestDoc,options:OverviewOptions(date:"2025-01-03",from:"2025-01-02"));try require(incomeBoundary.earnings=="0","earnings exclude reporting period start day")
let timestampDoc=PortfolioDocument(securities:[Security(id:"timeS",name:"Zeit",currency:"EUR")],portfolios:[Portfolio(id:"timeP",name:"Zeitdepot")],transactions:[Transaction(id:"time1",ownerType:"portfolio",ownerId:"timeP",type:"BUY",date:"2025-01-01T08:30:00.000",amount:"100",currency:"EUR",shares:"1",securityId:"timeS"),Transaction(id:"time2",ownerType:"portfolio",ownerId:"timeP",type:"BUY",date:"2025-01-01T08:30",amount:"200",currency:"EUR",shares:"1",securityId:"timeS")]);let timestampOverview=try calculateOverview(timestampDoc,options:OverviewOptions(date:"2025-01-02"));try require(timestampOverview.holdings.first?.price=="200","equivalent LocalDateTime precision uses PP amount tie-break")
var sameMoment=timestampDoc;sameMoment.transactions[1].type="SELL";sameMoment.transactions[1].amount="150";let sameMomentTrades=try collectClosedTrades(sameMoment,options:OverviewOptions(date:"2025-01-02"));try require(sameMomentTrades.trades.first?.isLong==true && sameMomentTrades.trades.first?.profitLoss=="50","same LocalDateTime preserves transaction order across precision variants")
let transferredTrades=try collectClosedTrades(transferShort,options:OverviewOptions(date:"2024-12-31"));try require(transferredTrades.openTrades.count==2 && transferredTrades.openTrades.allSatisfy{!$0.isLong && $0.shares=="5" && $0.entryValue=="500"} && transferredTrades.warnings.isEmpty,"short transfer preserves opening lots and proceeds")
let convertedFX=try indexedFX.convert("120",from:"USD",to:"EUR",date:"2025-01-10");let missingFX=try indexedFX.convert("1",from:"GBP",to:"EUR",date:"2025-01-10");try require(convertedFX=="100" && missingFX==nil,"indexed FX conversion and missing rate")
var rebalanceDoc=partial;rebalanceDoc.taxonomies=[Taxonomy(id:"rebalance",name:"Rebalance",root:Classification(id:"rbroot",name:"Root",children:[Classification(id:"rbstock",name:"Stocks",weight:"6000",assignments:[ClassificationAssignment(vehicleId:"s",weight:"10000")]),Classification(id:"rbcash",name:"Cash",weight:"4000",assignments:[ClassificationAssignment(vehicleId:"a",weight:"10000")])]))];let rebalance=try calculateSimpleRebalancing(rebalanceDoc,taxonomyId:"rebalance",options:OverviewOptions(date:"2026-11-05"),amountToInvest:"100",includedVehicleIds:["a","s"]);try require(rebalance.items.first(where:{$0.vehicleId=="s"})?.change=="-181.75" && rebalance.items.first(where:{$0.vehicleId=="a"})?.change=="281.75","PP fixed amount rebalancing")
let withdrawalRebalance=try calculateSimpleRebalancing(rebalanceDoc,taxonomyId:"rebalance",options:OverviewOptions(date:"2026-11-05"),amountToInvest:"-100",includedVehicleIds:["a","s"]);try require(withdrawalRebalance.items.first(where:{$0.vehicleId=="s"})?.change=="-301.75" && withdrawalRebalance.items.first(where:{$0.vehicleId=="a"})?.change=="201.75","PP withdrawal rebalancing")
var invalidRebalance=rebalanceDoc;invalidRebalance.taxonomies[0].root.children[0].assignments[0].weight="5000";var rejectedRebalance=false;do {_ = try calculateSimpleRebalancing(invalidRebalance,taxonomyId:"rebalance",options:OverviewOptions(date:"2026-11-05"),amountToInvest:"0",includedVehicleIds:["a","s"])} catch {rejectedRebalance=true};try require(rejectedRebalance,"unsupported overlapping or partial rebalancing rejected")
let noContributionRebalance=try calculateSimpleRebalancing(rebalanceDoc,taxonomyId:"rebalance",options:OverviewOptions(date:"2026-11-05"),amountToInvest:"0",includedVehicleIds:["a","s"]);try require(noContributionRebalance.items.first(where:{$0.vehicleId=="s"})?.change=="-241.75" && noContributionRebalance.items.first(where:{$0.vehicleId=="a"})?.change=="241.75","PP zero-cash rebalancing")
let benchmarkRisk=calculateBenchmarkRisk(benchmark);try require(benchmarkRisk.observations>0 && close(benchmarkRisk.periodVolatilityPercent,22.414305164729326) && close(benchmarkRisk.annualizedVolatilityPercent,31.825156232947316) && close(benchmarkRisk.downsideDeviationPercent,2.004796400670374) && benchmarkRisk.warnings.isEmpty,"benchmark daily risk availability")
var fxTrade=Transaction(id:"fxtrade",ownerType:"portfolio",ownerId:"p",type:"BUY",date:"2025-01-01T00:00",amount:"103",currency:"EUR",shares:"1",securityId:"s",units:[TransactionUnit(type:"FEE",amount:"2",currency:"EUR"),TransactionUnit(type:"TAX",amount:"1",currency:"EUR")]);let grossBuy=try buildGrossValueUnit(transaction:fxTrade,forexAmount:"125",forexCurrency:"USD",exchangeRate:"0.803");fxTrade.type="SELL";fxTrade.amount="97";let grossSell=try buildGrossValueUnit(transaction:fxTrade,forexAmount:"125",forexCurrency:"USD",exchangeRate:"0.8");fxTrade.type="DIVIDENDS";let grossDividend=try buildGrossValueUnit(transaction:fxTrade,forexAmount:"125",forexCurrency:"USD",exchangeRate:"0.8");var rejectedFX=false;do{_ = try buildGrossValueUnit(transaction:fxTrade,forexAmount:"125",forexCurrency:"USD",exchangeRate:"0.81")}catch{rejectedFX=true};try require(grossBuy.amount=="100" && grossSell.amount=="100" && grossDividend.amount=="100" && rejectedFX,"PP FX gross and rounding tolerance")
var tinyFX=fxTrade;tinyFX.amount="0.01";tinyFX.units=[];let tinyGross=try buildGrossValueUnit(transaction:tinyFX,forexAmount:"0.02",forexCurrency:"USD",exchangeRate:"0.8");try require(tinyGross.amount=="0.01","PP FX reverse rounding tolerance for small amounts")
var offsetUnassigned=rebalanceDoc;offsetUnassigned.accounts += [Account(id:"plus",name:"Plus",currency:"EUR"),Account(id:"minus",name:"Minus",currency:"EUR")];offsetUnassigned.transactions += [Transaction(id:"plus-t",ownerType:"account",ownerId:"plus",type:"DEPOSIT",date:"2025-01-01T00:00",amount:"100",currency:"EUR",shares:"0"),Transaction(id:"minus-t",ownerType:"account",ownerId:"minus",type:"REMOVAL",date:"2025-01-01T00:00",amount:"100",currency:"EUR",shares:"0")];var rejectedOffset=false;do{_ = try calculateSimpleRebalancing(offsetUnassigned,taxonomyId:"rebalance",options:OverviewOptions(date:"2026-11-05"),amountToInvest:"0",includedVehicleIds:["a","s"])}catch{rejectedOffset=true};try require(rejectedOffset,"offsetting unassigned assets are rejected for rebalancing")
var groupDoc=doc;groupDoc.accounts.append(Account(id:"a2",name:"Zweites Konto",currency:"EUR"));groupDoc.portfolios.append(Portfolio(id:"p2",name:"Zweites Depot",referenceAccountId:"a2"));groupDoc.transactions.append(Transaction(id:"group-deposit",ownerType:"account",ownerId:"a2",type:"DEPOSIT",date:"2025-01-01T00:00",amount:"500",currency:"EUR",shares:"0"));groupDoc.transactions.append(Transaction(id:"group-delivery",ownerType:"portfolio",ownerId:"p2",type:"DELIVERY_INBOUND",date:"2025-03-01T12:00",amount:"200",currency:"EUR",shares:"2",securityId:"s"));let group=PortfolioGroup(id:"g",name:"Group",portfolioIds:["p","p2"],accountIds:["a"]);let groupOverview=try calculateGroupOverview(groupDoc,group:group,options:OverviewOptions(date:"2025-06-30",from:"2024-12-31"));try require(groupOverview.totalValue=="2494.8" && close(groupOverview.irr,30.040182059459797) && close(groupOverview.twr,13.165332848398958),"PP multi-portfolio group combined valuation and performance")
var unusualGroupDoc=doc;unusualGroupDoc.transactions += [Transaction(id:"unusual-p",ownerType:"portfolio",ownerId:"p",type:"BUY",date:"2024-02-01T10:00",amount:"200",currency:"EUR",shares:"2",securityId:"s",crossEntryId:"unusual"),Transaction(id:"unusual-a",ownerType:"account",ownerId:"a",type:"BUY",date:"2024-02-02T11:00",amount:"200",currency:"EUR",shares:"1",securityId:"s",crossEntryId:"unusual",units:[TransactionUnit(type:"FEE",amount:"1",currency:"EUR")])];let unusualGroup=PortfolioGroup(id:"ug",name:"Unusual",portfolioIds:["p"],accountIds:["a"]);let unusualFiltered=try filteredPortfolioGroup(unusualGroupDoc,group:unusualGroup);let unusualResult=try calculateGroupOverview(unusualGroupDoc,group:unusualGroup,options:OverviewOptions(date:"2025-06-30",from:"2023-12-31"));try require(unusualFiltered.transactions.first(where:{$0.id=="unusual-a"})?.date=="2024-02-01T10:00" && unusualFiltered.transactions.first(where:{$0.id=="unusual-a"})?.units.isEmpty==true && unusualResult.totalValue=="2294.8" && close(unusualResult.irr,32.156472132438374) && close(unusualResult.twr,14.46915170892158),"PP filtered client reconstructs paired transactions")
let ratePoints=[InterestRatePoint(date:"2024-07-01",rate:"2.50"),InterestRatePoint(date:"2024-01-02",rate:"-0.25"),InterestRatePoint(date:"2024-03-01",rate:"3.25"),InterestRatePoint(date:"2024-01-05",rate:"1.75")];let expectedRatePrices:[InterestRateMaturity:String]=[.overnight:"101.37449732",.oneMonth:"101.14218581",.twoMonths:"100.90988697",.threeMonths:"100.67760458",.sixMonths:"99.98089323",.oneYear:"98.58839985",.twoYears:"95.81071248",.threeYears:"93.04432316",.fiveYears:"87.55584087",.sevenYears:"82.14164919",.tenYears:"74.19303477"];for maturity in InterestRateMaturity.allCases {let daily=try convertInterestRatesToPrices(ratePoints,interval:.daily,maturity:maturity);let monthly=try convertInterestRatesToPrices(ratePoints,interval:.monthly,maturity:maturity);try require(daily.count==4 && daily.last?.value==expectedRatePrices[maturity] && monthly==daily,"PP ACT/360 rate converter \(maturity.rawValue)")}
let longRates=(0..<240).map { i -> InterestRatePoint in let year=2000+i/12, month=1+i%12;let rate=NSDecimalNumber(decimal:Decimal(i%41-20)/10).stringValue;return InterestRatePoint(date:String(format:"%04d-%02d-01",year,month),rate:rate) };let longOvernight=try convertInterestRatesToPrices(longRates,interval:.monthly,maturity:.overnight);let longTenYear=try convertInterestRatesToPrices(longRates,interval:.monthly,maturity:.tenYears);try require(longOvernight.last?.value=="99.00589806" && longTenYear.last?.value=="42.9151535","PP 20-year ACT/360 monthly series")
let paymentOptions=OverviewOptions(date:"2026-11-05",from:"2023-12-31");let dividendPayments=try calculatePayments(partial,options:paymentOptions,mode:.dividends,gross:false);let feePayments=try calculatePayments(partial,options:paymentOptions,mode:.fees,gross:false);let savingPayments=try calculatePayments(partial,options:paymentOptions,mode:.saving,gross:false);try require(dividendPayments.entries.first?.amount=="12.34" && Set(feePayments.entries.compactMap(\.amount))==Set(["-5","-1.23"]) && Set(savingPayments.entries.compactMap(\.amount))==Set(["2000","100","-999.99"]),"PP dividends fees and saving payment rows")
let interestPayments=try calculatePayments(interestDoc,options:OverviewOptions(date:"2025-01-03",from:"2024-12-31"),mode:.interest,gross:true);let missingPayments=try calculatePayments(missingIncomeFX,options:OverviewOptions(date:"2025-01-10"),mode:.interest,gross:false);try require(Set(interestPayments.entries.compactMap(\.amount))==Set(["3.5","-1"]) && missingPayments.entries.first?.amount==nil && !missingPayments.warnings.isEmpty,"PP gross interest and unknown FX")
let eoniaRates=[InterestRatePoint(date:"2019-09-26",rate:"0.1"),InterestRatePoint(date:"2019-09-27",rate:"0.12"),InterestRatePoint(date:"2019-09-30",rate:"0.15"),InterestRatePoint(date:"2019-10-01",rate:"0.2"),InterestRatePoint(date:"2019-10-02",rate:"0.21")];let eonia=try convertEONIAToEstrPrehistory(eoniaRates);try require(eonia.map(\.value)==["99.99948611","99.99952778","99.99981944"] && eonia.allSatisfy{$0.date<"2019-10-01"},"PP EONIA aligned unrounded index")
var missingEoniaAnchor=false;do{_ = try convertEONIAToEstrPrehistory(Array(eoniaRates.prefix(2)))}catch{missingEoniaAnchor=true};try require(missingEoniaAnchor,"EONIA requires alignment observation")
let tradePayments=try calculatePayments(doc,options:OverviewOptions(date:"2025-06-30",from:"2024-12-31"),mode:.trades,gross:false);let allPayments=try calculatePayments(doc,options:OverviewOptions(date:"2025-06-30",from:"2024-12-31"),mode:.all,gross:true);try require(tradePayments.entries.first?.amount=="50" && Set(allPayments.entries.compactMap(\.amount))==Set(["-5","50","12.34","-1.23"]),"PP payment trade gross profit and total components")
var rejectedComplexTrades=false;do{_ = try calculatePayments(transferShort,options:OverviewOptions(date:"2024-12-31",from:"2023-12-31"),mode:.trades,gross:false)}catch{rejectedComplexTrades=true};try require(rejectedComplexTrades,"payment trade transfers reject unsupported case")
var chargePaymentsDoc=doc;chargePaymentsDoc.transactions[3].units=[TransactionUnit(type:"TAX",amount:"2.34",currency:"EUR"),TransactionUnit(type:"FEE",amount:"1",currency:"EUR")];chargePaymentsDoc.transactions += [Transaction(id:"charge-interest",ownerType:"account",ownerId:"a",type:"INTEREST",date:"2025-06-03T10:00",amount:"3",currency:"EUR",shares:"0",units:[TransactionUnit(type:"TAX",amount:"0.5",currency:"EUR")]),Transaction(id:"charge-debit",ownerType:"account",ownerId:"a",type:"INTEREST_CHARGE",date:"2025-06-04T10:00",amount:"1",currency:"EUR",shares:"0",units:[TransactionUnit(type:"FEE",amount:"0.1",currency:"EUR")])];let payGross=try calculatePayments(chargePaymentsDoc,options:paymentOptions,mode:.earnings,gross:true);let payTaxes=try calculatePayments(chargePaymentsDoc,options:paymentOptions,mode:.taxes,gross:false);let payFees=try calculatePayments(chargePaymentsDoc,options:paymentOptions,mode:.fees,gross:false);try require(Set(payGross.entries.compactMap(\.amount))==Set(["15.68","3.5","-0.9"]) && Set(payTaxes.entries.compactMap(\.amount))==Set(["-2.34","-0.5"]) && Set(payFees.entries.compactMap(\.amount))==Set(["-5","-1","-1.23","-0.1"]),"PP gross earnings and fee/tax payment rows")
func irrFlows(_ values:[String])->[IRRCashFlow] {zip(["2021-01-01","2022-01-01","2023-01-01"],values).map{IRRCashFlow(date:$0.0,amount:$0.1)}};let multiIRR=try calculateIRR(irrFlows(["-100","230","-132"]));let lossIRR=try calculateIRR(irrFlows(["-100","90","0"]));let largeIRR=try calculateIRR(irrFlows(["-100","0","100000"]));let noIRR=try calculateIRR(irrFlows(["100","0","10"]));let sameDayIRR=try calculateIRR([IRRCashFlow(date:"2021-01-01",amount:"-100"),IRRCashFlow(date:"2021-01-01",amount:"100")]);try require(close(multiIRR,9.999999999998987) && close(lossIRR,-10.000000000000009) && close(largeIRR,3062.2776601683793) && noIRR==nil && sameDayIRR==nil,"PP IRR root choice and undefined cases")
let halfGroup=PortfolioGroup(id:"half",name:"Half",portfolioIds:["p"],accountIds:["a"],weights:["p":5000,"a":5000]);let mixedGroup=PortfolioGroup(id:"mixed",name:"Mixed",portfolioIds:["p"],accountIds:["a"],weights:["p":2500,"a":7500]);let halfGroupResult=try calculateGroupOverview(unusualGroupDoc,group:halfGroup,options:OverviewOptions(date:"2025-06-30",from:"2023-12-31"));let mixedGroupResult=try calculateGroupOverview(unusualGroupDoc,group:mixedGroup,options:OverviewOptions(date:"2025-06-30",from:"2023-12-31"));try require(halfGroupResult.totalValue=="1147.39" && close(halfGroupResult.irr,32.15413656718513,0.000001) && close(halfGroupResult.twr,14.46815406946098,0.000001),"PP 50 percent paired group")
try require(mixedGroupResult.totalValue=="1126.76" && close(mixedGroupResult.irr,21.146675249283353,0.000001) && close(mixedGroupResult.twr,6.904581340669225,0.000001),"PP mixed weights paired group")
let inverseGroup=PortfolioGroup(id:"inverse",name:"Inverse",portfolioIds:["p"],accountIds:["a"],weights:["p":7500,"a":2500]);let inverseResult=try calculateGroupOverview(unusualGroupDoc,group:inverseGroup,options:OverviewOptions(date:"2025-06-30",from:"2023-12-31"));try require(inverseResult.totalValue=="1168.04" && close(inverseResult.irr,38.08023899160855,0.000001) && close(inverseResult.twr,22.63900867512263,0.000001),"PP mixed weights excess security")
var latestList=Security(id:"latest-s",name:"Latest",currency:"EUR",prices:[Price(date:"2025-01-01",value:"10"),Price(date:"2025-01-03",value:"30"),Price(date:"2025-01-04",value:"40")],latest:Price(date:"2025-01-03",value:"99"),latestDetails:LatestQuoteDetails(high:"0",low:nil,volume:"0"));let sameDayPair=try latestTwoSecurityPrices(latestList,asOf:"2025-01-03");let includingLatest=try securityPricesIncludingLatest(latestList);try require(sameDayPair?.latest.value=="30" && sameDayPair?.previous.value=="10" && includingLatest.count==3 && latestList.latestDetails?.high=="0" && latestList.latestDetails?.low==nil && latestList.latestDetails?.volume=="0","PP latest-two historical precedence and zero metadata")
latestList.latest=Price(date:"2025-01-02",value:"20");let insertedPair=try latestTwoSecurityPrices(latestList,asOf:"2025-01-03");let latestOnly=Security(id:"latest-only",name:"Only",currency:"EUR",latest:Price(date:"2025-01-02",value:"20"));let noHistory=try latestTwoSecurityPrices(latestOnly,asOf:"2025-01-03");let futureOnly=try latestTwoSecurityPrices(latestList,asOf:"2024-12-31");try require(insertedPair?.latest.value=="30" && insertedPair?.previous.value=="20" && noHistory==nil && futureOnly==nil,"PP latest-two insertion empty history and future")
let roundingDoc=PortfolioDocument(securities:[Security(id:"rs",name:"Rounding",currency:"EUR",prices:[Price(date:"2024-01-01",value:"100")])],accounts:[Account(id:"ra",name:"Account",currency:"EUR")],portfolios:[Portfolio(id:"rp",name:"Portfolio",referenceAccountId:"ra")],transactions:[Transaction(id:"r1",ownerType:"account",ownerId:"ra",type:"DEPOSIT",date:"2024-01-01T00:00",amount:"0.01",currency:"EUR",shares:"0"),Transaction(id:"r2",ownerType:"account",ownerId:"ra",type:"DEPOSIT",date:"2024-01-02T00:00",amount:"0.03",currency:"EUR",shares:"0"),Transaction(id:"r3",ownerType:"portfolio",ownerId:"rp",type:"DELIVERY_INBOUND",date:"2024-01-03T00:00",amount:"0.03",currency:"EUR",shares:"0.00000003",securityId:"rs",units:[TransactionUnit(type:"FEE",amount:"0.01",currency:"EUR")])]);let roundingGroup=PortfolioGroup(id:"round",name:"Round",portfolioIds:["rp"],accountIds:["ra"],weights:["rp":5000,"ra":5000]);let roundingFiltered=try filteredPortfolioGroup(roundingDoc,group:roundingGroup);let roundingOverview=try calculateGroupOverview(roundingDoc,group:roundingGroup,options:OverviewOptions(date:"2025-01-01",from:"2023-12-31"));let roundingAttribution=try calculateAttribution(roundingFiltered,options:OverviewOptions(date:"2025-01-01",from:"2023-12-31"));try require(roundingOverview.totalValue=="0.02" && roundingOverview.holdings.first?.shares=="0.00000002" && roundingFiltered.transactions.first(where:{$0.id=="r3"})?.units.first?.amount=="0.01" && roundingAttribution.fees=="0.01","PP weighted transaction half-even and unit half-up rounding")
var largeRoundingDoc=roundingDoc;largeRoundingDoc.transactions[0].amount="1234567890.12";largeRoundingDoc.transactions[1].amount="0";largeRoundingDoc.transactions[2].amount="1234567890.12";largeRoundingDoc.transactions[2].shares="12345.67890128";let largeGroup=PortfolioGroup(id:"large",name:"Large",portfolioIds:["rp"],accountIds:["ra"],weights:["rp":3333,"ra":3333]);let largeResult=try calculateGroupOverview(largeRoundingDoc,group:largeGroup,options:OverviewOptions(date:"2025-01-01",from:"2023-12-31"));try require(largeResult.balances.first?.balance=="411481477.8" && largeResult.holdings.first?.shares=="4114.814778","PP 10-significant-digit weighted rounding")
let incomeGroup=PortfolioGroup(id:"income",name:"Income",portfolioIds:["p"],accountIds:[],weights:["p":5000]);let incomeFiltered=try filteredPortfolioGroup(chargePaymentsDoc,group:incomeGroup);let incomeResult=try calculateGroupOverview(chargePaymentsDoc,group:incomeGroup,options:OverviewOptions(date:"2025-06-30",from:"2024-12-31"));let incomeAttribution=try calculateAttribution(incomeFiltered,options:OverviewOptions(date:"2025-06-30",from:"2024-12-31"));try require(incomeResult.totalValue=="469.22" && close(incomeResult.irr,62.78798350525432,0.000001) && close(incomeResult.twr,32.87887090414596,0.000001) && incomeAttribution.earningsGross=="7.84" && incomeAttribution.fees=="3" && incomeAttribution.taxes=="1.17","PP weighted portfolio-only income with excluded reference account")
struct LatestGolden:Decodable {struct Row:Decodable {var date:String;var value:String};struct Scenario:Decodable {var id:String;var history:[Row];var latest:Row?;var includingLatest:[Row];var latestTwo:[Row]};var executionDate:String;var scenarios:[Scenario]};let latestGolden=try JSONDecoder().decode(LatestGolden.self,from:Data(contentsOf:ReferenceCase(id: "xml/latest-quotes").file("oracle/latest-quotes")));func goldenPrice(_ row:LatestGolden.Row)->Price {Price(date:row.date,value:NSDecimalNumber(decimal:Decimal(string:row.value)!/100_000_000).stringValue)};for scenario in latestGolden.scenarios {let security=Security(id:scenario.id,name:scenario.id,currency:"EUR",prices:scenario.history.map(goldenPrice),latest:scenario.latest.map(goldenPrice));let actualPrices=try securityPricesIncludingLatest(security);let pair=try latestTwoSecurityPrices(security,asOf:latestGolden.executionDate);let actualPair=pair.map{[$0.latest,$0.previous]} ?? [];try require(actualPrices==scenario.includingLatest.map(goldenPrice) && actualPair==scenario.latestTwo.map(goldenPrice),"PP latest prices \(scenario.id)")}
var benchmarkPeriodDoc=doc;benchmarkPeriodDoc.securities[0].prices.insert(Price(date:"2024-01-01",value:"90"),at:0);let benchmarkPeriod=try calculateBenchmark(benchmarkPeriodDoc,securityId:"s",from:"2023-12-31",date:"2025-06-30");try require(benchmarkPeriod.startDate=="2024-12-31" && close(benchmarkPeriod.changePercent,39.02777777777777) && close(benchmarkPeriod.annualizedReturnPercent,24.641637172055608),"PP benchmark aligns first portfolio asset and reporting interval IRR")
let truncatedBenchmark=try calculateBenchmark(doc,securityId:"s",from:"2024-12-31",date:"2026-06-30");try require(truncatedBenchmark.endDate=="2025-06-30" && close(truncatedBenchmark.annualizedReturnPercent,16.196687815685062),"PP benchmark IRR uses reporting end beyond last historical quote")
var earlyLatestDoc=doc;earlyLatestDoc.transactions[0].date="2024-01-02T00:00";earlyLatestDoc.securities[0].latest=Price(date:"2023-12-01",value:"90");let earlyLatestBenchmark=try calculateBenchmark(earlyLatestDoc,securityId:"s",from:"2023-12-31",date:"2025-06-30");try require(earlyLatestBenchmark.startDate=="2024-01-01" && close(earlyLatestBenchmark.changePercent,25.125) && close(earlyLatestBenchmark.annualizedReturnPercent,16.132929199600432),"PP benchmark interval includes latest earlier than history")
var lateBenchmarkDoc=doc;lateBenchmarkDoc.securities[0].prices[0]=Price(date:"2025-06-01",value:"110");let lateBenchmark=try calculateBenchmark(lateBenchmarkDoc,securityId:"s",from:"2024-12-31",date:"2025-06-30");let lateRisk=calculateBenchmarkRisk(lateBenchmark);try require(lateBenchmark.startDate=="2025-06-01" && close(lateBenchmark.changePercent,20.367) && close(lateBenchmark.annualizedReturnPercent,406.0762583231364,0.000001) && close(lateRisk.periodVolatilityPercent,12.883287184296838,0.000001) && close(lateRisk.annualizedVolatilityPercent,44.62901594340621,0.000001),"PP benchmark aligns to accumulated portfolio return and unadjusted daily volatility")
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = .current
let now = Date()
func relativeDay(_ offset: Int) -> String {
  let d = calendar.date(byAdding: .day, value: offset, to: now)!
  let c = calendar.dateComponents([.year, .month, .day], from: d)
  return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
}
let futureDocument = PortfolioDocument(accounts: [Account(id: "future-account", name: "Future", currency: "EUR")], transactions: [
  Transaction(id: "future-deposit", ownerType: "account", ownerId: "future-account", type: "DEPOSIT", date: relativeDay(0) + "T00:00", amount: "10000", currency: "EUR", shares: "0"),
  Transaction(id: "future-interest", ownerType: "account", ownerId: "future-account", type: "INTEREST", date: relativeDay(1) + "T00:00", amount: "1", currency: "EUR", shares: "0")
])
let futureOptions = OverviewOptions(date: relativeDay(2), from: relativeDay(-1))
let futureOverview = try calculateOverview(futureDocument, options: futureOptions)
let futureAttribution = try calculateAttribution(futureDocument, options: futureOptions)
try require(futureOverview.totalValue == "10001" && close(futureOverview.twr, 0) && close(futureOverview.irr, 1.8416619710459603, 0.000001) && futureOverview.timeline.last?.date == relativeDay(0) && futureAttribution.earningsGross == "1" && futureAttribution.totalChange == "1", "PP future report keeps snapshot/IRR through requested end but clips TWR timeline today")
let emptyFutureBenchmark = PortfolioDocument(securities: [Security(id: "future-benchmark", name: "Future benchmark", currency: "EUR", prices: [Price(date: relativeDay(-1), value: "100"), Price(date: relativeDay(1), value: "110")])])
let emptyFutureResult = try calculateBenchmark(emptyFutureBenchmark, securityId: "future-benchmark", from: relativeDay(-1), date: relativeDay(2))
try require(emptyFutureResult.endDate == relativeDay(0), "benchmark timeline cannot extend beyond today without portfolio bookings")
var multiLotDoc = doc
multiLotDoc.accounts = []
multiLotDoc.transactions = [
  Transaction(id: "lot1", ownerType: "portfolio", ownerId: "p", type: "BUY", date: "2025-01-02T10:00", amount: "1005", currency: "EUR", shares: "10", securityId: "s", units: [TransactionUnit(type: "FEE", amount: "5", currency: "EUR")]),
  Transaction(id: "lot2", ownerType: "portfolio", ownerId: "p", type: "BUY", date: "2025-02-02T10:00", amount: "606", currency: "EUR", shares: "5", securityId: "s", units: [TransactionUnit(type: "FEE", amount: "6", currency: "EUR")]),
  Transaction(id: "sale1", ownerType: "portfolio", ownerId: "p", type: "SELL", date: "2025-05-01T10:00", amount: "830", currency: "EUR", shares: "12", securityId: "s", units: [TransactionUnit(type: "FEE", amount: "7", currency: "EUR"), TransactionUnit(type: "TAX", amount: "3", currency: "EUR")]),
  Transaction(id: "sale2", ownerType: "portfolio", ownerId: "p", type: "SELL", date: "2025-06-01T10:00", amount: "390", currency: "EUR", shares: "2", securityId: "s")
]
let multiLotPayments = try calculatePayments(multiLotDoc, options: OverviewOptions(date: "2025-06-30", from: "2024-12-31"), mode: .trades, gross: false)
try require(multiLotPayments.entries.compactMap(\.amount) == ["-400", "150"], "PP FIFO payments consume multiple lots and split each unit")
let averagePayments = try calculatePayments(multiLotDoc, options: OverviewOptions(date: "2025-06-30", from: "2024-12-31", costMethod: "movingAverage"), mode: .trades, gross: false)
try require(averagePayments.entries.compactMap(\.amount) == ["-440", "176.67"], "PP moving average gross payments across partial sales")
var fxPaymentDoc = multiLotDoc
fxPaymentDoc.securities[0].currency = "USD"
for index in fxPaymentDoc.transactions.indices {
  fxPaymentDoc.transactions[index].currency = "USD"
  for unitIndex in fxPaymentDoc.transactions[index].units.indices { fxPaymentDoc.transactions[index].units[unitIndex].currency = "USD" }
}
fxPaymentDoc.exchangeRates = [ExchangeRate(date: "2025-01-01", baseCurrency: "EUR", currency: "USD", rate: "1.2"), ExchangeRate(date: "2025-02-01", baseCurrency: "EUR", currency: "USD", rate: "1.1"), ExchangeRate(date: "2025-05-01", baseCurrency: "EUR", currency: "USD", rate: "1.25")]
let fxFifo = try calculatePayments(fxPaymentDoc, options: OverviewOptions(date: "2025-06-30", from: "2024-12-31"), mode: .trades, gross: false)
let fxAverage = try calculatePayments(fxPaymentDoc, options: OverviewOptions(date: "2025-06-30", from: "2024-12-31", costMethod: "movingAverage"), mode: .trades, gross: false)
try require(fxFifo.entries.compactMap(\.amount) == ["-379.51", "93.82"] && fxAverage.entries.compactMap(\.amount) == ["-431.02", "128.16"], "PP historical FX trade payments for FIFO and moving average")
let paymentTransferDoc = PortfolioDocument(securities: [Security(id: "ts", name: "Transfer", currency: "EUR", prices: [Price(date: "2024-01-01", value: "100")])], portfolios: [Portfolio(id: "source", name: "Source"), Portfolio(id: "destination", name: "Destination")], transactions: [
  Transaction(id: "transfer-buy", ownerType: "portfolio", ownerId: "source", type: "BUY", date: "2024-01-01T00:00", amount: "1000", currency: "EUR", shares: "10", securityId: "ts"),
  Transaction(id: "transfer-out", ownerType: "portfolio", ownerId: "source", type: "TRANSFER_OUT", date: "2024-07-01T00:00", amount: "0", currency: "EUR", shares: "5", securityId: "ts", crossEntryId: "transfer-pair"),
  Transaction(id: "transfer-in", ownerType: "portfolio", ownerId: "destination", type: "TRANSFER_IN", date: "2024-07-01T00:00", amount: "0", currency: "EUR", shares: "5", securityId: "ts", crossEntryId: "transfer-pair"),
  Transaction(id: "transfer-sale", ownerType: "portfolio", ownerId: "destination", type: "SELL", date: "2025-01-01T00:00", amount: "800", currency: "EUR", shares: "5", securityId: "ts")
])
for method in ["fifo", "movingAverage"] {
  let payments = try calculatePayments(paymentTransferDoc, options: OverviewOptions(date: "2025-01-01", from: "2023-12-31", costMethod: method), mode: .trades, gross: false)
  try require(payments.entries.compactMap(\.amount) == ["300"], "PP gross payments after portfolio transfer, \(method)")
}
let multiLotAll = try calculatePayments(multiLotDoc, options: OverviewOptions(date: "2025-06-30", from: "2024-12-31", costMethod: "movingAverage"), mode: .all, gross: true)
let monthlyAll = Dictionary(grouping: multiLotAll.entries, by: \.date).mapValues { rows in rows.compactMap { $0.amount.flatMap { Decimal(string: $0) } }.reduce(Decimal.zero, +) }
try require(monthlyAll["2025-01-02"] == -5 && monthlyAll["2025-02-02"] == -6 && monthlyAll["2025-05-01"] == -450 && monthlyAll["2025-06-01"] == Decimal(string: "176.67"), "PP total payments deduct opening and closing charges separately")
var recordedFxDoc = fxPaymentDoc
recordedFxDoc.securities[0].currency = "EUR"
let grossForex = ["850", "550", "680", "315"]
let grossUsd = ["1000", "600", "840", "390"]
let recordedRates = ["1.176470588235294117647058824", "1.090909090909090909090909091", "1.235294117647058823529411765", "1.238095238095238095238095238"]
for index in recordedFxDoc.transactions.indices {
  recordedFxDoc.transactions[index].units.append(TransactionUnit(type: "GROSS_VALUE", amount: grossUsd[index], currency: "USD", forexAmount: grossForex[index], forexCurrency: "EUR", exchangeRate: recordedRates[index]))
}
let recordedFifo = try calculatePayments(recordedFxDoc, options: OverviewOptions(date: "2025-06-30", from: "2024-12-31"), mode: .trades, gross: false)
let recordedAverage = try calculatePayments(recordedFxDoc, options: OverviewOptions(date: "2025-06-30", from: "2024-12-31", costMethod: "movingAverage"), mode: .trades, gross: false)
try require(recordedFifo.entries.compactMap(\.amount) == ["-390", "95"] && recordedAverage.entries.compactMap(\.amount) == ["-440", "128.33"], "PP trade payments use split recorded FX gross amounts")
var midnightDoc = multiLotDoc
midnightDoc.transactions = [multiLotDoc.transactions[2], multiLotDoc.transactions[0]]
midnightDoc.transactions[0].date = "2025-05-01T00:00:01"
midnightDoc.transactions[0].amount = "1100"
midnightDoc.transactions[0].shares = "10"
midnightDoc.transactions[0].units = []
midnightDoc.transactions[1].date = "2025-05-01T00:00:02"
midnightDoc.transactions[1].amount = "1000"
midnightDoc.transactions[1].units = []
let midnightTrades = try collectClosedTrades(midnightDoc, options: OverviewOptions(date: "2025-06-30"))
var midnightRejected = false
do { _ = try calculatePayments(midnightDoc, options: OverviewOptions(date: "2025-06-30", from: "2024-12-31"), mode: .trades, gross: false) } catch { midnightRejected = true }
try require(midnightTrades.trades.first?.entryValue == "1000" && midnightTrades.warnings.contains(where: { $0.contains("Mitternachtsreihenfolge") }) && midnightRejected, "PP midnight seconds prioritize transaction type and inconsistent direction is rejected")
let groupContext = try preparePortfolioReport(unusualGroupDoc, scope: .group(mixedGroup), options: OverviewOptions(date: "2025-06-30", from: "2023-12-31"))
let scopedMixed = try calculateScopedOverview(groupContext)
let scopedAttribution = try calculateAttribution(groupContext.document, options: groupContext.options)
try require(scopedMixed.totalValue == mixedGroupResult.totalValue && close(scopedMixed.irr, mixedGroupResult.irr!) && close(scopedMixed.twr, mixedGroupResult.twr!) && scopedAttribution.endValue == scopedMixed.totalValue, "weighted report scope shares one valuation and performance context")
let portfolioOnlyContext = try preparePortfolioReport(chargePaymentsDoc, scope: .group(incomeGroup), options: OverviewOptions(date: "2025-06-30", from: "2024-12-31"))
let portfolioOnlyOverview = try calculateScopedOverview(portfolioOnlyContext)
try require(portfolioOnlyOverview.totalValue == incomeResult.totalValue && portfolioOnlyOverview.balances.isEmpty, "group report hides synthetic reference accounts")
for method in ["fifo", "movingAverage"] {
  let filteredPayments = try calculatePayments(paymentTransferDoc, options: OverviewOptions(date: "2025-01-01", from: "2023-12-31", portfolioId: "destination", costMethod: method, includeReferenceAccount: false), mode: .trades, gross: false)
  try require(filteredPayments.entries.compactMap(\.amount) == ["800"], "PP scoped transfer becomes zero-cost inbound delivery: \(method)")
}
let shortAveragePayments = try calculatePayments(shortDoc, options: OverviewOptions(date: "2025-01-01", from: "2023-12-31", costMethod: "movingAverage"), mode: .trades, gross: false)
try require(shortAveragePayments.entries.isEmpty, "PP moving average omits closed short trades")
var unrelatedShortAndTransfer = paymentTransferDoc
unrelatedShortAndTransfer.securities += shortDoc.securities
unrelatedShortAndTransfer.portfolios += shortDoc.portfolios
unrelatedShortAndTransfer.transactions += shortDoc.transactions
let unrelatedPayments = try calculatePayments(unrelatedShortAndTransfer, options: OverviewOptions(date: "2025-01-01", from: "2023-12-31"), mode: .trades, gross: false)
try require(Set(unrelatedPayments.entries.compactMap(\.amount)) == Set(["200", "300"]), "unrelated short does not block a separate long transfer")
for method in ["fifo", "movingAverage"] {
  var groupOptions = groupContext.options
  groupOptions.costMethod = method
  let payments = try calculatePayments(groupContext.document, options: groupOptions, mode: .trades, gross: false)
  try require(payments.entries.compactMap(\.amount) == ["12.5"], "PP weighted group trade payments: \(method)")
}
let materializedGroup = try materializePortfolioReport(unusualGroupDoc, scope: .group(mixedGroup))
let materializedOverview = try calculateOverview(materializedGroup, options: groupContext.options)
try require(materializedOverview.totalValue == mixedGroupResult.totalValue && close(materializedOverview.twr, mixedGroupResult.twr!), "materialized dashboard group retains PP weighted valuation and return")
let materializedAccount = try materializePortfolioReport(unusualGroupDoc, scope: .account("a"))
let accountContext = try preparePortfolioReport(unusualGroupDoc, scope: .account("a"), options: OverviewOptions(date: "2025-06-30", from: "2024-12-31"))
let directAccountOverview = try calculateScopedOverview(accountContext)
let materializedAccountOverview = try calculateOverview(materializedAccount, options: OverviewOptions(date: "2025-06-30", from: "2024-12-31"))
try require(materializedAccount.portfolios.isEmpty && materializedAccountOverview.totalValue == directAccountOverview.totalValue && close(materializedAccountOverview.twr, directAccountOverview.twr!), "materialized account remains within account scope")
try require(reportScopeContainsAccount("a", document: unusualGroupDoc, scope: .group(mixedGroup)) && !reportScopeContainsAccount("a", document: unusualGroupDoc, scope: .portfolio("p", includeReferenceAccount: false)) && reportScopeContainsPortfolio("p", document: unusualGroupDoc, scope: .group(mixedGroup)) && !reportScopeContainsPortfolio("p", document: unusualGroupDoc, scope: .account("a")), "scope membership excludes internal synthetic accounts")
for includeAccount in [false, true] {
  let scope = PortfolioReportScope.portfolio("p", includeReferenceAccount: includeAccount)
  let options = OverviewOptions(date: "2025-06-30", from: "2024-12-31")
  let direct = try calculateScopedOverview(preparePortfolioReport(unusualGroupDoc, scope: scope, options: options))
  let materialized = try calculateOverview(materializePortfolioReport(unusualGroupDoc, scope: scope), options: options)
  try require(materialized.totalValue == direct.totalValue && close(materialized.twr, direct.twr!), "materialized portfolio matches selected overview with include account \(includeAccount)")
}
var multiRebalanceDoc = rebalanceDoc
multiRebalanceDoc.accounts.append(Account(id: "rb-extra", name: "Additional", currency: "EUR"))
multiRebalanceDoc.transactions.append(Transaction(id: "rb-extra-deposit", ownerType: "account", ownerId: "rb-extra", type: "DEPOSIT", date: "2025-01-01T00:00", amount: "300", currency: "EUR", shares: "0"))
multiRebalanceDoc.taxonomies[0].root.children[0].assignments.append(ClassificationAssignment(vehicleId: "rb-extra", weight: "10000"))
let multiRebalance = try calculateSimpleRebalancing(multiRebalanceDoc, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: "0", includedVehicleIds: ["a", "s", "rb-extra"])
try require(multiRebalance.items.first(where: { $0.vehicleId == "s" })?.change == "-180.87" && multiRebalance.items.first(where: { $0.vehicleId == "rb-extra" })?.change == "-180.87" && multiRebalance.items.first(where: { $0.vehicleId == "a" })?.change == "361.75" && multiRebalance.items.filter(\.ambiguous).count == 2 && multiRebalance.items.allSatisfy(\.exact), "PP two-asset rebalancing marks ambiguous equal proposals")
let accountOnlySecurity = try calculateSecurityPerformance(doc, options: OverviewOptions(date: "2025-06-30", from: "2024-12-31", accountId: "a"))
let accountOnlyTrades = try collectClosedTrades(doc, options: OverviewOptions(date: "2025-06-30", from: "2024-12-31", accountId: "a"))
try require(accountOnlySecurity.isEmpty && accountOnlyTrades.trades.isEmpty && accountOnlyTrades.openTrades.isEmpty, "account-only scope never includes other portfolio holdings or trades")
for (amount, proposal, cash) in [("100", "-150.87", "401.75"), ("-100", "-210.87", "321.75")] {
  let result = try calculateSimpleRebalancing(multiRebalanceDoc, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: amount, includedVehicleIds: ["a", "s", "rb-extra"])
  try require(result.items.first(where: { $0.vehicleId == "s" })?.change == proposal && result.items.first(where: { $0.vehicleId == "rb-extra" })?.change == proposal && result.items.first(where: { $0.vehicleId == "a" })?.change == cash, "PP ambiguous rebalancing contribution \(amount)")
}
struct SplitPrecisionGolden: Decodable {
  struct Scenario: Decodable { var newShares: String; var oldShares: String; var input: String; var shares: String; var quote: String }
  var splitPrecision: [Scenario]
}
let splitGolden = try JSONDecoder().decode(SplitPrecisionGolden.self, from: Data(contentsOf: ReferenceCase(id: "performance/stock-split-precision").file("oracle/stock-split-precision")))
for row in splitGolden.splitPrecision {
  let unscaled = NSDecimalNumber(decimal: Decimal(string: row.input)! / 100_000_000).stringValue
  let sample = PortfolioDocument(securities: [Security(id: "precision-s", name: "Precision", currency: "EUR", prices: [Price(date: "2025-01-01", value: unscaled)])], portfolios: [Portfolio(id: "precision-p", name: "Precision")], transactions: [Transaction(id: "precision-t", ownerType: "portfolio", ownerId: "precision-p", type: "BUY", date: "2025-01-01T00:00", amount: "1", currency: "EUR", shares: unscaled, securityId: "precision-s")])
  let adjusted = try previewStockSplit(sample, securityId: "precision-s", exDate: "2025-01-02", newShares: row.newShares, oldShares: row.oldShares)
  let expectedShares = NSDecimalNumber(decimal: Decimal(string: row.shares)! / 100_000_000).stringValue
  let expectedQuote = NSDecimalNumber(decimal: Decimal(string: row.quote)! / 100_000_000).stringValue
  try require(adjusted.document.transactions[0].shares == expectedShares && adjusted.document.securities[0].prices[0].value == expectedQuote, "PP split MathContext 10: \(row.input), \(row.newShares):\(row.oldShares)")
}
for amount in ["0", "100", "-100"] {
  let excluded = try calculateSimpleRebalancing(rebalanceDoc, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: amount, includedVehicleIds: ["a"])
  try require(excluded.items.count == 1 && excluded.items[0].vehicleId == "a" && excluded.items[0].change == amount && !excluded.items[0].exact && !excluded.items[0].ambiguous, "PP excluded category produces inexact fixed-sum proposal \(amount)")
}
var balancedRebalance = rebalanceDoc
balancedRebalance.securities[0].prices = [Price(date: "2025-01-01", value: "100")]
balancedRebalance.transactions = [Transaction(id: "balanced-cash", ownerType: "account", ownerId: "a", type: "DEPOSIT", date: "2025-01-01T00:00", amount: "400", currency: "EUR", shares: "0"), Transaction(id: "balanced-stock", ownerType: "portfolio", ownerId: "p", type: "DELIVERY_INBOUND", date: "2025-01-01T00:00", amount: "600", currency: "EUR", shares: "6", securityId: "s")]
let balancedExcluded = try calculateSimpleRebalancing(balancedRebalance, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: "100", includedVehicleIds: ["a"])
try require(balancedExcluded.items.first?.change == "100" && balancedExcluded.items.first?.exact == true, "PP balanced excluded category remains exact")
struct RebalanceRoundingGolden: Decodable {
  struct Item: Decodable { var id: String; var change: String; var exact: Bool; var ambiguous: Bool }
  struct Scenario: Decodable { var amount: String; var items: [Item] }
  var rebalance: [Scenario]
}
let rebalanceRounding = try JSONDecoder().decode(RebalanceRoundingGolden.self, from: Data(contentsOf: ReferenceCase(id: "rebalancing/rebalance-rounding").file("oracle/rebalance-rounding")))
for scenario in rebalanceRounding.rebalance where ["-50", "-47", "-1", "1", "47", "50"].contains(scenario.amount) {
  let amount = NSDecimalNumber(decimal: Decimal(string: scenario.amount)! / 100).stringValue
  let result = try calculateSimpleRebalancing(multiRebalanceDoc, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: amount, includedVehicleIds: ["a", "s", "rb-extra"])
  let expected = scenario.items.filter(\.ambiguous).map { NSDecimalNumber(decimal: Decimal(string: $0.change)! / 100).stringValue }
  try require(result.items.filter(\.ambiguous).map(\.change).sorted() == expected.sorted(), "PP ambiguous rebalancing cent rounding \(scenario.amount)")
}
let splitOverflowDoc = PortfolioDocument(securities: [Security(id: "overflow-s", name: "Overflow", currency: "EUR", prices: [Price(date: "2025-01-01", value: "92233720368.54775807")])])
var splitOverflowRejected = false
do { _ = try previewStockSplit(splitOverflowDoc, securityId: "overflow-s", exDate: "2025-01-02", newShares: "1", oldShares: "2") } catch { splitOverflowRejected = true }
try require(splitOverflowRejected, "split rejects scaled integer overflow instead of wrapping")
struct PlanPrecisionGolden: Decodable {
  struct Scenario: Decodable { var amount: String; var price: String; var shares: String }
  var planPrecision: [Scenario]
}
let planGolden = try JSONDecoder().decode(PlanPrecisionGolden.self, from: Data(contentsOf: ReferenceCase(id: "planning/investment-plan-precision").file("oracle/investment-plan-precision")))
for row in planGolden.planPrecision {
  let amount = NSDecimalNumber(decimal: Decimal(string: row.amount)! / 100).stringValue
  let price = NSDecimalNumber(decimal: Decimal(string: row.price)! / 100_000_000).stringValue
  let expected = NSDecimalNumber(decimal: Decimal(string: row.shares)! / 100_000_000).stringValue
  let plan = InvestmentPlan(id: "precision-plan", name: "Precision", securityId: "precision-s", portfolioId: "precision-p", accountId: "precision-a", start: "2025-01-02T00:00", amount: amount, type: "PURCHASE_OR_DELIVERY")
  let sample = PortfolioDocument(securities: [Security(id: "precision-s", name: "Precision", currency: "EUR", prices: [Price(date: "2025-01-02", value: price)])], accounts: [Account(id: "precision-a", name: "Cash", currency: "EUR")], portfolios: [Portfolio(id: "precision-p", name: "Portfolio", referenceAccountId: "precision-a")], plans: [plan])
  var next = 0
  let generated = try generatePlanTransactions(sample, planId: plan.id, until: "2025-01-02") { next += 1; return "precision-generated-\(next)" }
  try require(generated.transactions.first?.shares == expected, "PP investment plan floating share boundary \(row.amount)/\(row.price)")
}
struct QuoteQualityGolden: Decodable {
  struct Range: Decodable { var start: String; var end: String }
  struct Scenario: Decodable { var calendar: String; var feed: String?; var asOf: String?; var quoteDates: [String]?; var start: String; var end: String; var actual: Int; var expected: Int; var completeness: Double; var missing: [Range]; var unexpected: [Range] }
  var quoteQuality: [Scenario]
}
let qualityGolden = try JSONDecoder().decode(QuoteQualityGolden.self, from: Data(contentsOf: ReferenceCase(id: "market/quote-quality").file("oracle/quote-quality")))
for row in qualityGolden.quoteQuality {
  let dates = row.quoteDates ?? ["2025-01-02", "2025-01-06", "2025-01-11", "2025-01-12", "2025-01-14"]
  let security = Security(id: "quality", name: "Quality", currency: "EUR", calendar: row.calendar, feed: row.feed ?? "MANUAL", prices: dates.map { Price(date: $0, value: "1") }, latest: Price(date: "2025-02-01", value: "2"))
  let actual = try calculateQuoteQuality(security, asOf: row.asOf ?? "2026-11-06")
  try require(actual.checkInterval?.start == row.start && actual.checkInterval?.end == row.end && actual.actualCount == row.actual && actual.expectedCount == row.expected && close(actual.completeness, row.completeness) && actual.missingIntervals.map { "\($0.start):\($0.end)" } == row.missing.map { "\($0.start):\($0.end)" } && actual.unexpectedIntervals.map { "\($0.start):\($0.end)" } == row.unexpected.map { "\($0.start):\($0.end)" }, "PP quote quality \(row.calendar) \(row.feed ?? "MANUAL")")
}
let emptyQuality = try calculateQuoteQuality(Security(id: "empty-quality", name: "Empty", currency: "EUR", latest: Price(date: "2025-01-01", value: "1")), asOf: "2025-01-10")
try require(emptyQuality.checkInterval == nil && emptyQuality.expectedCount == 0 && emptyQuality.completeness == 0, "latest-only security has no historical quote quality interval")
var threeRebalanceDoc = multiRebalanceDoc
threeRebalanceDoc.accounts.append(Account(id: "rb-third", name: "Third", currency: "EUR"))
threeRebalanceDoc.transactions.append(Transaction(id: "rb-third-deposit", ownerType: "account", ownerId: "rb-third", type: "DEPOSIT", date: "2025-01-01T00:00", amount: "100", currency: "EUR", shares: "0"))
threeRebalanceDoc.taxonomies[0].root.children[0].assignments.append(ClassificationAssignment(vehicleId: "rb-third", weight: "10000"))
let threeGolden = try JSONDecoder().decode(RebalanceRoundingGolden.self, from: Data(contentsOf: ReferenceCase(id: "rebalancing/rebalance-three").file("oracle/rebalance-three")))
for scenario in threeGolden.rebalance where ["-50", "-47", "-1", "0", "1", "47", "50"].contains(scenario.amount) {
  let amount = NSDecimalNumber(decimal: Decimal(string: scenario.amount)! / 100).stringValue
  let result = try calculateSimpleRebalancing(threeRebalanceDoc, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: amount, includedVehicleIds: ["a", "s", "rb-extra", "rb-third"])
  let expected = scenario.items.filter(\.ambiguous).map { NSDecimalNumber(decimal: Decimal(string: $0.change)! / 100).stringValue }
  try require(result.items.filter(\.ambiguous).map(\.change).sorted() == expected.sorted() && result.items.filter(\.ambiguous).count == 3 && result.items.allSatisfy(\.exact), "PP three-asset ambiguous rebalancing \(scenario.amount)")
}
var parentRebalanceDoc = multiRebalanceDoc
parentRebalanceDoc.taxonomies[0].root.children[0].assignments.removeLast()
parentRebalanceDoc.taxonomies[0].root.assignments = [ClassificationAssignment(vehicleId: "rb-extra", weight: "10000")]
let parentIDMap = ["11111111-1111-4111-8111-111111111111": "s", "22222222-2222-4222-8222-222222222222": "a", "77777777-7777-4777-8777-777777777777": "rb-extra"]
for file in ["reference/rebalance-parent.pp-0.90.0.json", "reference/rebalance-parent-amounts.pp-0.90.0.json"] {
  let golden = try JSONDecoder().decode(RebalanceRoundingGolden.self, from: Data(contentsOf: ReferenceCase.resolve(file)))
  for scenario in golden.rebalance where ["-10000", "-50", "-47", "-1", "0", "1", "47", "50", "10000"].contains(scenario.amount) {
    let amount = NSDecimalNumber(decimal: Decimal(string: scenario.amount)! / 100).stringValue
    let result = try calculateSimpleRebalancing(parentRebalanceDoc, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: amount, includedVehicleIds: ["a", "s", "rb-extra"])
    for original in scenario.items {
      let expected = NSDecimalNumber(decimal: Decimal(string: original.change)! / 100).stringValue
      let actual = result.items.first { $0.vehicleId == parentIDMap[original.id] }
      try require(actual?.change == expected && actual?.ambiguous == original.ambiguous && actual?.exact == original.exact, "PP root assignment SVD \(scenario.amount) \(original.id)")
    }
  }
}
for weights in [("2500", "7500"), ("7500", "2500")] {
  var unsupportedParent = parentRebalanceDoc
  unsupportedParent.taxonomies[0].root.children[0].weight = weights.0
  unsupportedParent.taxonomies[0].root.children[1].weight = weights.1
  var rejected = false
  do { _ = try calculateSimpleRebalancing(unsupportedParent, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: "0.13", includedVehicleIds: ["a", "s", "rb-extra"]) } catch { rejected = true }
  try require(rejected, "unverified parent SVD weighting \(weights.0)/\(weights.1) is rejected")
}
struct SVDGolden: Decodable {
  struct Scenario: Decodable { var matrix: [[Double]]; var target: [Double]; var solution: [Double]; var rounded: [Int]; var rank: Int; var ambiguous: [Bool] }
  var svdCases: [Scenario]
}
let svdGolden = try JSONDecoder().decode(SVDGolden.self, from: Data(contentsOf: ReferenceCase(id: "performance/svd-matrices").file("oracle/svd-matrices")))
for (index, row) in svdGolden.svdCases.enumerated() {
  let actual = try solvePortfolioLeastSquares(row.matrix, target: row.target)
  let rounded = actual.values.map { Int(floor($0 + 0.5)) }
  try require(actual.rank == row.rank && actual.ambiguous == row.ambiguous && rounded == row.rounded && zip(actual.values, row.solution).allSatisfy { abs($0 - $1) < 1e-8 }, "Commons Math SVD independent matrix \(index): actual \(actual.values), expected \(row.solution)")
}
struct LinearRebalancingGolden: Decodable {
  struct Item: Decodable { var id: String; var cents: Int64; var exact: Bool; var ambiguous: Bool }
  struct Scenario: Decodable { var matrix: [[Double]]; var target: [Int64]; var total: Int64; var items: [Item] }
  var linearRebalancing: [Scenario]
}
let linearGolden = try JSONDecoder().decode(LinearRebalancingGolden.self, from: Data(contentsOf: ReferenceCase(id: "rebalancing/linear-rebalancing").file("oracle/linear-rebalancing")))
for (index, row) in linearGolden.linearRebalancing.enumerated() {
  let equations = zip(row.matrix, row.target).map { coefficients, target in LinearRebalancingConstraint(weights: Dictionary(uniqueKeysWithValues: coefficients.enumerated().filter { $0.element != 0 }.map { ("v\($0.offset)", $0.element) }), targetCents: target) }
  let actual = try solvePortfolioRebalancing(equations, totalCents: row.total)
  let flagsMatch = row.items.allSatisfy { actual[$0.id]?.exact == $0.exact && actual[$0.id]?.ambiguous == $0.ambiguous }
  let amountsMatch = row.items.allSatisfy { actual[$0.id]?.cents == $0.cents }
  func residual(_ values: [String: Int64]) -> Double {
    sqrt(zip(row.matrix, row.target).reduce(0.0) { total, equation in
      let predicted = equation.0.enumerated().reduce(0.0) { $0 + $1.element * Double(values["v\($1.offset)"] ?? 0) }
      return total + pow(predicted - Double(equation.1), 2)
    })
  }
  let originalValues = Dictionary(uniqueKeysWithValues: row.items.map { ($0.id, $0.cents) })
  let actualValues = actual.mapValues(\.cents)
  let roundingBound = sqrt(row.matrix.reduce(0.0) { $0 + pow($1.reduce(0.0) { $0 + abs($1) }, 2) })
  let equivalent = row.items.contains(where: { !$0.exact }) && actual.values.reduce(Int64(0), { $0 + $1.cents }) == row.total && originalValues.values.reduce(Int64(0), +) == row.total && abs(residual(actualValues) - residual(originalValues)) <= roundingBound + 1e-8
  try require(flagsMatch && (amountsMatch || equivalent), "PP fixed sum rebalancing matrix \(index): \(actual), expected \(row.items)")
}
for value in ["100", "2500", "5000", "7500", "9900"] {
  var scenarioDoc = parentRebalanceDoc
  scenarioDoc.taxonomies[0].root.children[0].weight = value
  scenarioDoc.taxonomies[0].root.children[1].weight = String(10000 - Int(value)!)
  let golden = try JSONDecoder().decode(RebalanceRoundingGolden.self, from: Data(contentsOf: ReferenceCase.resolve("reference/rebalance-parent-weight-\(value).pp-0.90.0.json")))
  for scenario in golden.rebalance where ["-39", "0", "13"].contains(scenario.amount) {
    let amount = NSDecimalNumber(decimal: Decimal(string: scenario.amount)! / 100).stringValue
    let result = try calculateGeneralRebalancing(scenarioDoc, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: amount, includedVehicleIds: ["a", "s", "rb-extra"])
    for original in scenario.items {
      let expected = NSDecimalNumber(decimal: Decimal(string: original.change)! / 100).stringValue
      let actual = result.items.first { $0.vehicleId == parentIDMap[original.id] }
      let difference = actual.flatMap { Decimal(string: $0.change) }.map { abs($0 - Decimal(string: expected)!) }
      try require((difference ?? 1) <= Decimal(string: "0.01")! && actual?.ambiguous == original.ambiguous && actual?.exact == original.exact && result.warnings.contains(where: { $0.contains("Cent abweichen") }), "general PP SVD taxonomy \(value) \(scenario.amount): \(String(describing: actual)), expected \(expected)")
    }
  }
}
var overlapRebalance = rebalanceDoc
overlapRebalance.taxonomies[0].root.children[0].assignments[0].weight = "7500"
overlapRebalance.taxonomies[0].root.children[1].assignments.append(ClassificationAssignment(vehicleId: "s", weight: "2500"))
let overlapGolden = try JSONDecoder().decode(RebalanceRoundingGolden.self, from: Data(contentsOf: ReferenceCase(id: "rebalancing/rebalance-overlap").file("oracle/rebalance-overlap")))
for scenario in overlapGolden.rebalance {
  let amount = NSDecimalNumber(decimal: Decimal(string: scenario.amount)! / 100).stringValue
  let result = try calculateGeneralRebalancing(overlapRebalance, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: amount, includedVehicleIds: ["a", "s"])
  for original in scenario.items {
    let expected = NSDecimalNumber(decimal: Decimal(string: original.change)! / 100).stringValue
    let actual = result.items.first { $0.vehicleId == parentIDMap[original.id] }
    try require(actual?.change == expected && actual?.exact == original.exact && actual?.ambiguous == original.ambiguous, "PP overlapping taxonomy \(scenario.amount) \(original.id)")
  }
}
var inexactTaxonomy = rebalanceDoc
inexactTaxonomy.taxonomies[0].root.children[0].weight = "2000"
inexactTaxonomy.taxonomies[0].root.children[0].assignments[0].weight = "5000"
inexactTaxonomy.taxonomies[0].root.children.append(Classification(id: "rbother", name: "Other", weight: "4000", assignments: [ClassificationAssignment(vehicleId: "s", weight: "5000")]))
let inexactGolden = try JSONDecoder().decode(RebalanceRoundingGolden.self, from: Data(contentsOf: ReferenceCase(id: "rebalancing/rebalance-inexact").file("oracle/rebalance-inexact")))
for scenario in inexactGolden.rebalance {
  let amount = NSDecimalNumber(decimal: Decimal(string: scenario.amount)! / 100).stringValue
  let result = try calculateGeneralRebalancing(inexactTaxonomy, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: amount, includedVehicleIds: ["a", "s"])
  for original in scenario.items {
    let expected = NSDecimalNumber(decimal: Decimal(string: original.change)! / 100).stringValue
    let actual = result.items.first { $0.vehicleId == parentIDMap[original.id] }
    try require(actual?.change == expected && actual?.exact == original.exact && actual?.ambiguous == original.ambiguous && result.warnings.contains(where: { $0.contains("Cent abweichen") }), "PP inexact taxonomy \(scenario.amount) \(original.id)")
  }
}
for (fixture, sample) in [("reference/rebalance-excluded.pp-0.90.0.json", rebalanceDoc), ("reference/rebalance-excluded-balanced.pp-0.90.0.json", balancedRebalance)] {
  let golden = try JSONDecoder().decode(RebalanceRoundingGolden.self, from: Data(contentsOf: ReferenceCase.resolve(fixture)))
  for scenario in golden.rebalance {
    let amount = NSDecimalNumber(decimal: Decimal(string: scenario.amount)! / 100).stringValue
    let result = try calculateGeneralRebalancing(sample, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: amount, includedVehicleIds: ["a"])
    for original in scenario.items {
      let expected = NSDecimalNumber(decimal: Decimal(string: original.change)! / 100).stringValue
      let actual = result.items.first { $0.vehicleId == parentIDMap[original.id] }
      try require(actual?.change == expected && actual?.exact == original.exact && actual?.ambiguous == original.ambiguous, "PP general excluded taxonomy \(scenario.amount)")
    }
  }
}
var invalidLinearRejected = false
do { _ = try solvePortfolioRebalancing([LinearRebalancingConstraint(weights: ["bad": .infinity], targetCents: 100)], totalCents: 100) } catch { invalidLinearRejected = true }
try require(invalidLinearRejected, "general rebalancer rejects non-finite coefficients")
for weightText in ["100", "2500", "5000", "7500", "9900"] {
  let golden = try JSONDecoder().decode(RebalanceRoundingGolden.self, from: Data(contentsOf: ReferenceCase.resolve("reference/rebalance-parent-weight-\(weightText).pp-0.90.0.json")))
  let weight = Double(weightText)! / 10000
  let other = 1 - weight
  for scenario in golden.rebalance {
    let amount = Double(scenario.amount)!
    let first = floor(136968 * weight + 0.5) - 106356 + floor(amount * weight + 0.5)
    let second = floor(136968 * other + 0.5) - 30612 + floor(amount * other + 0.5)
    let result = try solvePortfolioLeastSquares([[1, 0, weight], [0, 1, other]], target: [first, second])
    let ids = ["11111111-1111-4111-8111-111111111111", "22222222-2222-4222-8222-222222222222", "77777777-7777-4777-8777-777777777777"]
    let original = ids.map { id in Double(scenario.items.first { $0.id == id }!.change)! }
    let centsAgree = zip(result.values, original).allSatisfy { abs(floor($0 + 0.5) - $1) <= 1 }
    let residualsAgree = abs(result.values[0] + weight * result.values[2] - first) < 1e-7 && abs(result.values[1] + other * result.values[2] - second) < 1e-7
    let minimumNorm = abs(result.values[2] - weight * result.values[0] - other * result.values[1]) < 1e-7
    try require(centsAgree && residualsAgree && minimumNorm && result.rank == 2 && result.ambiguous == [true, true, true], "PP parent SVD matrix \(weightText)/\(scenario.amount)")
  }
}
var excludedParentRejected = false
do { _ = try calculateGeneralRebalancing(parentRebalanceDoc, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: "0", includedVehicleIds: ["a", "s"]) } catch { excludedParentRejected = true }
try require(excludedParentRejected, "excluded ancestor is never silently included in rebalancing")
let baselineRebalanceGolden = try JSONDecoder().decode(RebalanceRoundingGolden.self, from: Data(contentsOf: ReferenceCase(id: "rebalancing/rebalancing").file("oracle/rebalancing")))
for scenario in baselineRebalanceGolden.rebalance {
  let amount = NSDecimalNumber(decimal: Decimal(string: scenario.amount)! / 100).stringValue
  let result = try calculateGeneralRebalancing(rebalanceDoc, taxonomyId: "rebalance", options: OverviewOptions(date: "2026-11-05"), amountToInvest: amount, includedVehicleIds: ["a", "s"])
  for original in scenario.items {
    let expected = NSDecimalNumber(decimal: Decimal(string: original.change)! / 100).stringValue
    let actual = result.items.first { $0.vehicleId == parentIDMap[original.id] }
    try require(actual?.change == expected && actual?.exact == original.exact && actual?.ambiguous == original.ambiguous, "PP general simple taxonomy \(scenario.amount) \(original.id)")
  }
}
var oversizedSVDRejected = false
do { _ = try solvePortfolioLeastSquares([Array(repeating: 1, count: 129)], target: [1]) } catch { oversizedSVDRejected = true }
var oversizedMoneyRejected = false
do { _ = try solvePortfolioRebalancing([], totalCents: Int64.max) } catch { oversizedMoneyRejected = true }
try require(oversizedSVDRejected && oversizedMoneyRejected, "SVD and financial values have explicit safe bounds")
var nonfiniteSVDResultRejected = false
do { _ = try solvePortfolioLeastSquares([[1e-150]], target: [1e308]) } catch { nonfiniteSVDResultRejected = true }
try require(nonfiniteSVDResultRejected, "finite SVD inputs with overflowing solution are rejected")
var nonfiniteSVDToleranceRejected = false
do { _ = try solvePortfolioLeastSquares([[1e308, 0], [0, 1e308]], target: [1, 1]) } catch { nonfiniteSVDToleranceRejected = true }
try require(nonfiniteSVDToleranceRejected, "finite matrix producing overflow tolerance is rejected")
struct DividendCoreGolden: Decodable {
  struct Event: Decodable { var date: String?; var type: String; var details: String?; var source: String?; var paymentDate: String?; var amount: String?; var currency: String? }
  struct Match: Decodable { var id: String; var booking: String?; var events: [Event]; var exDate: String? }
  struct Merge: Decodable { var id: String; var existing: [Event]; var incoming: [Event]; var events: [Event]; var changed: Bool }
  var matching: [Match]; var merge: [Merge]
}
func dividendEvent(_ value: DividendCoreGolden.Event, path: String? = nil) -> SecurityEvent {
  let amount = value.amount.map { NSDecimalNumber(decimal: Decimal(string: $0)! / 100).stringValue }
  return SecurityEvent(date: value.date ?? "", type: value.type, details: value.details, source: value.source, paymentDate: value.paymentDate, amount: amount, currency: value.currency, sourcePath: path)
}
let dividendGolden = try JSONDecoder().decode(DividendCoreGolden.self, from: Data(contentsOf: ReferenceCase(id: "dividends/dividend-core").file("oracle/dividend-core")))
for row in dividendGolden.matching {
  let result = try findDividendExDate(paymentDate: row.booking, events: row.events.map { dividendEvent($0) })
  try require(result == row.exDate, "PP dividend ex-date match \(row.id)")
}
for row in dividendGolden.merge {
  let existing = row.existing.enumerated().map { dividendEvent($0.element, path: "original-\($0.offset)") }
  let security = Security(id: "dividend-s", name: "Dividend", currency: "EUR", events: existing)
  let incoming = row.incoming.map { dividendEvent($0) }
  if row.id.hasPrefix("duplicate_") {
    var rejected = false
    do { _ = try mergeDividendEvents(security, incoming: incoming) } catch { rejected = true }
    try require(rejected, "ambiguous PP dividend duplicates rejected \(row.id)")
  } else {
    let result = try mergeDividendEvents(security, incoming: incoming)
    let clean = result.security.events?.map { event -> SecurityEvent in var copy = event; copy.sourcePath = nil; return copy } ?? []
    let expected = row.events.map { dividendEvent($0) }
    let metadataRetained = row.id != "retain_replace" || result.security.events?.first(where: { $0.date == "2025-01-01" })?.sourcePath == "original-1"
    try require(clean == expected && result.changed == row.changed && metadataRetained, "PP dividend merge and metadata \(row.id)")
  }
}
var invalidDividendDateRejected = false
do { _ = try findDividendExDate(paymentDate: "2025-02-30", events: []) } catch { invalidDividendDateRejected = true }
let absentDividendDate = try findDividendExDate(paymentDate: "", events: [])
try require(invalidDividendDateRejected && absentDividendDate == nil, "dividend matching validates real dates and accepts empty booking")
let nullDividend = SecurityEvent(date: "", type: "DIVIDEND_PAYMENT", source: "divvydiary.com", paymentDate: nil, amount: "0.5", currency: "EUR", sourcePath: "old-null")
let nullDividendSecurity = Security(id: "null-div", name: "Null", currency: "EUR", events: [nullDividend])
var sameDividend = nullDividend; sameDividend.sourcePath = nil; sameDividend.amount = "0.50"
let nullMerge = try mergeDividendEvents(nullDividendSecurity, incoming: [sameDividend])
let noMatch = try findDividendExDate(paymentDate: "2025-01-01", events: [sameDividend])
try require(!nullMerge.changed && nullMerge.security.events?.first?.sourcePath == "old-null" && noMatch == nil, "null dividend dates and cent-equivalent values preserve metadata")
let nilEvents = Security(id: "empty-div", name: "Empty", currency: "EUR")
let emptyDividendMerge = try mergeDividendEvents(nilEvents, incoming: [])
try require(!emptyDividendMerge.changed && emptyDividendMerge.security.events == nil, "empty dividend response leaves nil metadata untouched")
let exTransaction = Transaction(id: "ex-t", ownerType: "account", ownerId: "a", type: "DIVIDENDS", date: "2025-01-02T00:00", amount: "1", currency: "EUR", shares: "0", exDate: "2025-01-01T08:09:10.123")
let exRoundtrip = try JSONDecoder().decode(Transaction.self, from: JSONEncoder().encode(exTransaction))
var legacyJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(exTransaction)) as! [String: Any]; legacyJSON.removeValue(forKey: "exDate")
let legacyTransaction = try JSONDecoder().decode(Transaction.self, from: JSONSerialization.data(withJSONObject: legacyJSON))
try require(exRoundtrip.exDate == "2025-01-01T08:09:10.123" && legacyTransaction.exDate == nil, "transaction ex-date preserves time and decodes legacy records")
let noteEvent = SecurityEvent(date: "2025-01-01", type: "NOTE", paymentDate: "2025-01-10")
let ignoredNote = try findDividendExDate(paymentDate: "2025-01-10", events: [noteEvent])
try require(ignoredNote == nil, "non-dividend security events are ignored in ex-date matching")
var shortThenLong = shortDoc
shortThenLong.transactions += [
  Transaction(id: "long-buy", ownerType: "portfolio", ownerId: "shortP", type: "BUY", date: "2025-02-01T00:00", amount: "605", currency: "EUR", shares: "5", securityId: "shortS", units: [TransactionUnit(type: "FEE", amount: "5", currency: "EUR")]),
  Transaction(id: "long-sell-one", ownerType: "portfolio", ownerId: "shortP", type: "SELL", date: "2025-05-01T00:00", amount: "293", currency: "EUR", shares: "2", securityId: "shortS", units: [TransactionUnit(type: "FEE", amount: "5", currency: "EUR"), TransactionUnit(type: "TAX", amount: "2", currency: "EUR")]),
  Transaction(id: "long-sell-two", ownerType: "portfolio", ownerId: "shortP", type: "SELL", date: "2025-06-01T00:00", amount: "443", currency: "EUR", shares: "3", securityId: "shortS", units: [TransactionUnit(type: "FEE", amount: "5", currency: "EUR"), TransactionUnit(type: "TAX", amount: "2", currency: "EUR")])
]
let shortLongFIFO = try calculatePayments(shortThenLong, options: OverviewOptions(date: "2025-06-30", from: "2023-12-31"), mode: .trades, gross: false)
let shortLongAverage = try calculatePayments(shortThenLong, options: OverviewOptions(date: "2025-06-30", from: "2023-12-31", costMethod: "movingAverage"), mode: .trades, gross: false)
try require(shortLongFIFO.entries.compactMap(\.amount) == ["200", "60", "90"] && shortLongAverage.entries.compactMap(\.amount) == ["-260", "-763.33"] && shortLongAverage.warnings.contains(where: { $0.contains("Short-Deckungskäufe") }), "PP covered short then partial long trades, both cost methods")
let shortLongLater = try calculatePayments(shortThenLong, options: OverviewOptions(date: "2025-06-30", from: "2025-01-31", costMethod: "movingAverage"), mode: .trades, gross: false)
try require(shortLongLater.entries.compactMap(\.amount) == ["-260", "-763.33"], "PP moving average retains closed short history before report period")
let shortLongAll = try calculatePayments(shortThenLong, options: OverviewOptions(date: "2025-06-30", from: "2023-12-31", costMethod: "movingAverage"), mode: .all, gross: false)
let shortLongByDay = Dictionary(grouping: shortLongAll.entries, by: \.date).mapValues { $0.compactMap { $0.amount.flatMap { Decimal(string: $0) } }.reduce(Decimal.zero, +) }
try require(shortLongByDay["2025-02-01"] == -5 && shortLongByDay["2025-05-01"] == -267 && shortLongByDay["2025-06-01"] == Decimal(string: "-770.33"), "PP total payments retain separate fees and taxes after covered short")
var historicalCrossingPayments = shortThenLong
historicalCrossingPayments.transactions[1].shares = "15"
historicalCrossingPayments.transactions.removeAll { $0.id == "long-buy" }
var historicalCrossingRejected = false
do { _ = try calculatePayments(historicalCrossingPayments, options: OverviewOptions(date: "2025-06-30", from: "2025-01-31", costMethod: "movingAverage"), mode: .trades, gross: false) } catch { historicalCrossingRejected = true }
try require(historicalCrossingRejected, "historical direction change remains protected even before report period")
var multiOwnerShort = shortThenLong
multiOwnerShort.portfolios.append(Portfolio(id: "long-p", name: "Other"))
for index in multiOwnerShort.transactions.indices where multiOwnerShort.transactions[index].id.hasPrefix("long-") { multiOwnerShort.transactions[index].ownerId = "long-p" }
var multiOwnerShortRejected = false
do { _ = try calculatePayments(multiOwnerShort, options: OverviewOptions(date: "2025-06-30", from: "2025-01-31", costMethod: "movingAverage"), mode: .trades, gross: false) } catch { multiOwnerShortRejected = true }
try require(multiOwnerShortRejected, "mixed short history across portfolios remains protected")
var shortLongFX = shortThenLong
shortLongFX.securities[0].currency = "USD"
for index in shortLongFX.transactions.indices {
  shortLongFX.transactions[index].currency = "USD"
  for unit in shortLongFX.transactions[index].units.indices { shortLongFX.transactions[index].units[unit].currency = "USD" }
}
shortLongFX.exchangeRates = [ExchangeRate(date: "2023-12-29", baseCurrency: "EUR", currency: "USD", rate: "1.2"), ExchangeRate(date: "2025-01-01", baseCurrency: "EUR", currency: "USD", rate: "1.25"), ExchangeRate(date: "2025-02-01", baseCurrency: "EUR", currency: "USD", rate: "1.1"), ExchangeRate(date: "2025-05-01", baseCurrency: "EUR", currency: "USD", rate: "1.2"), ExchangeRate(date: "2025-06-01", baseCurrency: "EUR", currency: "USD", rate: "1.3")]
let shortLongFXFIFO = try calculatePayments(shortLongFX, options: OverviewOptions(date: "2025-06-30", from: "2023-12-31"), mode: .trades, gross: false)
let shortLongFXAverage = try calculatePayments(shortLongFX, options: OverviewOptions(date: "2025-06-30", from: "2023-12-31", costMethod: "movingAverage"), mode: .trades, gross: false)
try require(shortLongFXFIFO.entries.compactMap(\.amount) == ["193.33", "31.82", "18.88"] && shortLongFXAverage.entries.compactMap(\.amount) == ["-224.18", "-681.24"], "PP covered short then long with historical FX")
var repeatedShortCycles = shortThenLong
repeatedShortCycles.transactions[2].date = "2025-04-01T00:00"
repeatedShortCycles.transactions += [Transaction(id: "short-again", ownerType: "portfolio", ownerId: "shortP", type: "SELL", date: "2025-02-01T00:00", amount: "100", currency: "EUR", shares: "1", securityId: "shortS"), Transaction(id: "cover-again", ownerType: "portfolio", ownerId: "shortP", type: "BUY", date: "2025-03-01T00:00", amount: "80", currency: "EUR", shares: "1", securityId: "shortS")]
var repeatedShortRejected = false
do { _ = try calculatePayments(repeatedShortCycles, options: OverviewOptions(date: "2025-06-30", from: "2023-12-31", costMethod: "movingAverage"), mode: .trades, gross: false) } catch { repeatedShortRejected = true }
try require(repeatedShortRejected, "unverified repeated short phases are rejected")
var earlyInbound = paymentTransferDoc
earlyInbound.transactions[1].date = "2024-07-01T10:00"
earlyInbound.transactions[2].date = "2024-07-01T09:00"
let earlyOverview = try calculateOverview(earlyInbound, options: OverviewOptions(date: "2024-12-31", from: "2023-12-31"))
try require(earlyOverview.holdings.count == 2 && earlyOverview.holdings.allSatisfy { $0.shares == "5" && $0.costBasis == "500" } && earlyOverview.invested == "1000", "PP FIFO transfer with inbound earlier than outbound retains both lots")
var interveningTransfer = earlyInbound
interveningTransfer.transactions.append(Transaction(id: "between-transfer", ownerType: "portfolio", ownerId: "source", type: "BUY", date: "2024-07-01T09:30", amount: "100", currency: "EUR", shares: "1", securityId: "ts"))
let interveningOverview = try calculateOverview(interveningTransfer, options: OverviewOptions(date: "2024-12-31", from: "2023-12-31"))
try require(interveningOverview.holdings.first(where: { $0.portfolioId == "source" })?.costBasis == "600" && interveningOverview.holdings.first(where: { $0.portfolioId == "destination" })?.costBasis == "500", "PP intervening purchase retains both transferred lots")
var interveningSale = earlyInbound
interveningSale.transactions.append(Transaction(id: "between-sale", ownerType: "portfolio", ownerId: "source", type: "SELL", date: "2024-07-01T09:30", amount: "300", currency: "EUR", shares: "2", securityId: "ts"))
let saleOverview = try calculateOverview(interveningSale, options: OverviewOptions(date: "2024-12-31", from: "2023-12-31"))
try require(saleOverview.holdings.first(where: { $0.portfolioId == "source" })?.costBasis == "300" && saleOverview.holdings.first(where: { $0.portfolioId == "destination" })?.costBasis == "500", "PP intervening sale consumes source after transfer")
var nextDayTransfer = earlyInbound
nextDayTransfer.transactions[1].date = "2024-07-02T10:00"
let nextDayOverview = try calculateOverview(nextDayTransfer, options: OverviewOptions(date: "2024-12-31", from: "2023-12-31"))
try require(nextDayOverview.holdings.count == 2 && nextDayOverview.holdings.allSatisfy { $0.costBasis == "500" && $0.shares == "5" }, "PP inbound transfer before outbound on a later day retains both lots")
let beforeOutbound = try calculateOverview(nextDayTransfer, options: OverviewOptions(date: "2024-07-01", from: "2023-12-31"))
try require(beforeOutbound.holdings.first(where: { $0.portfolioId == "source" })?.shares == "10" && beforeOutbound.holdings.first(where: { $0.portfolioId == "destination" })?.shares == "5" && beforeOutbound.holdings.allSatisfy { $0.costBasis == "500" && $0.warnings.contains(where: { $0.contains("noch nicht ausgebucht") }) }, "PP moves lots on inbound date while retaining dated share balances and warning both owners")
var earlyInboundFX = earlyInbound
earlyInboundFX.securities[0].currency = "USD"
for index in earlyInboundFX.transactions.indices { earlyInboundFX.transactions[index].currency = "USD" }
earlyInboundFX.exchangeRates = [ExchangeRate(date: "2023-12-29", baseCurrency: "EUR", currency: "USD", rate: "1.2")]
let earlyFXOverview = try calculateOverview(earlyInboundFX, options: OverviewOptions(date: "2024-12-31", from: "2023-12-31", currency: "EUR"))
try require(earlyFXOverview.holdings.count == 2 && earlyFXOverview.holdings.allSatisfy { $0.shares == "5" && $0.costBasis == "500" } && earlyFXOverview.invested == "833.33", "PP earlier inbound transfer preserves original FX cost and rounding")
var earlyInboundMissingFX = earlyInboundFX
earlyInboundMissingFX.exchangeRates = []
let missingFXOverview = try calculateOverview(earlyInboundMissingFX, options: OverviewOptions(date: "2024-12-31", from: "2023-12-31", currency: "EUR"))
try require(missingFXOverview.holdings.count == 2 && missingFXOverview.holdings.allSatisfy { $0.costBasis == "500" && $0.costBasisInReportCurrency == nil } && missingFXOverview.invested == nil, "missing historical FX leaves converted cost unknown while native costs survive")
for method in ["fifo", "movingAverage"] {
  let options = OverviewOptions(date: "2024-12-31", from: "2023-12-31", costMethod: method)
  let result = try calculateOverview(earlyInbound, options: options)
  let attribution = try calculateAttribution(earlyInbound, options: options)
  try require(result.invested == "1000" && attribution.realizedGain == "0" && attribution.unrealizedGain == "0", "PP earlier inbound transfer leaves valuation and attribution unchanged, \(method)")
}
for time in ["2024-07-01T09:00", "2024-07-01T10:00"] {
  var simultaneous = earlyInbound
  simultaneous.transactions.append(Transaction(id: "same-time", ownerType: "portfolio", ownerId: "source", type: "BUY", date: time, amount: "100", currency: "EUR", shares: "1", securityId: "ts"))
  let overview = try calculateOverview(simultaneous, options: OverviewOptions(date: "2024-12-31", from: "2023-12-31"))
  try require(overview.holdings.first(where: { $0.portfolioId == "destination" })?.costBasis == nil, "transfer with same-time security transaction remains explicitly unknown \(time)")
}
struct TransferLotGolden: Decodable {
  struct Lot: Decodable { var portfolioId: String; var currency: String; var shares: String; var gross: String; var net: String }
  var fifoLots: [Lot]
}
let transferLotGolden = try JSONDecoder().decode(TransferLotGolden.self, from: Data(contentsOf: ReferenceCase(id: "transfers/transfer-in-before-out-lots").file("oracle/transfer-in-before-out-lots")))
let transferFXLotGolden = try JSONDecoder().decode(TransferLotGolden.self, from: Data(contentsOf: ReferenceCase(id: "transfers/transfer-in-before-out-fx-lots").file("oracle/transfer-in-before-out-fx-lots")))
let transferOwnerIds = ["27d5c2a5-f5b3-48b0-a94a-a0aa096885d6": "source", "33333333-3333-4333-8333-333333333333": "destination"]
for (golden, overview, currency) in [(transferLotGolden, earlyOverview, "EUR"), (transferFXLotGolden, earlyFXOverview, "USD")] {
  for lot in golden.fifoLots where lot.currency == currency {
    let cost = NSDecimalNumber(decimal: Decimal(string: lot.gross)! / 100).stringValue
    let shares = NSDecimalNumber(decimal: Decimal(string: lot.shares)! / 100_000_000).stringValue
    let holding = overview.holdings.first { $0.portfolioId == transferOwnerIds[lot.portfolioId] }
    try require(holding?.costBasis == cost && holding?.shares == shares, "original PP per-portfolio FIFO lot \(currency) \(lot.portfolioId)")
  }
}
for (name, result) in [("next-day", nextDayOverview), ("intervening-buy", interveningOverview), ("intervening-sell", saleOverview)] {
  let path = "reference/transfer-in-before-out-\(name).pp-0.90.0.json"
  let original = try JSONDecoder().decode(TransferLotGolden.self, from: Data(contentsOf: ReferenceCase.resolve(path)))
  for holding in result.holdings {
    let originalLots = original.fifoLots.filter { transferOwnerIds[$0.portfolioId] == holding.portfolioId && $0.currency == "EUR" }
    let cents = originalLots.compactMap { Int($0.gross) }.reduce(0, +)
    let shares = originalLots.compactMap { Int($0.shares) }.reduce(0, +)
    try require(!originalLots.isEmpty && holding.costBasis == NSDecimalNumber(decimal: Decimal(cents) / 100).stringValue && holding.shares == NSDecimalNumber(decimal: Decimal(shares) / 100_000_000).stringValue, "original PP per-owner lots for \(name) \(holding.portfolioId ?? "unknown")")
  }
}
var beforeOutboundFXDoc = earlyInboundFX
beforeOutboundFXDoc.transactions[1].date = "2024-07-02T10:00"
let beforeOutboundFX = try calculateOverview(beforeOutboundFXDoc, options: OverviewOptions(date: "2024-07-01", from: "2023-12-31", currency: "EUR"))
for (filename, result, nativeCurrency) in [("reference/transfer-in-before-out-next-day-before-out.pp-0.90.0.json", beforeOutbound, "EUR"), ("reference/transfer-in-before-out-next-day-fx-before-out.pp-0.90.0.json", beforeOutboundFX, "USD")] {
  let original = try JSONDecoder().decode(TransferLotGolden.self, from: Data(contentsOf: ReferenceCase.resolve(filename)))
  for lot in original.fifoLots {
    let cost = NSDecimalNumber(decimal: Decimal(string: lot.gross)! / 100).stringValue
    let holding = result.holdings.first { $0.portfolioId == transferOwnerIds[lot.portfolioId] }
    let actual = lot.currency == nativeCurrency ? holding?.costBasis : holding?.costBasisInReportCurrency
    try require(actual == cost, "original PP pre-outbound FIFO owner and currency \(lot.portfolioId) \(lot.currency)")
  }
}
try require(beforeOutboundFX.holdings.allSatisfy { $0.warnings.contains(where: { $0.contains("noch nicht ausgebucht") }) } && beforeOutboundFX.invested == "833.33", "pending FX transfer warnings and original aggregate cost")
struct TransferGroupGolden: Decodable {
  struct OriginalHolding: Decodable { var shares: String; var value: String }
  struct OriginalLot: Decodable { var currency: String; var gross: String }
  var holdings: [OriginalHolding]
  var fifoLots: [OriginalLot]
}
for (name, weights) in [("group", [String: Int]()), ("group-half", ["source": 5000, "destination": 5000])] {
  let group = PortfolioGroup(id: name, name: name, portfolioIds: ["source", "destination"], accountIds: [], weights: weights)
  let scoped = try materializePortfolioReport(beforeOutboundFXDoc, scope: .group(group))
  let result = try calculateOverview(scoped, options: OverviewOptions(date: "2024-07-01", from: "2023-12-31", currency: "EUR"))
  let original = try JSONDecoder().decode(TransferGroupGolden.self, from: Data(contentsOf: ReferenceCase.resolve("reference/transfer-in-before-out-\(name)-fx.pp-0.90.0.json")))
  try require(original.holdings.count == 1 && result.holdings.count == 1 && result.holdings[0].shares == NSDecimalNumber(decimal: Decimal(string: original.holdings[0].shares)! / 100_000_000).stringValue && result.holdings[0].value == NSDecimalNumber(decimal: Decimal(string: original.holdings[0].value)! / 100).stringValue, "original PP group pre-outbound shares and market value \(name)")
  let eurLot = original.fifoLots.first { $0.currency == "EUR" }!
  let usdLot = original.fifoLots.first { $0.currency == "USD" }!
  try require(result.holdings[0].costBasis == NSDecimalNumber(decimal: Decimal(string: usdLot.gross)! / 100).stringValue && result.holdings[0].costBasisInReportCurrency == NSDecimalNumber(decimal: Decimal(string: eurLot.gross)! / 100).stringValue && !result.holdings[0].warnings.contains(where: { $0.contains("noch nicht ausgebucht") }), "original PP group pre-outbound FIFO and reconstructed date \(name)")
}
struct DepotViewGolden: Decodable {
  struct Record: Decodable { var shares: String; var fifoCost: String; var movingAverageCost: String; var fifoGain: String; var fifoGainRatio: String; var movingAverageGain: String; var movingAverageGainRatio: String }
  struct OriginalHolding: Decodable { var shares: String; var value: String }
  var securityPerformance: [Record]
  var holdings: [OriginalHolding]
}
for (currency, document) in [("eur", nextDayTransfer), ("fx", beforeOutboundFXDoc)] {
  for (stage, date) in [("before", "2024-07-01"), ("after", "2024-07-03")] {
    for owner in ["source", "destination"] {
      let path = "reference/transfer-depot-view-\(currency)-\(stage)-\(owner).pp-0.90.0.json"
      let original = try JSONDecoder().decode(DepotViewGolden.self, from: Data(contentsOf: ReferenceCase.resolve(path)))
      let scoped = try materializePortfolioReport(document, scope: .portfolio(owner, includeReferenceAccount: false))
      for method in ["fifo", "movingAverage"] {
        let result = try calculateOverview(scoped, options: OverviewOptions(date: date, from: "2023-12-31", currency: "EUR", costMethod: method))
        let record = original.securityPerformance[0]
        let expected = method == "fifo" ? record.fifoCost : record.movingAverageCost
        try require(original.holdings.count == 1 && result.holdings.count == 1 && result.holdings[0].shares == NSDecimalNumber(decimal: Decimal(string: original.holdings[0].shares)! / 100_000_000).stringValue && result.holdings[0].costBasisInReportCurrency == NSDecimalNumber(decimal: Decimal(string: expected)! / 100).stringValue, "PP StatementOfAssets filtered portfolio \(currency) \(stage) \(owner) \(method)")
        let fx = try PortfolioFX(scoped)
        let report = try holdingReportMetrics(result.holdings[0], overview: result, fx: fx)
        let ppGain = method == "fifo" ? record.fifoGain : record.movingAverageGain
        let ppRatio = method == "fifo" ? record.fifoGainRatio : record.movingAverageGainRatio
        let expectedGain = NSDecimalNumber(decimal: Decimal(string: ppGain)! / 100).stringValue
        let reportRatioMatches = ppRatio == "Infinity" ? report.gainPercent == nil : close(report.gainPercent, Double(ppRatio)! * 100, 0.000000001)
        try require(report.gain == expectedGain && reportRatioMatches, "PP report-currency holding gain \(currency) \(stage) \(owner) \(method)")
        if currency == "eur" {
          let originalGain = method == "fifo" ? record.fifoGain : record.movingAverageGain
          let ratio = method == "fifo" ? record.fifoGainRatio : record.movingAverageGainRatio
          let gain = NSDecimalNumber(decimal: Decimal(string: originalGain)! / 100).stringValue
          let percentMatches = ratio == "Infinity" ? result.holdings[0].gainPercent == nil : close(result.holdings[0].gainPercent, Double(ratio)! * 100)
          try require(result.holdings[0].gain == gain && percentMatches, "PP depot gain in same currency; non-finite ratio represented as nil \(stage) \(owner) \(method)")
        }
        if currency == "fx" && stage == "after" && owner == "source" && method == "fifo" {
          try require(record.fifoGain == "1" && result.holdings[0].gain == "0" && result.holdings[0].gainPercent == 0, "PP report currency gain includes FX rounding while holding gain uses security currency")
        }
      }
    }
  }
}
let missingReport = try holdingReportMetrics(missingFXOverview.holdings[0], overview: missingFXOverview, fx: PortfolioFX(earlyInboundMissingFX))
try require(missingReport.value == nil && missingReport.costBasis == nil && missingReport.gain == nil && missingReport.gainPercent == nil, "missing historical FX leaves report holding metrics unknown")
var noBasisHolding = earlyFXOverview.holdings[0]
noBasisHolding.costBasisInReportCurrency = nil
let noBasisReport = try holdingReportMetrics(noBasisHolding, overview: earlyFXOverview, fx: PortfolioFX(earlyInboundFX))
try require(noBasisReport.value != nil && noBasisReport.costBasis == nil && noBasisReport.gain == nil && noBasisReport.gainPercent == nil, "missing basis preserves converted market value but not gain")
let originalConvertedLots = transferFXLotGolden.fifoLots.filter { $0.currency == "EUR" }
try require(originalConvertedLots.count == 2 && Set(originalConvertedLots.map(\.gross)) == Set(["41666", "41667"]) && originalConvertedLots.compactMap { Int($0.gross) }.reduce(0,+) == 83333 && originalConvertedLots.allSatisfy { lot in
  let expected = NSDecimalNumber(decimal: Decimal(string: lot.gross)! / 100).stringValue
  return earlyFXOverview.holdings.first(where: { $0.portfolioId == transferOwnerIds[lot.portfolioId] })?.costBasisInReportCurrency == expected
}, "native per-portfolio FX lots match PP 416.66/416.67 rounding")
struct DashboardOpeningGolden: Decodable {
  struct Case: Decodable { var start: String; var scope: String; var series: [String: [Int]] }
  var cases: [Case]
}
let openingGolden = try JSONDecoder().decode(DashboardOpeningGolden.self, from: Data(contentsOf: ReferenceCase(id: "dashboards/dashboard-opening-series").file("oracle/dashboard-opening-series")))
for golden in openingGolden.cases {
  var options = OverviewOptions(date: "2025-06-30", from: golden.start)
  var document = chargePaymentsDoc
  if golden.scope == "account" { options.accountId = "a" }
  if golden.scope == "portfolio" { options.portfolioId = "p"; options.includeReferenceAccount = false }
  if golden.scope == "fx" {
    document = PortfolioDocument(securities: [s], portfolios: [p], transactions: [Transaction(id: "fx-start", ownerType: "portfolio", ownerId: "p", type: "BUY", date: "2025-01-02T10:00", amount: "1005", currency: "USD", shares: "10", securityId: "s", units: [TransactionUnit(type: "FEE", amount: "5", currency: "USD")])], exchangeRates: [ExchangeRate(date: "2025-01-01", baseCurrency: "EUR", currency: "USD", rate: "1.2")])
  }
  let overview = try calculateOverview(document, options: options)
  let enriched = try dashboardTimelineWithOpeningDay(document, options: options, timeline: overview.timeline)
  let original = overview.timeline[0], first = enriched[0]
  func expected(_ key: String) -> Double { Double(golden.series[key]![0]) / 100 }
  try require((first.inbound ?? 0) - (first.outbound ?? 0) == expected("TRANSFERALS") && first.interestNet == expected("INTEREST") && first.interestCharges == expected("INTEREST_CHARGE") && first.earningsNet == expected("EARNINGS") && first.dividendsNet == expected("DIVIDENDS") && first.fees == expected("FEES") && first.taxes == expected("TAXES"), "original PP ClientIndex inclusive start-day payments \(golden.start)")
  try require(first.value == original.value && first.invested == original.invested && first.returnPercent == original.returnPercent && first.absoluteInvested == original.absoluteInvested && Array(enriched.dropFirst()) == Array(overview.timeline.dropFirst()), "opening-day chart augmentation preserves performance anchors and following points \(golden.start)")
  let scope: PortfolioReportScope = golden.scope == "account" ? .account("a") : golden.scope == "portfolio" ? .portfolio("p", includeReferenceAccount: false) : .client
  let materialized = try materializePortfolioReport(document, scope: scope)
  let scopedOptions = OverviewOptions(date: options.date, from: options.from, currency: options.currency)
  let scopedOverview = try calculateOverview(materialized, options: scopedOptions)
  let scopedTimeline = try dashboardTimelineWithOpeningDay(materialized, options: scopedOptions, timeline: scopedOverview.timeline)
  let actual = scopedTimeline[0]
  try require((actual.inbound ?? 0) - (actual.outbound ?? 0) == expected("TRANSFERALS") && actual.interestNet == expected("INTEREST") && actual.interestCharges == expected("INTEREST_CHARGE") && actual.earningsNet == expected("EARNINGS") && actual.dividendsNet == expected("DIVIDENDS") && actual.fees == expected("FEES") && actual.taxes == expected("TAXES"), "original PP materialized dashboard scope \(golden.scope) \(golden.start)")

}
var interestFeeDoc = chargePaymentsDoc
let interestIndex = interestFeeDoc.transactions.firstIndex { $0.id == "charge-interest" }!
interestFeeDoc.transactions[interestIndex].units.append(TransactionUnit(type: "FEE", amount: "0.25", currency: "EUR"))
let interestFeeOptions = OverviewOptions(date: "2025-06-30", from: "2025-06-03")
let interestFeeOverview = try calculateOverview(interestFeeDoc, options: interestFeeOptions)
let interestFeePoints = try dashboardTimelineWithOpeningDay(interestFeeDoc, options: interestFeeOptions, timeline: interestFeeOverview.timeline)
try require(interestFeePoints.first?.fees == 0 && interestFeePoints.first?.taxes == 0.5, "PP ClientIndex ignores interest fees but counts interest tax")
let missingChartOptions = OverviewOptions(date: "2025-01-10", from: "2025-01-02", currency: "EUR")
var missingChartDoc = foreign; missingChartDoc.exchangeRates = []
let chartAnchor = try JSONDecoder().decode(TimelinePoint.self,
  from: Data(#"{"date":"2025-01-02","value":0,"invested":0,"returnPercent":0}"#.utf8))
let missingChart = try dashboardTimelineWithOpeningDay(missingChartDoc, options: missingChartOptions, timeline: [chartAnchor])
try require(missingChart[0].inbound == nil, "missing start-day FX does not fabricate chart flow")
struct InterestFeeGolden: Decodable {
  struct Case: Decodable { var scope: String; var start: String; var dates: [String]; var series: [String: [Int]] }
  var cases: [Case]
}
let interestFeeGolden = try JSONDecoder().decode(InterestFeeGolden.self, from: Data(contentsOf: ReferenceCase(id: "fx/cash-interest-fee").file("oracle/cash-interest-fee")))
var feeCreditEUR = chargePaymentsDoc
let feeCreditIndex = feeCreditEUR.transactions.firstIndex { $0.id == "charge-interest" }!
feeCreditEUR.transactions[feeCreditIndex].units.append(TransactionUnit(type: "FEE", amount: "0.25", currency: "EUR"))
let feeCreditFX = PortfolioDocument(accounts: [Account(id: "usd-interest", name: "USD", currency: "USD")], transactions: [
  Transaction(id: "usd-deposit", ownerType: "account", ownerId: "usd-interest", type: "DEPOSIT", date: "2025-01-01T00:00", amount: "120", currency: "USD", shares: "0"),
  Transaction(id: "usd-interest-credit", ownerType: "account", ownerId: "usd-interest", type: "INTEREST", date: "2025-06-03T10:00", amount: "3", currency: "USD", shares: "0", units: [TransactionUnit(type: "TAX", amount: "0.5", currency: "USD"), TransactionUnit(type: "FEE", amount: "0.25", currency: "USD")])
], exchangeRates: [ExchangeRate(date: "2025-01-01", baseCurrency: "EUR", currency: "USD", rate: "1.2")])
for golden in interestFeeGolden.cases {
  let document = golden.scope == "fx" ? feeCreditFX : feeCreditEUR
  var options = OverviewOptions(date: "2025-06-04", from: golden.start, currency: "EUR")
  if golden.scope == "account" { options.accountId = "a" }
  let result = try calculateOverview(document, options: options)
  let chart = try dashboardTimelineWithOpeningDay(document, options: options, timeline: result.timeline)
  let index = golden.dates.firstIndex(of: "2025-06-03")!
  let point = chart.first { $0.date == "2025-06-03" }!
  func original(_ key: String) -> Double { Double(golden.series[key]![index]) / 100 }
  try require(close(point.fees, original("FEES")) && close(point.taxes, original("TAXES")) && close(point.interestNet, original("INTEREST")), "PP ClientIndex interest fee/FX/scope \(golden.scope)")
  var withoutFee = document
  let transactionIndex = withoutFee.transactions.firstIndex { $0.id == (golden.scope == "fx" ? "usd-interest-credit" : "charge-interest") }!
  withoutFee.transactions[transactionIndex].units.removeAll { $0.type == "FEE" }
  let baseline = try calculateOverview(withoutFee, options: options)
  try require(result.irr == baseline.irr && result.twr == baseline.twr && result.timeline.map(\.invested) == baseline.timeline.map(\.invested), "interest fee chart fix preserves performance/IRR/TWR \(golden.scope)")
}
return 941
}

struct CoreCheckSuite: CheckSuite {
  static let module: CheckModule = .core
  static let name = "core.core"
  static func run() async throws -> Int { try runCoreChecks() }
}
