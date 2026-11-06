import java.nio.file.*;
import java.util.*;
import com.google.gson.GsonBuilder;
import name.abuchen.portfolio.model.*;
import name.abuchen.portfolio.datatransfer.*;
import name.abuchen.portfolio.datatransfer.pdf.*;
import name.abuchen.portfolio.online.SecuritySearchProvider;
import name.abuchen.portfolio.online.impl.CoinGeckoQuoteFeed;
import name.abuchen.portfolio.datatransfer.ibflex.IBFlexStatementExtractor;
import name.abuchen.portfolio.datatransfer.xtb.XTBCSVExtractor;
import name.abuchen.portfolio.datatransfer.traderepublic.TradeRepublicCSVExtractor;

/** Originalparser aus dem installierten PP-JAR, keine Workbench-Regeln. */
public class PdfOracle {
    private static List<SecuritySearchProvider> offlineCoins(CoinGeckoQuoteFeed.Coin... coins) {
        return List.of(new SecuritySearchProvider() {
            @Override public List<ResultItem> getCoins() {
                return Arrays.stream(coins).map(CoinGeckoQuoteFeed.Coin::asResultItem).toList();
            }
        });
    }

    public static void main(String[] args) throws Exception {
        var outputs = new ArrayList<Object>();
        boolean combined = args.length > 1 && args[1].equals("--combine");
        for (int n = combined ? 2 : 1; n < args.length; n++) {
            var client = new Client();
            String existingIsin = System.getenv("PP_PDF_SECURITY_ISIN");
            if (existingIsin != null) {
                var security = new Security(); security.setName("Existing reference security");
                security.setIsin(existingIsin); security.setCurrencyCode(Objects.requireNonNull(System.getenv("PP_PDF_SECURITY_CURRENCY")));
                client.addSecurity(security);
            }
            Extractor extractor = switch(args[0]) {
                case "traderepublic" -> new TradeRepublicPDFExtractor(client);
                case "scalablecapital" -> new ScalableCapitalPDFExtractor(client);
                case "baaderbank" -> new BaaderBankPDFExtractor(client);
                case "ingdiba" -> new INGDiBaPDFExtractor(client);
                case "dkb" -> new DkbPDFExtractor(client);
                case "comdirect" -> new ComdirectPDFExtractor(client);
                case "consorsbank" -> new ConsorsbankPDFExtractor(client);
                case "sbroker" -> new SBrokerPDFExtractor(client);
                case "commerzbank" -> new CommerzbankPDFExtractor(client);
                case "postbank" -> new PostbankPDFExtractor(client);
                case "fintechgroupbank" -> new FinTechGroupBankPDFExtractor(client);
                case "ibflex" -> new IBFlexStatementExtractor(client);
                case "n26" -> new N26BankAGPDFExtractor(client);
                case "deutschebank" -> new DeutscheBankPDFExtractor(client);
                case "dab" -> new DABPDFExtractor(client);
                case "onvista" -> new OnvistaPDFExtractor(client);
                case "degiro" -> new DegiroPDFExtractor(client);
                case "c24" -> new C24BankGmbHPDFExtractor(client);
                case "alpaccapital" -> new AlpacCapitalPDFExtractor(client);
                case "bank11" -> new Bank11PDFExtractor(client);
                case "bundesschatz" -> new BundesschatzPDFExtractor(client);
                case "raisinbankag" -> new RaisinBankAGPDFExtractor(client);
                case "tradegateag" -> new TradegateAGPDFExtractor(client);
                case "fordmoney" -> new FordMoneyPDFExtractor(client);
                case "openbanksa" -> new OpenBankSAPDFExtractor(client);
                case "volkswagenbank" -> new VolkswagenBankPDFExtractor(client);
                case "bawagag" -> new BawagAGPDFExtractor(client);
                case "orangebank" -> new OrangeBankPDFExtractor(client);
                case "relai" -> new RelaiPDFExtractor(client) {
                    @Override protected List<SecuritySearchProvider> lookupCryptoProvider() {
                        return List.of(new SecuritySearchProvider() {
                            @Override public List<ResultItem> getCoins() {
                                return List.of(new CoinGeckoQuoteFeed.Coin("bitcoin", "BTC", "Bitcoin").asResultItem());
                            }
                        });
                    }
                };
                case "robinhood" -> new RobinhoodPDFExtractor(client);
                case "crowdestor" -> new CrowdestorPDFExtractor(client);
                case "ginmon" -> new GinmonPDFExtractor(client);
                case "sberbankeuropeag" -> new SberbankEuropeAGPDFExtractor(client);
                case "creditmutuelalliancefederale" -> new CreditMutuelAllianceFederalePDFExtractor(client);
                case "withebankgmbh" -> new WitheBoxGmbHPDFExtractor(client);
                case "suressedirektbank" -> new SuresseDirektBankPDFExtractor(client);
                case "nordaxbankab" -> new NordaxBankABPDFExtractor(client);
                case "upvest" -> new UpvestPDFExtractor(client);
                case "debituminvestments" -> new DebitumInvestmentsPDFExtractor(client);
                case "bigbank" -> new BigbankPDFExtractor(client);
                case "solarisbank" -> new SolarisbankAGPDFExtractor(client);
                case "modenaestonia" -> new ModenaEstoniaPDFExtractor(client);
                case "audibank" -> new AudiBankPDFExtractor(client);
                case "ayvensbank" -> new AyvensBankPDFExtractor(client);
                case "medirectbankplc" -> new MeDirectBankPlcPDFExtractor(client);
                case "bank99" -> new Bank99PDFExtractor(client);
                case "chase" -> new ChasePDFExtractor(client);
                case "nibcbank" -> new NIBCBankPDFExtractor(client);
                case "fidelityinternational" -> new FidelityInternationalPDFExtractor(client);
                case "freiburgerkantonalbank" -> new FreiburgerKantonalbankPDFExtractor(client);
                case "norddeutschelandesbank" -> new NorddeutscheLandesbankPDFExtractor(client);
                case "volksbankwien" -> new VolksbankWienPDFExtractor(client);
                case "simpel" -> new SimpelPDFExtractor(client);
                case "wealthsimpleInvestmentsInc" -> new WealthsimpleInvestmentsIncPDFExtractor(client);
                case "avivaplc" -> new AvivaPLCPDFExtractor(client);
                case "thurgauerkantonalbank" -> new ThurgauerKantonalbankPDFExtractor(client);
                case "schwab" -> new SchwabPDFExtractor(client);
                case "austriananadibank" -> new AustrianAnadiBankPDFExtractor(client);
                case "hargreaveslansdownplc" -> new HargreavesLansdownPlcExtractor(client);
                case "etrade" -> new ETradePDFExtractor(client);
                case "firstradesecuritiesinc" -> new FirstradeSecuritiesIncPDFExtractor(client);
                case "kfintech" -> new KFintechPDFExtractor(client);
                case "basellandschaftlichekantonalbank" -> new BasellandschaftlicheKantonalbankPDFExtractor(client);
                case "stakeshopptyltd" -> new StakeshopPtyLtdPDFExtractor(client);
                case "selfwealth" -> new SelfWealthPDFExtractor(client);
                case "ajbellsecuritieslimited" -> new AJBellSecuritiesLimitedPDFExtractor(client);
                case "computershare" -> new ComputersharePDFExtractor(client);
                case "barclaysbankirelandplc" -> new BarclaysBankIrelandPLCPDFExtractor(client);
                case "akfbank" -> new AkfBankPDFExtractor(client);
                case "abnamrogroup" -> new ABNAMROGroupPDFExtractor(client);
                case "commsec" -> new CommSecPDFExtractor(client);
                case "swisscardaecs" -> new SwisscardAECSPDFExtractor(client);
                case "estateguru" -> new EstateGuruPDFExtractor(client);
                case "bondoracapital" -> new BondoraCapitalPDFExtractor(client);
                case "dekabank" -> new DekaBankPDFExtractor(client);
                case "dzbankgruppe" -> new DZBankGruppePDFExtractor(client);
                case "ebase" -> new EbasePDFExtractor(client);
                case "raiffeisenbankgruppe" -> new RaiffeisenBankgruppePDFExtractor(client);
                case "easybankag" -> new EasyBankAGPDFExtractor(client);
                case "advanziabank" -> new AdvanziaBankPDFExtractor(client);
                case "vbankag" -> new VBankAGPDFExtractor(client);
                case "vzvermoegenszentrumag" -> new VZVermoegenszentrumAGPDFExtractor(client);
                case "sydbankas" -> new SydbankASPDFExtractor(client);
                case "sutorbankgmbh" -> new SutorBankGmbHPDFExtractor(client) {
                    @Override protected List<SecuritySearchProvider> lookupCryptoProvider() {
                        return List.of(new SecuritySearchProvider() {
                            @Override public List<ResultItem> getCoins() {
                                return List.of(new CoinGeckoQuoteFeed.Coin("bitcoin", "BTC", "Bitcoin").asResultItem(),
                                        new CoinGeckoQuoteFeed.Coin("stellar", "XLM", "Stellar").asResultItem());
                            }
                        });
                    }
                };
                case "erstebank" -> new ErsteBankPDFExtractor(client);
                case "targobank" -> new TargobankPDFExtractor(client);
                case "postfinance" -> new PostfinancePDFExtractor(client);
                case "jtdirektbank" -> new JTDirektbankPDFExtractor(client);
                case "quirinbankag" -> new QuirinBankAGPDFExtractor(client);
                case "saxobank" -> new SaxoBankPDFExtractor(client);
                case "arkeadirectbank" -> new ArkeaDirectBankPDFExtractor(client);
                case "direkt1822bank" -> new Direkt1822BankPDFExtractor(client);
                case "filfondbank" -> new FILFondbankPDFExtractor(client);
                case "alpian" -> new AlpianPDFExtractor(client);
                case "liechtensteinischelb" -> new LiechtensteinischeLBPDFExtractor(client);
                case "ubsag" -> new UBSAGBankingAGPDFExtractor(client);
                case "keytradebank" -> new KeytradeBankPDFExtractor(client);
                case "dadatbankenhaus" -> new DADATBankenhausPDFExtractor(client);
                case "neonswitzerlandag" -> new NeonSwitzerlandAGPDFExtractor(client);
                case "zuercherkantonalbank" -> new ZuercherKantonalbankPDFExtractor(client);
                case "creditsuisseag" -> new CreditSuisseAGPDFExtractor(client);
                case "bankslm" -> new BankSLMPDFExtractor(client);
                case "hypothekarbanklenzburgag" -> new HypothekarbankLenzburgAGPDFExtractor(client);
                case "tigerbrokerspteltd" -> new TigerBrokersPteLtdPDFExtractor(client);
                case "fondsdepotbank" -> new FondsdepotBankPDFExtractor(client);
                case "mlpbank" -> new MLPBankingAGPDFExtractor(client);
                case "kbcgroupnv" -> new KBCGroupNVPDFExtractor(client);
                case "santanderconsumerbank" -> new SantanderConsumerBankPDFExtractor(client);
                case "pictetciegruppesa" -> new PictetCieGruppeSAPDFExtractor(client);
                case "stgallerkantonalbank" -> new StGallerKantonalbankPDFExtractor(client);
                case "genobroker" -> new GenoBrokerPDFExtractor(client);
                case "morganstanley" -> new MorganStanleyPDFExtractor(client);
                case "trading212" -> new Trading212PDFExtractor(client);
                case "revolutltd" -> new RevolutLtdPDFExtractor(client);
                case "oldenburgischelandesbankag" -> new OldenburgischeLandesbankAGPDFExtractor(client);
                case "lgtbank" -> new LGTBankPDFExtractor(client);
                case "unicredit" -> new UnicreditPDFExtractor(client);
                case "questradegroup" -> new QuestradeGroupPDFExtractor(client);
                case "findependentag" -> new FindependentAGPDFExtractor(client);
                case "wirbank" -> new WirBankPDFExtractor(client);
                case "weberbank" -> new WeberbankPDFExtractor(client);
                case "merkurprivatbank" -> new MerkurPrivatBankPDFExtractor(client);
                case "vdkbanknv" -> new VDKBankNVPDFExtractor(client);
                case "limetradingcorp" -> new LimeTradingCorpPDFExtractor(client);
                case "libertyvorsorgeag" -> new LibertyVorsorgeAGPDFExtractor(client);
                case "dreibankenedv" -> new DreiBankenEDVPDFExtractor(client);
                case "scorepriorityinc" -> new ScorePriorityIncPDFExtractor(client);
                case "sunrise" -> new SunrisePDFExtractor(client);
                case "apobank" -> new ApoBankPDFExtractor(client);
                case "vanguardgroupeurope" -> new VanguardGroupEuropePDFExtractor(client);
                case "cetesdirecto" -> new CetesDirectoPDFExtractor(client);
                case "schelhammercapitalbankag" -> new SchelhammerCapitalBankAG(client);
                case "gladbacherbankag" -> new GladbacherBankAGPDFExtractor(client);
                case "umweltbankag" -> new UmweltbankAGPDFExtractor(client);
                case "boursedirect" -> new BourseDirectPDFExtractor(client);
                case "boursobank" -> new BoursoBankPDFExtractor(client);
                case "directasim" -> new DirectaSimPDFExtractor(client);
                case "hellobank" -> new HelloBankPDFExtractor(client);
                case "renaultbankdirekt" -> new RenaultBankDirektPDFExtractor(client);
                case "bancobilbaovizcayaargentaria" -> new BancoBilbaoVizcayaArgentariaPDFExtractor(client);
                case "swissquote" -> new SwissquotePDFExtractor(client) {
                    @Override protected List<SecuritySearchProvider> lookupCryptoProvider() {
                        return List.of(new SecuritySearchProvider() {
                            @Override public List<ResultItem> getCoins() {
                                return List.of(new CoinGeckoQuoteFeed.Coin("bitcoin", "BTC", "Bitcoin").asResultItem());
                            }
                        });
                    }
                };
                case "bison" -> new BisonPDFExtractor(client) {
                    @Override protected List<SecuritySearchProvider> lookupCryptoProvider() {
                        return offlineCoins(new CoinGeckoQuoteFeed.Coin("bitcoin", "BTC", "Bitcoin"),
                                new CoinGeckoQuoteFeed.Coin("ethereum", "ETH", "Ethereum"));
                    }
                };
                case "bsdex" -> new BSDEXPDFExtractor(client) {
                    @Override protected List<SecuritySearchProvider> lookupCryptoProvider() {
                        return offlineCoins(new CoinGeckoQuoteFeed.Coin("bitcoin", "BTC", "Bitcoin"),
                                new CoinGeckoQuoteFeed.Coin("ethereum", "ETH", "Ethereum"),
                                new CoinGeckoQuoteFeed.Coin("ripple", "XRP", "XRP"));
                    }
                };
                case "xtb-csv" -> new XTBCSVExtractor(client);
                case "traderepublic-csv" -> new TradeRepublicCSVExtractor(client);
                default -> throw new IllegalArgumentException("Unbekannte Bank");
            };
            var errors = new ArrayList<Exception>();
            var path = Path.of(args[n]);
            var input = new ArrayList<Extractor.InputFile>();
            for (int f = n; f < (combined ? args.length : n + 1); f++) {
                var source = Path.of(args[f]);
                input.addAll((args[0].equals("ibflex") || args[0].endsWith("-csv")) ? List.of(new Extractor.InputFile(source.toFile())) : PDFInputFile.createTestCase(source.getFileName().toString(), new String(Files.readAllBytes(source), java.nio.charset.StandardCharsets.UTF_8)));
            }
            List<Extractor.Item> items;
            if (args[0].endsWith("-csv")) {
                items = new ArrayList<>();
                var cache = new SecurityCache(client);
                for (var file : input) items.addAll(extractor.extract(cache, file, errors));
                extractor.postProcessing(items);
            } else {
                items = extractor.extract(input, errors);
            }
            var transactions = new ArrayList<Object>();
            var skippedItems = new ArrayList<Object>();
            for (var item : items) {
                if (item.isSkipped()) {
                    var row = new LinkedHashMap<String,Object>();
                    var originalMethod = item.getClass().getDeclaredMethod("getOriginalItem"); originalMethod.setAccessible(true);
                    var original = (Extractor.Item) originalMethod.invoke(item);
                    var reasonMethod = item.getClass().getDeclaredMethod("getSkipReason"); reasonMethod.setAccessible(true);
                    row.put("reason", reasonMethod.invoke(item)); row.put("date", item.getDate() == null ? null : item.getDate().toString());
                    row.put("amount", item.getAmount() == null ? null : Long.toString(item.getAmount().getAmount())); row.put("currency", item.getAmount() == null ? null : item.getAmount().getCurrencyCode());
                    row.put("shares", Long.toString(item.getShares())); row.put("source", item.getSource());
                    row.put("isin", item.getSecurity() == null ? null : item.getSecurity().getIsin());
                    row.put("wkn", item.getSecurity() == null ? null : item.getSecurity().getWkn());
                    row.put("securityCurrency", item.getSecurity() == null ? null : item.getSecurity().getCurrencyCode());
                    row.put("type", original.getSubject() instanceof AccountTransaction tx ? tx.getType().name() : original.getTypeInformation());
                    skippedItems.add(row); continue;
                }
                List<Transaction> subjects;
                if (item.getSubject() instanceof BuySellEntry entry) subjects = List.of(entry.getPortfolioTransaction());
                else if (item.getSubject() instanceof AccountTransferEntry entry) subjects = List.of(entry.getSourceTransaction(), entry.getTargetTransaction());
                else if (item.getSubject() instanceof Transaction entry) subjects = List.of(entry);
                else continue;
                for (Transaction tx : subjects) {
                String type = tx instanceof AccountTransaction account ? account.getType().name() : ((PortfolioTransaction) tx).getType().name();
                var row = new LinkedHashMap<String,Object>();
                row.put("type", type); row.put("date", tx.getDateTime().toString()); row.put("currency", tx.getCurrencyCode());
                row.put("source", tx.getSource()); row.put("note", tx.getNote());
                row.put("exDate", tx instanceof AccountTransaction account && account.getExDate() != null ? account.getExDate().toString() : null);
                row.put("amount", Long.toString(tx.getAmount())); row.put("shares", Long.toString(tx.getShares()));
                row.put("fees", Long.toString(tx.getUnitSum(Transaction.Unit.Type.FEE).getAmount())); row.put("taxes", Long.toString(tx.getUnitSum(Transaction.Unit.Type.TAX).getAmount()));
                row.put("isin", tx.getSecurity() == null ? null : tx.getSecurity().getIsin());
                row.put("wkn", tx.getSecurity() == null ? null : tx.getSecurity().getWkn());
                if (args[0].endsWith("-csv") || Set.of("robinhood", "schwab", "hargreaveslansdownplc",
                        "stakeshopptyltd", "selfwealth", "computershare", "sutorbankgmbh", "swissquote",
                        "bison", "bsdex", "postfinance", "tigerbrokerspteltd", "morganstanley",
                        "trading212", "revolutltd", "questradegroup").contains(args[0])) {
                    row.put("ticker", tx.getSecurity() == null ? null : tx.getSecurity().getTickerSymbol());
                }
                row.put("securityCurrency", tx.getSecurity() == null ? null : tx.getSecurity().getCurrencyCode());
                row.put("securityName", tx.getSecurity() == null ? null : tx.getSecurity().getName());
                row.put("units", tx.getUnits().map(unit -> {
                    var values = new LinkedHashMap<String,Object>();
                    values.put("type", unit.getType().name()); values.put("currency", unit.getAmount().getCurrencyCode()); values.put("amount", Long.toString(unit.getAmount().getAmount()));
                    values.put("forexCurrency", unit.getForex() == null ? null : unit.getForex().getCurrencyCode()); values.put("forexAmount", unit.getForex() == null ? null : Long.toString(unit.getForex().getAmount()));
                    values.put("exchangeRate", unit.getExchangeRate() == null ? null : unit.getExchangeRate().toPlainString());
                    return values;
                }).toList());
                var gross = tx.getUnit(Transaction.Unit.Type.GROSS_VALUE);
                if (gross.isPresent()) {
                    var unit = gross.get();
                    row.put("grossValue", Long.toString(unit.getAmount().getAmount()));
                    row.put("forexGrossValue", unit.getForex() == null ? null : Long.toString(unit.getForex().getAmount()));
                    row.put("forexCurrency", unit.getForex() == null ? null : unit.getForex().getCurrencyCode());
                    row.put("exchangeRate", unit.getExchangeRate() == null ? null : unit.getExchangeRate().toPlainString());
                }
                row.put("failure", item.getFailureMessage()); transactions.add(row);
                }
            }
            outputs.add(Map.of("file", path.getFileName().toString(), "transactions", transactions, "skippedItems", skippedItems, "errors", errors.stream().map(Exception::toString).toList()));
            if (combined) break;
        }
        System.out.println(new GsonBuilder().serializeNulls().setPrettyPrinting().create().toJson(outputs));
    }
}
