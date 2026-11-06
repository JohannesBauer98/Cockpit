import java.math.BigDecimal;
import java.time.LocalDate;
import name.abuchen.portfolio.money.*;
import name.abuchen.portfolio.money.impl.*;

/** Synthetic cases against the actual PP 0.90.0 rate-series and converter classes. */
public class CrossCurrencyOracle {
    public static void main(String[] args) {
        var usd = new ExchangeRateTimeSeriesImpl(null,"EUR","USD");
        var chf = new ExchangeRateTimeSeriesImpl(null,"EUR","CHF");
        usd.addRate(new ExchangeRate(LocalDate.parse("2025-01-02"),new BigDecimal("1.2")));
        usd.addRate(new ExchangeRate(LocalDate.parse("2025-01-06"),new BigDecimal("1.3")));
        chf.addRate(new ExchangeRate(LocalDate.parse("2025-01-03"),new BigDecimal("0.9")));
        chf.addRate(new ExchangeRate(LocalDate.parse("2025-01-07"),new BigDecimal("0.95")));
        var source = new ExchangeRateTimeSeries[]{usd,chf,new InverseExchangeRateTimeSeries(usd),new InverseExchangeRateTimeSeries(chf),new ChainedExchangeRateTimeSeries(new InverseExchangeRateTimeSeries(usd),chf),new ChainedExchangeRateTimeSeries(new InverseExchangeRateTimeSeries(chf),usd)};
        String[] ids={"EUR-USD","EUR-CHF","USD-EUR","CHF-EUR","USD-CHF","CHF-USD"};
        String[] days={"2025-01-01","2025-01-02","2025-01-03","2025-01-05","2025-01-06","2025-01-07"};
        long[] amounts={1,2,13,50,100,10000,100000000, -1,-2,-13,-50,-100};
        System.out.print("{\"cases\":["); boolean first=true;
        for(int i=0;i<source.length;i++) for(String ds:days) {
            var series=source[i]; var date=LocalDate.parse(ds);
            var converter = new CurrencyConverter() {
                public String getTermCurrency(){return series.getTermCurrency();}
                public ExchangeRate getRate(LocalDate d,String c){return series.lookupRate(d).orElseThrow();}
                public CurrencyConverter with(String c){throw new UnsupportedOperationException();}
            };
            if(!first)System.out.print(","); first=false;
            System.out.print("{\"pair\":\""+ids[i]+"\",\"date\":\""+ds+"\",\"rate\":\""+series.lookupRate(date).orElseThrow().getValue().toPlainString()+"\",\"conversions\":[");
            for(int a=0;a<amounts.length;a++) {if(a>0)System.out.print(","); System.out.print("\""+converter.convert(date,Money.of(series.getBaseCurrency(),amounts[a])).getAmount()+"\"");}
            System.out.print("]}");
        }
        System.out.println("]}");
    }
}
