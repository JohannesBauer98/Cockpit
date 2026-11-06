# Native Importgrenzen und nächste Schritte

Stand: PP 0.90.0, Commit `789cbb149c2d891d9c353dbac467a15f91e5890b`. Quellen sind `datatransfer/ibflex/IBFlexStatementExtractor.java`, die jeweiligen `datatransfer/pdf/*PDFExtractor.java` und die öffentlichen Test-Fixtures. Ein Parsername belegt keine vollständige Adapterparität. Jede Vorschau mit Fehlern darf insgesamt nicht übernommen werden.

| Bereich | Tatsächlich implementiert | Noch offen / Verhalten |
|---|---|---|
| Buchungs-CSV | Quoting einschließlich mehrzeiliger Felder, lokal wiederverwendbare Spaltenzuordnungen, deutsche/englische Zahlen, Kauf/Verkauf mit Gegenbuchung, Kontobuchungen, Ein-/Auslieferungen und explizite Konto-/Depotüberträge | Ein Hauptziel und optional genau ein gewähltes Gegenziel je Datei; alle befüllten Zielnamen werden gegen tatsächliche IDs geprüft. Explizite FX-Teilmenge und allein zugeordneter Kurs für Dividenden, Steuern und Gebühren originalbelegt. Andere implizite Kursmodi, stille Bruttokorrekturen, beliebige Zielzuordnung pro Zeile und weitere Kapitalmaßnahmen bleiben geschützt. |
| XTB-CSV | Cash Operations aus dem Brokerexport, einschließlich Kauf/Verkauf, Dividende, Spin-off-Zahlung, Steuer, Zins sowie CFD-Ergebnis als reine Kontobuchung | Kontowährung aus dem Dateinamen, genau ein Zielkonto. Interne Transfers werden nur bei eindeutig ausgeglichenen Paaren mit Hinweis ausgelassen. |
| Trade-Republic-CSV | Eigener Transaktionsexport mit Handel, Ein-/Auszahlungen, Erträgen, Kosten und geprüften FX-Varianten | Nicht unterstützte Transaktionsarten und unzuordenbare Korrekturen sperren die Datei. |
| CSV-Export | Lesbare Buchungstabelle mit Datum, Typ, Konto/Depot, Wertpapier, Betrag, Währung, Stück und Notiz | Kein verlustfreier Wiederimportvertrag: Gebühren/Steuern, ISIN, FX und Paar-IDs fehlen; beide Seiten von Gegenbuchungen werden exportiert. Für vollständigen Austausch XML verwenden. |
| Kurs-CSV | Datum/Kurs-Zuordnung, acht Dezimalstellen, doppelte Daten/Konflikte und Export | Keine automatische Zuordnung mehrerer Wertpapiere aus einer Datei. |
| Flex Trades | STK/ETF/BOND/OPT/FUND/WAR/IOPT/FOP-Ausführungen, Multiplikator, Netto, gleichwährungsige Provision/Steuer, Stornopaare | Andere Assetklassen und nicht belegte Fremdwährungsprovisionen bei Wertpapiergeschäften blockieren den Import. Keine generelle Konvertierung anhand ConversionRate/AccountInformation. |
| Flex Cash | Ein-/Auszahlung, Dividende, Quellensteuer, Zinsen und Gebühren; eindeutige taggleiche Dividendensteuerzuordnung | Negative Dividendenkorrekturen abgewiesen; mehrdeutige Steuerzuordnung bleibt getrennt mit Warnung. Ein IB-Konto pro Vorschau. |
| Flex CorporateAction | STK/ETF/BOND: Erlös null erzeugt Ein-/Auslieferung, positiver Erlös Kauf/Verkauf anhand Mengenrichtung; vier Original-Goldens | Negative Erlöse, Nullmengen, andere Assetklassen und unbelegte FX-Zuordnung werden abgewiesen. Kein Anspruch auf sämtliche Split-/Spin-off-/Merger-Sonderfälle. |
| Flex CASH-Trade | BUY/SELL von Währungspaaren mit zwei Kontotransaktionen und GROSS_VALUE auf der Ausgangsseite; Provisionen/Steuern separat; beide Richtungen unabhängig geprüft | Konten werden ausdrücklich über `currencyAccountIds` nach Währung ausgewählt. Hauptkonto nur als Default bei bekannter passender Währung. Fehlende/widersprüchliche Zuordnung sperrt; keine Konten werden automatisch erzeugt. |
| Flex Transfer/FxTransaction | Beide Abschnitte ausdrücklich abgewiesen | PP 0.90.0 verarbeitet weder Transfer noch FxTransaction (TODO). Die native sichtbare Ablehnung ist eine dokumentierte Schutzabweichung. CASH-Trades werden daraus nicht nochmals gebucht. |
| Flex SalesTax | Positive Erstattung/negative Steuer als separate Kontobuchungen; Original-Golden | Steuer ohne Konto oder ungültige Werte sperren die Vorschau. Keine allgemeine Mehrkonten-Zuordnung für Kontobuchungen außerhalb CASH-Trades. |
| Flex OptionEAE/SLBActivity | Abschnitte ausdrücklich abgewiesen | Auch der Original-Extractor verarbeitet diese Abschnitte nicht; kein fehlender Originalport wird daraus abgeleitet. |

142 von 142 PDF-Adapterfamilien sind im jeweils belegten Umfang nativ integriert. Der Originalkorpus vergleicht 2137 finanzielle Belege und 18 reine Hinweise aus 2535 Originaltexten. Ein weiterer Beleg stimmt mit einer separat geprüften Upstream-Korrektur überein. 379 Varianten sind geschützt. Alle zuvor akzeptierten Belege blieben im Vergleich erhalten.

Für mehrwährungsfähige PDF-Adapter wie ebase und Swissquote lässt sich je Buchungswährung ein vorhandenes Konto auswählen. Bei Kontoüberträgen wird das gleichwährige Gegenkonto separat gewählt.

- **apoBank.** EUR-Kauf, Verkauf mit Fremdwährung und Dividende. Bestandswertpapier und belegte FX-Rundung separat geprüft.
- **BBVA.** Fonds, Dividenden mit Fremdwährungsabrechnung und Depotgebühren. Zwei widersprüchliche Aktienabrechnungen bleiben gesperrt, die abgestimmten Varianten sind separat geprüft.
- **Bourse Direct.** Französische Auszüge mit Dividenden, Einzahlung, Fremdwährungsverkauf und Depotgebühr. Zwei Originale mit weiteren Bargeldbewegungen oder widersprüchlicher Transaktionssteuer bleiben geschützt.
- **BoursoBank.** Börsenhandel, Fondszeichnungen und -rücknahmen, Fremdwährungsorders sowie Couponübersichten mit Steuer und Sammelsaldo.
- **Cetesdirecto.** MXN-Auszug mit Käufen, Rückzahlungen, zugehöriger Quellensteuer und BONDDIA-Käufen. Der Saldenabgleich stimmt mit der separat ausgeführten Upstream-Korrektur #6175 überein.
- **Directa SIM.** Italienische Handelsabrechnungen mit Einzelausführung in EUR und USD-Kauf mit EUR-Abrechnung.
- **Drei Banken EDV.** EUR-Kauf, -Verkauf und Ausschüttungen mit Fremdwährungsangaben. Ein Original mit widersprüchlichem FX-Brutto bleibt geschützt.
- **Gladbacher Bank.** Kauf, Verkauf und Dividende. Ein Verkauf mit widersprüchlicher Behandlung anrechenbarer Quellensteuer bleibt gesperrt.
- **Hello Bank.** Österreichischer Wertpapierhandel, Erträge und freie Einlieferungen mit EUR-Abrechnung und Fremdwährungen. Eine Ausschüttung mit widersprüchlicher Valuta und FX-Referenz bleibt geschützt.
- **Renault Bank direkt.** EUR-Tages- und Festgeldauszüge mit Einzahlungen, Entnahmen und Zinsen. Drei Originale mit widersprüchlichen Salden, Storno oder doppelter Steuer bleiben geschützt.
- **Schelhammer Capital Bank.** EUR-Handel und Dividenden einschließlich Nullauszahlung mit zwei Steuerabzügen. Der Absender unterscheidet diese Belege von DADAT.
- **Score Priority.** USD-Auszüge mit Wertpapierhandel, Quellensteuer, Fortsetzungsseiten und Kontobewegungen. Ein Original mit ungültiger Wertpapierkennung bleibt geschützt.
- **Sunrise.** Fondsabrechnungen und Ausschüttung mit vollständiger Steuerbelastung. Eine abgeleitete Variante prüft die positive Auszahlung mit zugeordnetem Steuerblock.
- **UmweltBank.** EUR-Käufe und einseitige Kontoauszüge. Ein Festpreiskauf mit vom Beleg abweichendem Original-JAR-Zahlbetrag bleibt gesperrt.
- **Vanguard Group Europe.** Fondskäufe, Rücknahme und Barausschüttungen mit Abgleich der Steuerbeilage und Dublettenschutz für Dividendenseiten.

- **Findependent.** CHF-Handel, Ausschüttungen, Gebühren und Einzahlungen. Neun Bestandskontexte und ein zusammengefügtes Kaufpaket sind separat verglichen.
- **GenoBroker.** EUR-Wertpapierhandel und Ausschüttungen mit ausgewiesenen Gebühren und Steuern. Vier widersprüchliche Originale bleiben geschützt.
- **LGT Bank.** Kauf, Verkauf und Ausschüttungen in CHF, DKK, EUR und USD mit Valor und Fremdwährungsangaben. Zwei Stapelvarianten prüfen die Wiederverwendung vorhandener Wertpapiere.
- **Liberty Vorsorge.** CHF-Käufe und -Verkäufe, Ausschüttungen und Kapitalgewinn mit Valor, fragmentierten Textfeldern und Fremdwährungsangaben.
- **Lime Trading.** USD-Auszüge mit Wertpapierhandel, Kontobewegungen und Quellensteuern. Ein separater Original-JAR-Abgleich bestätigt Einlieferung, Spin-off-Gebühr und Barzuteilung.
- **Merkur Privatbank.** EUR-Wertpapierhandel, Ausschüttungen, Vorabpauschale und Kontoauszüge mit Saldenprüfung.
- **Morgan Stanley.** USD-Dividendenwiederanlage, Quartalsauszüge und Mitarbeiteraktienfreigaben. Die Kontoübersicht verweist auf die benötigten Einzelbelege.
- **Oldenburgische Landesbank.** EUR-Wertpapierhandel, Dividenden, Vorabpauschalen und Kontoauszüge. Fusion, Stornierungen und widersprüchliche Beträge bleiben geschützt.
- **Pictet.** Wertpapierkäufe, -verkäufe und Erträge mit Wertpapierkennung, Gebühren und Fremdwährungsangaben.
- **Questrade.** CAD- und USD-Belege für Handel, Einzahlungen und Ausschüttungen. Drei Käufe mit widersprüchlichen oder unbelegten Beträgen oder Währungen bleiben geschützt.
- **Revolut.** Älterer USD-Auszug, moderne Kontoauszüge und Kaufbestätigung. Die ältere Verkaufsbestätigung ohne Abrechnungsbetrag bleibt geschützt.
- **St.Galler Kantonalbank.** Schweizer Wertpapierhandel und Erträge mit Valoren, Gebühren und Fremdwährungsbelegen.
- **Trading 212.** Aktivitätsauszüge mit EUR-Handel, Steuern, Zinsen, Einzahlungen und Kartenkäufen. Die Vorschau meldet separat abzugleichende Umtauschzeilen.
- **UniCredit.** Käufe und Verkäufe, Dividenden und Vorabpauschalen mit expliziter EUR- oder USD-Kontozuordnung.
- **VDK Bank.** EUR-Handel mit Anleihestückzinsen und Dividenden. Ein abgeleiteter Originalfall prüft eine USD-Dividende mit EUR-Abrechnung.
- **Weberbank.** EUR-Handel, Dividende und Zins, Fremdwährungsanleihe mit Stückzinsen sowie separate Steuererstattungen.
- **WIR Bank.** DE-, EN- und FR-Belege für Handel, Ausschüttungen, Gebühren und VIAC. Eine Stornierung bleibt gesperrt, eine Nullgebühr wird als Hinweis geführt.

- **Bank SLM.** CHF- und EUR-Wertpapierhandel und Dividenden mit Valor, ISIN, Quellensteuer und Bestandswertpapieren.
- **Credit Suisse.** Kauf, Verkauf und Erträge mit separat ausgewiesenen Gebührenrückvergütungen. Ein Originalverkauf mit widersprüchlichem Rabatt bleibt gesperrt.
- **DADAT.** EUR-Auszüge, Dividenden, Käufe und Umbuchungen mit ausdrücklich gewähltem EUR-Gegenkonto. Acht Originale mit Storno, Abweichungen oder unklarer Zuordnung bleiben gesperrt.
- **FIL Fondsbank.** Fondsabrechnungen mit Kauf, Verkauf, Erträgen und Depotentgelt. Ein widersprüchlicher Entgeltverkauf bleibt gesperrt.
- **Fondsdepot Bank.** Fonds-Käufe und -Verkäufe, Erträge, Wiederanlage, Gebühren und separate Steuererstattungen.
- **Hypothekarbank Lenzburg.** Wertpapierhandel, Erträge und Titelrückzahlung mit FX und Quellensteuern. Zusätzlich elf Originalfälle mit bereits vorhandenem CHF-Wertpapier.
- **KBC.** Wertpapierhandel, Erträge und Kontoauszüge mit expliziter EUR- und USD-Kontozuordnung. Ein widersprüchlicher Fremdwährungsbeleg bleibt geschützt.
- **Keytrade.** Deutsch-, französisch- und niederländischsprachiger Handel und Erträge, EUR und USD mit belgischen Steuern und Provision.
- **Liechtensteinische Landesbank.** Wertpapierhandel, Ausschüttungen, Kontoauszüge und Originalhinweis für Festgeld. Storno, unbewerteter Depoteingang und unsaldierter Depotauszug bleiben gesperrt.
- **MLP Banking.** EUR-Käufe und -Verkäufe, Erträge und Depotauszüge. Separat einzulesende Wertpapierumsätze und nicht eindeutig belegte Altentgelte werden angezeigt.
- **neon.** CHF-Simply3a-Tagesauszüge mit Fondskäufen und -verkäufen, Einzahlungen, Verwaltungsgebühren und vollständigem Saldenabgleich.
- **Santander Consumer Bank.** Fondsabrechnungen, Ausschüttungen und deutsche und österreichische Kontoauszüge mit Salden, Valuta und Zinssteuern.
- **Tiger Brokers.** USD-Kontoauszüge mit Handel, Erträgen und Einzahlungen. Sieben Originale mit abweichenden Dividendeneinheiten oder ausgelassenen Zeilen bleiben gesperrt.
- **UBS.** Schweizer und internationale Wertpapierabrechnungen mit Gebühren, Erträgen, Währungsumrechnung und Bestandswertpapieren.
- **Zürcher Kantonalbank.** CHF- und Fremdwährungsabrechnungen, Kauf, Verkauf, Erträge und frankly-Fondszeichnung mit Valor.

- **Alpian.** CHF-Einzelbelege für Handel, Dividenden, Gebühren und Zahlungen, einschließlich belegter EUR-Devisenabrechnungen. Zwei verwaltete Portfolioauszüge bleiben geschützt.
- **Arkéa Direct Bank.** Wertpapierhandel, Erträge, PEA-Liquidität und Finanztransaktionssteuern mit dateiübergreifendem Abgleich.
- **BISON.** EUR-Kryptohandel, Gutscheine, Staking-Einlieferungen und Fiatbewegungen aus Info-Reports sowie Vorabpauschalen.
- **BSDEX.** EUR-Kauf, Verkauf sowie Ein- und Auszahlungen aus der Transaktionshistorie mit Gebühren, Ausführungszeit und stabiler Dokumentkennung.
- **1822direkt.** 1822direkt-Wertpapierhandel, Erträge, Vorabpauschalen und Kontoauszüge. Widersprüchliche Salden und unklare Depotüberträge bleiben geschützt.
- **Erste Bank.** EUR-Wertpapierhandel, Erträge, Sammelabrechnung und Steuern. Sieben Originale mit widersprüchlichen Beträgen, Steuerarten oder Devisenpositionen bleiben gesperrt.
- **PostFinance.** Wertpapierhandel, BTC-Kauf, Erträge, Gebühren, Zahlungsverkehr und CHF-Abschlüsse. Sechs unvollständige oder widersprüchliche Auszüge bleiben geschützt.
- **Quirin.** Einzelbelege, Vorabpauschalen, Kontoauszüge und Quartalsumsätze mit Hinweisen auf separat zu importierende Geschäfte und Saldenabweichungen.
- **Saxo Bank.** Wertpapierhandel, Ausschüttungen, Zinsen, Geldtransfers und Kontoberichte. Ein Beleg mit im Original ignorierter Provisionsgutschrift bleibt gesperrt.
- **Swissquote / Yuh.** Swissquote und Yuh mit Handel, Krypto, Erträgen und Kontoauszügen. Sechs Originale bleiben geschützt. Wechselkurse werden im nativen Modell mit zwölf Nachkommastellen verglichen.
- **Targobank.** Wertpapierhandel, Erträge, Finanzstatus und separat ausgewiesene Steuerbeilagen. Mehrdateiabgleich sichert Betrag, Kontozuordnung, Herkunft und Wertpapierstammdaten.

- **DekaBank.** Tagesauszüge und ausgewählte Quartalsberichte mit Handel, Erträgen, Gebühren, Steuern und Wiederanlage. 19 Varianten bleiben geschützt.
- **DZ Bank Gruppe.** Wertpapierabrechnungen, Erträge und Union-Investment-Umsatzübersichten. Drei Abweichungen betreffen die Zuordnung von Nullsteuer-Units. Abgeschnittene Belege, unklare Konten und Aktiensplits bleiben geschützt.
- **easybank.** Käufe, Verkäufe, Sparpläne, Erträge, Auszüge und Steuerkorrekturen. Ein Dividendenstorno und drei Kapitalmaßnahmen bleiben geschützt.
- **ebase / FNZ Bank.** FNZ-Bank- und ebase-Auszüge, Käufe, Verkäufe, Erträge, Vorabpauschalen und Wiederanlage. Zwei FX-Varianten ohne eindeutigen Liefer- oder Ausführungskurs bleiben geschützt.
- **J&T Direktbank.** Deutsche und slowakische EUR-Tages- und Festgeldauszüge mit Saldenprüfung, Valuta und Zinssteuer. Storno und unzugeordnete Steuerbelastungen bleiben gesperrt.
- **Raiffeisen.** EUR- und CHF-Handel, Erträge, Gebühren, Depot- und Kontoauszüge. Acht unvollständige oder widersprüchliche Originale bleiben geschützt.
- **Sutor Bank / justTRADE.** Sutor Bank und justTRADE mit Einzelhandel, Krypto, Erträgen, Gebühren, Steuern und Depotberichten. Vier Belege mit Originalfehlern bleiben gesperrt.
- **Sydbank.** DKK-Kauf, Verkauf und Dividenden mit dänischer Abrechnung, Courtage und Quellensteuer.
- **V-Bank.** EUR-Kauf, Verkauf und Ertrag sowie USD-Handel mit EUR-Netto, Devisenkurs und umgerechneter Provision.

- **Advanzia.** Tagesgeld und Mastercard-Abrechnungen mit Buchungstag, Soll- und Habenzinsen und Abgleich des gedruckten Saldos.
- **AJ Bell.** GBP-Kauf und -Verkauf mit SEDOL, Handelszeit und Sekundenformat, Referenz und Ordergebühr.
- **akf bank.** EUR-Kontoauszüge mit Valuta, Überweisungen, Festgeld, Gebühren und geordneten Steuerabzügen je Zinsblock.
- **ABN AMRO.** EUR-Tagesgeld und Zinsen mit Saldenprüfung. Ein Original mit widersprüchlicher Steuerverbuchung bleibt gesperrt.
- **Austrian Anadi Bank.** EUR-Tages- und Festgeld, Ein- und Auszahlungen, Zinsertrag und KESt. Widersprüchlicher Originalsaldo geschützt.
- **Barclays.** EUR-Kreditkartenauszüge mit Wertstellung, Soll- und Habenzinsen, Abgeltungsteuer und Soli. Saldenlücken werden angezeigt.
- **Radicant.** CHF-Einzelabrechnungen von Radicant für Kauf, Zeichnung, Verkauf und Rücknahme mit ISIN und Valor ohne FX.
- **Bondora.** EUR-Go-&-Grow-Auszüge mit deutschen und englischen Betrags- und Datumsformaten, Zinsen und Saldenwarnung.
- **CommSec.** AUD-Aktienabrechnungen mit Ticker, Brokerage und GST. Die Vorschau erklärt die PP-Bruttowertabweichung.
- **Computershare.** USD-Mitarbeiterkaufplan mit CUSIP, Ticker und Kaufgebühren. Gedruckte Dividendenübersicht wird angezeigt.
- **Estateguru.** Deutsche und englische EUR-Transaktionsberichte mit Kapitalbewegungen, Zinsen, Gebühren und Saldenwarnung bei unvollständigem Saldoabgleich.
- **E*TRADE.** USD-Kauf, Verkauf und Mitarbeiteraktien-Freigabe mit Einlieferung, Verkauf und Steuerentnahme.
- **Firstrade.** USD-ETF-Kauf, Aktien-Leerverkauf und Optionsverkauf mit Kontraktkennung, Valuta und Gebühren.
- **Hargreaves Lansdown.** GBP-Einzelkäufe und -verkäufe mit Pence-Kurs, Handelstag, Ticker oder ISIN und Provision.
- **KFintech.** INR-Fonds-Sammelauszüge mit Handel, Dividenden, Steuern und Gebühren. Symbolische Bestandseröffnungen und bekannte ausgelassene Stornos werden angezeigt.
- **SelfWealth.** AUD-Einzelgeschäfte mit Ticker und Gebühren. Ein Originalverkauf mit widersprüchlichem Netto bleibt gesperrt.
- **Stakeshop.** Australische AUD-Handelsbestätigungen mit ASX-Ticker, Bestätigungsnummer und Brokerage.
- **Swisscard.** Kartenabrechnungen mit Zahlungen, Rückerstattungen, Gebühren und Wechselkursangaben in der Notiz. Die Summe der neuen Umsätze wird abgeglichen.
- **VZ Depotbank.** CHF-Käufe, Emissionszeichnungen und Ausschüttungen mit Valor, Ausführungszeit, Ex-Tag, Steuern und Gebühren.

- **DAB.** 55 von 65 öffentlichen Belegen, 95 Originalbuchungen und 86 geordnete Units. Zehn Layouts bleiben geschützt, darunter alle fünf vom Original als Fehler markierten Fälle.
- **Onvista.** 67 finanzielle Vergleiche und drei reine Hinweise aus 86 öffentlichen Belegen. 16 geschützte Varianten, 70 XML-Rundläufe.
- **DEGIRO.** 64 von 79 öffentlichen Belegen mit 1.557 finanziell verglichenen Buchungszeilen. Vier ADR-Namen weichen dokumentiert ab. 15 geschützte Belege.
- **C24.** Acht EUR-Auszüge mit 67 Originalbuchungen. Nicht eindeutige Steuerzeilen und andere Währungen bleiben geschützt.
- **Alpac Capital.** Zwei Originalbelege mit fünf USD-Handelsbuchungen und einem Provisionsbetrag. Der native Wertpapiername verwendet das Symbol bei leerem Originalnamen.
- **Bank11.** Zwei Originalauszüge mit 34 Buchungen sowie nativer Kontrolle des Anfangs- und Endsaldos.
- **Bundesschatz.** Drei einseitige Original-EUR-Belege mit fünf Buchungen und zwei Steuer-Units.
- **Raisin Bank.** Sieben öffentliche Originalbelege mit Käufen, Verkauf, Ausschüttungen und Vorabpauschale. Dazu ein separat originalverglichener Hinweis bei null Steuer.
- **Ford Money.** Öffentlicher EUR-Kontoauszug mit drei Originalbuchungen und zwei Steuer-Units. Separater Originalvergleich für Kirchensteuer.
- **Openbank.** Vier Originalabrechnungen mit zwei Käufen und zwei Verkäufen. Belegte EUR-Fonds ohne Gebühren und FX.
- **Tradegate.** Vollständiges öffentliches Inventar aus 19 Originalbelegen mit Handel, Dividenden, Steuern, Vorabpauschalen und Kontobewegungen.

- **VW Bank.** EUR-Auszüge mit Überweisungen und Zinssteuer. Der Saldo wird abgeglichen.
- **BAWAG.** Kreditkartenumsätze mit Valuta und Notiz, öffentliche EUR- und synthetische CHF-Fälle. Steuerzeilen sperren den Auszug.
- **Orange Bank.** EUR-Zins und zwei Übertragspaare. Das Gegenkonto muss ausdrücklich gewählt werden.
- **Relai.** BTC-Käufe mit Fiatbetrag, Gebühr, Gegenbuchung und CoinGecko-Kennung. Verkäufe und Mischwährungen bleiben geschützt.
- **Robinhood.** USD-Kontoauszug mit Handel, Dividenden, Zinsen und Kontobewegungen. Ausstehende Trades und interne Sweep-Bewegungen werden mit Hinweis ausgelassen.
- **Suresse Direkt Bank.** Fortlaufende EUR-Auszugsteile, Überweisungen und Zinsen ohne Steuerabzug. Ein Originalfall mit Doppelabzug bleibt geschützt.
- **Nordax Bank / Bank Norwegian.** EUR-Zinsen, Kontobewegungen und Festgeldüberträge mit ausdrücklich gewähltem Gegenkonto.
- **Upvest.** EUR-Kauf und Verkäufe mit Steuerpositionen. Ein zweisprachiger Beleg erzeugt ein Buchungspaar.
- **Debitum Investments.** EUR-Erträge und Nullbetrags-Hinweise. Aggregierte Anlage- und Tilgungsbeträge werden wie im Original ausgelassen und in der Vorschau erklärt.
- **Audi Bank.** EUR-Auszüge mit Wertstellung, Saldoabgleich und geordneten Steuern einschließlich Original-Nullwerten.
- **Chase.** Deutsche EUR-Tagesgeldauszüge mit laufendem Saldenabgleich und geordneten Zinssteuern.
- **Bank99.** EUR-Kontoauszüge mit getrenntem Buchungstag und Valuta, Zinsen, Bonus und Steuer. Anfangs- und Endsaldo werden abgeglichen.
- **NIBC Direct.** EUR-Kauf und Ausschüttung mit USD-Brutto, Steuer, Ex-Tag und bestehendem EUR-Wertpapier.
- **Fidelity International.** USD-Käufe und -Verkäufe aus Einzel- und mehrseitigen Belegen.
- **Freiburger Kantonalbank.** CHF-Emissionszeichnung mit neunstelliger Valorennummer und Gegenbuchung.
- **Volksbank Wien.** EUR-Dauerauftragskauf mit Spesen und Ertragsbeleg mit getrenntem Steuerabzug. Ein zusätzlicher Originalvergleich deckt eine Gutschrift ab.
- **Aviva.** GBP-Fondsabrechnungen für Kauf und Verkauf mit Orderreferenz und belegten Kennungen.
- **Simpel.** Kauf, Verkauf und Ausschüttungen. Achtstellige Stückzahl aus Betrag und Anteilswert. Nichtnullige Provisionen sind geschützt.
- **Wealthsimple.** Zwei öffentliche Auszüge bleiben wegen vier Originalfehlern ohne Ticker gesperrt. Zwei separat originalverglichene Ableitungen mit ausdrücklich gesetzten Tickern belegen 93 CAD-/USD-Buchungen.
- **Thurgauer Kantonalbank.** Nominalkauf in CHF mit AUD-Wertpapierwährung, Kurs- und Kostenangaben.
- **Schwab.** USD-Wertpapierkäufe und Dividenden aus dem öffentlichen Kontoauszug.
- **Crowdestor.** EUR-Flex-Auszug mit Einlage und Profit. Automatische Auszahlungen bleiben mit Hinweis ausgelassen.
- **Ginmon.** EUR-Gebührenabrechnung mit Rechnungsnummer und Zeitraum.
- **Sberbank Europe.** EUR-Tagesgeld mit Wertstellung. Gedruckte Salden werden wie im Original nicht als Buchung übernommen.
- **Crédit Mutuel / Suravenir.** Einzelner Fonds-Kauf in EUR ohne Gebühr. Nettobetrag und Gegenbuchung sind belegt.
- **Whitebox.** EUR-Gebührenabrechnungen mit einer oder mehreren Zeilen und deutschem Rechnungsdatum.
- **Bigbank.** EUR-Ein- und Auszahlungen, interne Belastungen und Zinsen. Zu- und Abflusssummen werden geprüft.
- **Solaris.** EUR-Rechnungsabschlüsse und Referenzkontoauszug. Buchungsdatum und Valuta folgen dem jeweiligen Originalformat.
- **Modena Estonia.** EUR-Vault-Auszüge mit Zinsen, Boni, Forderungsrückkauf und Originalhinweis bei einem Nullbetrag.
- **Ayvens Bank.** EUR-Auszüge mit Zinsen und Überweisungen. Der Parser gleicht die Zu- und Abgangssummen ab.
- **MeDirect.** EUR-Kauf und -Verkauf mit Abrechnungsreferenz, Stückzahl und geordneten Kostenpositionen.
- **Norddeutsche Landesbank.** EUR- und CHF-Dividenden mit Wertstellung, Ex-Tag, EUR-Netto, Brutto und belegter Quellensteuer.

Comdirect unterstützt nun die belegten Dividenden-, Ausschüttungs- und Zinsgutschriften sowie positive separate Steuerbehandlungen. 19 Original-Mehrdateiszenarien belegen die bankgetrennte Zusammenführung von Ertrags-/Steuerpaaren. Vor der Einzel-Nachbearbeitung vorhandene Brutto-Units werden gesondert gespeichert und nur beim passenden ausgewählten Paar verwendet; Reihenfolge, Quelle und Dateiausschluss bleiben nachvollziehbar. Zusätzlich sind Courtage/Börsenspesen, zwei FX-Teilausführungen, zwei rabattierte Fremdwährungsfonds, eine prozentnotierte Nominalabrechnung, USD-Kontosteuer/-erstattung und drei negative Nettoverkäufe belegt. Bei letzteren werden Bruttoverkauf und separate Gebühren gebucht; die Summe muss dem negativen Banknetto entsprechen, einschließlich originaler FX-Units. Zusätzliche nichtnullige Steuern bei negativem Verkauf sowie erhöhte Fremdwährungs-Steuerbasen mit zusätzlicher Bruttokorrektur werden weiter abgewiesen. Bei Fondsrabatten folgt das FX-Brutto der Original-Nachberechnung; der gedruckte rabattierte Fremdwährungsbetrag wird zusätzlich auf Übereinstimmung mit dem Rabatt geprüft. Nullsteuer-Korrekturbelege, allgemeine Aufteilung zusammengesetzter PDFs und weitere Handels-/FX-Sonderfälle sind noch offen. Die widersprüchliche Original-Nettodividende22 sowie Kauf05 mit Kaufart trotz Bankgutschrift werden ausdrücklich abgewiesen. DKB verwendet zusätzlich die im Original registrierte Absenderzeile 10919 Berlin. Die ISIN wird aus der Wertpapierposition mit WKN gelesen; eine gleich aussehende Umsatzsteuer-ID ist kein zweites Wertpapier. Mehrere unterschiedliche Wertpapierpositionen bleiben Fehler. Kauf04 enthält acht Euro ungeklärte Differenz, Verkauf10/VerkaufStorno01 Original-Storno-Fehler; alle drei bleiben gesperrt.

Zusätzlich zu diesem ausgewählten Korpus sind 16 TR-Zinslayouts und eine eigenständige FX-Steuerkorrektur geprüft. Originalseitig abgewiesene Korrektur-/Übertragsbelege werden nicht als vollständige native Adapterunterstützung gezählt. Drei gesonderte Originalgoldens sichern geschützte Lücken: Dividende12 ergibt original nach Reinvestierung 0,43 EUR statt 0,44 EUR Belegsumme; die Buchungszeile nennt zusätzlich GBP. Dividende19/25 ergeben original 116,92 EUR Dividende plus 14,06 EUR Steuererstattung, obwohl der Beleg 116,92 EUR Gesamtnetto ausweist. Diese Vorschauen bleiben ohne Transaktionen gesperrt; daraus wird keine Abdeckungssteigerung abgeleitet. Storno32/Storno01–03 und Verkauf11 bleiben getrennte Zuordnungs-/Originalwiderspruchsfälle.

Sieben separate TR-Steuerabrechnungen/Optimierungen einschließlich österreichischer ausschüttungsgleicher Erträge werden als TAXES/TAX_REFUND importiert. Die 293 öffentlichen Banktexte enthalten diese sowie die zusätzlichen Zinsfälle und einen gesondert gekennzeichneten steuerfreien Skip; die 22 gesperrten Gegenbeispiele sind separat gekennzeichnet.

S Broker/Sparkasse: Absenderzeile plus bekannter Dokumenttitel bestimmen den Adapter; ein BIC allein genügt nicht. Unterstützt sind belegte klassische und aktuelle Kauf-/Verkaufsabrechnungen, Fondsrabatte, Dividenden und Wertpapierzinsen (letztere wie PP als DIVIDENDS). Zwei FX-Käufe einschließlich Fondsrabatt und drei ältere Fremdwährungsdividenden sind nun mit vollständigen Original-Units geprüft. Der Ausführungszeitpunkt hat Vorrang vor der Auftragserteilung. Zusätzliche Steuerausgleiche, Thesaurierungen, Giroauszüge, Stornos und Belege ohne eindeutigen Absender bleiben gesperrt.

Commerzbank: 30 einzelne Originalbelege sind vollständig verglichen, darunter zehn zusätzliche Steuer-/Erstattungsmitteilungen außerhalb des ausgewählten Hauptkorpus. Vorsteuerabrechnungen und separate Steuerbuchungen tragen unterschiedliche Warnungen gegen unvollständige beziehungsweise doppelte Übernahme. Eindeutige Haupt-/TAXES-Belegpaare werden bei jeder Dateiauswahl neu zusammengeführt und behalten beide Herkunftsdateien. Mehrdeutige Paare, Steuererstattungspaare und mehrere Belege innerhalb einer PDF bleiben gesperrt. Dividende01 (widersprüchliches FX-Brutto), Dividende03 (altes Quellensteuerlayout), Verkauf06 (37-Cent-Differenz) sowie zwei Nullsteuerbelege sind ausdrücklich abgewiesen. Nur nachvollziehbare Cent-FX-Rundung wird innerhalb der bereits originalgeprüften GROSS_VALUE-Toleranz akzeptiert.

Consors: Kauf07, Dividende18 und Dividende28 sind zusätzlich originalverglichen. Bei Thesaurierung wird ausschließlich die ausdrücklich ausgezahlte Steuerliquidität als Basis der Kontogutschrift verwendet. Der wiederangelegte Gesamtertrag bleibt Information. Kauf28 erzeugt im Original keine Buchung; Kauf29 enthält einen um 1000 EUR widersprüchlichen Kurswert; Verkauf14 zeigt eine Bankbelastung, aber das Original liefert eine positive Verkaufsbuchung. Diese drei Fälle sowie der Dividendenstorno bleiben abgewiesen.

Postbank: Alle 32 Original-Textfixtures bleiben inventarisiert: 27 finanzielle Matches, ein steuerfreier Skip und vier geschützte Lücken. Käufe/atomare Handelsblöcke, zwei EUR-/USD-Kupons und drei Erträge mit genau zwei 50-Prozent-Steueranteilen sind belegt. Kupons verwenden Gutschrift-Valuta und durch 100 geteilte Nominale; Kontosteuer und FX-Brutto bleiben getrennt. Andere Halteraufteilungen/Steuerarten bleiben offen.

Vorabpauschale01 erzeugt eine TAXES-Kontobuchung mit Wertpapierbezug, ohne zusätzliche TAX-Units. Die Summe aus KapSt und Soli muss zur Belastung und Zahlungsbestätigung passen. Eine positive Bemessungsgrundlage ohne Belastungszeile wird nicht als Zahlung übernommen. Vorabpauschale02 erzeugt ausdrücklich keine Buchung oder neue Wertpapieranlage: optionales `skippedItems` und Warnung kennzeichnen den Original-Skip. Seine Felder stammen aus einem separat ausgelesenen Original-SkippedItem. Dateiherkunft und Ausschluss sind im Batch geprüft; der Fall zählt nicht als finanzieller Match.

Depotauszug02 unterstützt ausschließlich die drei belegten modernen SEPA-Bewegungen auf Seite 1 von 8. Buchungstag und explizite Jahreszeilen müssen zum eindeutigen Konto-/Periodenkopf passen; unbekannte Geldzeilen, Jahreswechsel und gemischte Dokumente blockieren die gesamte Vorschau. Sichtbarer Fragmenthinweis statt vollständiger Saldoabstimmung. Depotauszug01 bleibt geschützt, weil das Original dort Wertpapierlastschriften und Ertragszeilen auslässt. Ebenfalls geschützt: Kauf05 mit ungeklärter 0,27-EUR-Differenz, Dividende04 mit ungeklärter Brutto-/anrechenbarer Quellensteuerzuordnung und DividendeStorno01. Der ursprüngliche 522/562-Korpus und alle 547 zuletzt akzeptierten finanziellen Fälle bleiben erhalten. Vergleiche neu angelegter Wertpapiere belegen keine allgemeine Währungsüberschreibung vorhandener Wertpapiere.

Flatex/FinTechGroupBank: Registry-Klasse `FinTechGroupBankPDFExtractor`, getrennt von `DegiroPDFExtractor`. Eindeutige Bankabsender und Dokumenttitel sind erforderlich. 39 von 147 Fällen belegen EUR-Einzelkäufe/-verkäufe, positive EUR-Erträge, EUR-Nominalzins (Nominale/100) und die unten beschriebene USD/EUR-Teilmenge. Gebühren-/Steuersummen stammen aus den ausgewiesenen Hauptzeilen; Unterzeilen werden nicht doppelt gezählt. Originale Null-FEE/TAX-Units bleiben erhalten. Dividendendatum und Ex-Datum bleiben getrennt. 56 Grenz-/Metadaten-/Rundungsprüfungen sichern unter anderem Zeichenrichtung, Geldabgleich, unbekannte Geldzeilen, doppelte Positionen, Währungskonflikte und Batch-Ausschluss.

Weitere FX-Varianten, Storno, Steuererstattung, negative Nettoverkäufe/-erträge, Thesaurierung, Sammel-/Konto-/Kryptobelege und Kapitalmaßnahmen sind hier noch ausdrücklich gesperrt. Original-Skips werden nicht als finanzielle Unterstützung gezählt und sind in der neuen Familie noch nicht nativ freigeschaltet. Selbst originalseitig erfolgreiche Belege bleiben bei widersprüchlichen gedruckten Summen abgewiesen; `biwAGKauf01` enthält 0,16 EUR ungeklärte Differenz. Der vollständige Originalkorpus und die fallweisen Ablehnungsgründe stehen in `reference/fintechgroupbank-corpus.pp-0.90.0.json` und `reference/native-fintechgroupbank.comparison.json`.

Der neue Flatex-FX-Nachweis `native-fintechgroupbank-fx.comparison.json` ergänzt acht positive USD-Dividenden/Fondsausschüttungen mit EUR-Gutschrift und einen USD-Stückverkauf mit EUR-Erlös. Der gespeicherte Kehrkurs verwendet zehn Nachkommastellen/HALF_DOWN; Beträge werden über den ursprünglichen Belegkurs mit MC10/HALF_UP und anschließender Cent-Rundung umgerechnet. Drei synthetische Originalfälle prüfen diese Trennung. Die vorhandene Security muss zur gedruckten Währung passen; EUR-/GBP-Bestandsumdeutungen bleiben trotz separat aufgezeichneter Originalergebnisse geschützt. Eine vom Original ausgelassene Nullgebührenzeile wird sichtbar erklärt, ihr nichtnulliges Gegenbeispiel atomar abgewiesen. Alle 147 Varianten bleiben inventarisiert; 108 sind weiterhin geschützt.

## Explizite CSV-Währungs- und Kostenmodi

`native-csv-explicit.comparison.json` erweitert den historischen USD-Kaufnachweis: **388 gezielte native CSV-Prüfungen**, **331 neue tatsächliche Original-Extractor-Fälle**, davon **298 finanzielle Matches** und **33 bewusst abgewiesene Originalmodi**. Zwanzig Matches enthalten sichtbare Warnungen über vom Original ausgelassene befüllte Felder. Alle 298 Matches überstehen den nativen XML-Rundlauf. Die Matrix enthält die 184 original registrierten Währungscodes und zehn ausgewählte Währungspfade für vier Depottypen mit neuen/vorhandenen Wertpapieren; daraus folgt keine Prüfung sämtlicher Währungspaar-Kombinationen.

Die unveränderten Mapping-Schlüssel lauten `gross`→Bruttobetrag, `currencyGross`→Bruttowährung und `exchangeRate`→Wechselkurs; „Währung Bruttobetrag“ bleibt Originalheader-Alias. Alle drei Felder sind gemeinsam ausgefüllt oder leer. Bekannte befüllte, aber wegzugeordnete FX-Spalten werden abgewiesen. Kursrichtung: Fremdwährungsbrutto × Kurs = Buchungsbrutto. BUY/DELIVERY_INBOUND addieren Gebühren/Steuern zum Brutto; SELL/DELIVERY_OUTBOUND und Dividenden ziehen diese ab. BUY/SELL erzeugen ein Paar mit anteils-/einheitenloser Kontoseite. Ein-/Auslieferungen erzeugen nur eine Depotbuchung und benötigen kein Konto. Gebühren-/Steuerwerte liegen in Buchungswährung. Gleichwährungsige vollständige Felder sind nur bei Kurs 1 und stimmigen Beträgen zulässig, ohne GROSS_VALUE-Einheit.

Kontocashflows folgen gesonderten Originalregeln: Dividenden übernehmen TAX/FEE/GROSS in dieser Reihenfolge, Zinsen nur TAX; andere Kontotypen lassen befüllte Gebühren-/Steuerspalten originalgetreu mit sichtbarer Warnung aus. Kontofremdwährungsfälle sind für Dividenden/Steuern/Gebühren und deren Erstattungen mit bereits vorhandenem passenden Wertpapier begrenzt geprüft. Das Original legt andernfalls teils ein Wertpapier in Buchungswährung trotz Fremdwährungsbrutto an; dieser Konflikt bleibt geschützt. Bei Buchungen ohne originale Wertpapierverknüpfung werden Kennungen sichtbar ausgelassen und keine verwaisten Stammdaten angelegt.

Original-Math.round auf dem Double-Centprodukt ist geprüft; kein fehlender Kurs wird abgeleitet und kein widersprüchliches Brutto umgeschrieben. Centbeträge, Brutto >0 bis 10¹⁰, Netto ≥0 bis 10¹⁰ sowie positive Kurse 0,000001…1.000.000 mit höchstens zwölf Nachkommastellen begrenzen den Vertrag. Unbekannte/kleingeschriebene Währungscodes werden statt stiller Original-Basiswährungsersetzung abgewiesen. Übertragsgegenziele, rate-only/implizite Modi und allgemeine Importparität bleiben offen.

Jede Zeile wird auf einer Vorschaukopie vollständig geprüft; Fehler hinterlassen weder Wertpapier noch Buchung. Eine gemischte Vorschau behält Fehler und ist nicht übernehmbar. Fehlende/leere Notizen bleiben nil. Original-Goldens betreffen die Fachstufe mit expliziten Spaltenformaten, nicht Original-Dateitokenizer, GUI oder Importaktionen. Der echte AppModel-/SQLite-Nachweis ist separat. Kurs-CSV und der nicht verlustfreie Tabellenexport bleiben unverändert.

## N26-Kontobewegungen

Acht originale EUR-Auszüge/Aktivitätsbelege mit 20 Buchungen sind verglichen. Ein-/Auszahlungen und Zinsgutschriften mit Abgeltungssteuer/Solidaritätszuschlag werden übernommen. Notizen sind wie im Original leer. Abweichende Währungen, widersprüchliche oder fehlende Zinsübersichten und mehrdeutige Summen blockieren den Import. N26 als Gegenparteiname reicht nicht zur Institutserkennung. Kein Anspruch auf vollständige Saldoabstimmung oder beliebige neue Layouts. Herkunft/Lizenz: `reference/n26/PROVENANCE.json` und `LICENSE-PP.txt`.

## Explizite CSV-Überträge

27 Original-Extractor-/InsertAction-Fälle und 129 native Prüfungen ergänzen die 388 vorhandenen CSV-FX-Prüfungen. Zwei tatsächliche Konten oder Depots werden in der Oberfläche gewählt; gleiche Namen werden über IDs unterschieden. Befüllte Namen regulärer und Transferzeilen müssen zu diesen gewählten Objekten passen. Unbekannte, mehrdeutige oder wegzugeordnete Gegenzielfelder blockieren die gesamte Vorschau.

Kontoumbuchung OUT: Hauptkonto → Gegenkonto; IN: Gegenkonto → Hauptkonto. Betrag und Währung der CSV beziehen sich jeweils auf die Quelle. Unterschiedliche Kontowährungen verlangen den vollständigen expliziten Brutto-/Währungs-/Kursvertrag. Im Original still umgeschriebene widersprüchliche Ausgangsbeträge bleiben nativ gesperrt. Gleichwährungsige Nullbeträge ohne FX sind originalbelegt; Null-FX-Brutto bleibt geschützt.

Depotüberträge verwenden für IN und OUT entsprechend dem Original Hauptdepot → Gegenziel; bei IN erscheint ein erklärender Hinweis. Sie benötigen kein Konto. Vorhandene Wertpapierwährungen bleiben erhalten. Ungenutzte Zusatzfelder werden sichtbar erklärt; ungültige vorhandene Zahlen werden nicht still verworfen. Beliebige Gegenkonten pro Zeile und implizite FX-Ableitungen bleiben offen.

## Deutsche Bank

Alle 50 öffentlichen Originalfixtures sind inventarisiert: 36 finanzielle Matches, fünf reine Skip-Belege, neun geschützte Gegenbeispiele. Belegt sind Einzelkäufe/-verkäufe, ausgewählte Nominal- und aggregierte Teilausführungen, EUR/USD/CAD-Erträge, belastete bzw. steuerfreie Vorabpauschale und Kontoauszüge mit separatem Gebührenabschluss. 170 Originalbuchungen und 14 Original-SkippedItems sind feldweise verglichen; 41 akzeptierte Dokumente überstehen XML-Import/-Export.

Dividende02/03, Kauf08/09/10, Kupon01, Sparplan01/02 und Verkauf01 bleiben wegen dokumentierter Original-/Belegwidersprüche oder ungeklärter Kosten-/FX-Zuordnung gesperrt. Kontosalden werden nicht abgeglichen, da öffentliche Beispiele anonymisierte Salden enthalten. Gemischte Bankabsender, reine Gegenparteinennungen, unbekannte Geldzeilen und widersprüchliche Währungen sperren atomar. Herkunft/Lizenz und Vergleich stehen unter `reference/deutschebank/` sowie `native-deutschebank.comparison.json`.

## Trade Republic: vollständiges Inventar, begrenzte Unterstützung

Von 248 inventarisierten Originalbelegen sind 188 finanzielle Belege mit 244 Originalbuchungen exakt verglichen. Dazu kommen fünf Dokumente mit Originalhinweisen ohne Buchung. Die zweite Runde ergänzt 69 finanzielle Layouts, darunter belegte ältere und moderne Kontoauszüge, Kryptoabrechnungen, weitere internationale Handelsbelege, Überweisungs- und Kartenbelege sowie ausgewählte Ausbuchungs-, Tilgungs- und Ausschüttungsfälle. Alle 119 zuvor akzeptierten Belege sind weiterhin im Vergleich enthalten.

55 Belege bleiben im rein additiven PDF-Import gesperrt. 47 scheitern bereits im Original, vier benötigen eine Originalzuordnung und vier widersprechen dem Beleg oder Original. Zu den Widersprüchen zählen Dividende12/19/25 und der englische AccountStatementSummary01, bei dem die als Abbuchung ausgegebene Zeile einen steigenden Saldo zeigt. Werte, Status und Gründe stehen je Datei in `reference/traderepublic-complete/inventory.json`.

Der Vergleich umfasst die Reihenfolge aller Gebühren-, Steuer- und FX-Units, explizite Nullen, Kennungen, Notizen, Ex-Daten und Kauf-/Verkaufsgegenbuchungen. Fehler sperren die ganze Datei. Wertpapierzeilen in Kontoauszügen benötigen ihre jeweilige Abrechnung. Der Vergleich belegt die abgegrenzten Textlayouts und keine allgemeine Kontoabstimmung oder Unterstützung beliebiger PDF-Layouts. Bereits gespeicherte Buchungen bleiben bei Parserkorrekturen bestehen. Für einen erneuten Import gilt die vorhandene Dublettenprüfung.

Stornos, Belegkorrekturen und Reklassifizierungen verweisen in der Vorschau auf die ursprüngliche Buchung und den Kontoauszug. Bei den belegten Widersprüchen nennt die Vorschau den konkreten Konflikt in Währung, Steuer oder Saldo. Der Beleg bleibt gesperrt. In einem Mehrdateiimport kann er ausdrücklich abgewählt werden. Über **TR-Dividendenkorrektur prüfen** lassen sich zwei Stornos und eine Reklassifizierung nach eindeutiger Zuordnung und Bestätigung an der vorhandenen Buchung anwenden. Der kombinierte Storno mit zusätzlicher Steuererstattung bleibt gesperrt.

## Wertpapierstammdaten-CSV

Neue Titel und begrenzte Änderungen bestehender Wertpapiere sind über eine eigene Vorschau erreichbar. Unterstützt sind ISIN/WKN/Ticker/Name, Währung neuer Titel, Notizen, historische Kurse sowie belegte Datum-/Kurslimitattribute. Bestehende Identität, Kursanbieter und andere Metadaten bleiben erhalten. Unbekannte Konverter, nicht zugeordnete gefüllte Spalten, veraltete Mapping-Keys und widersprüchliche Tageskurse bleiben gesperrt. Leere Zellen löschen nichts. UTF-8-Dateien bis 10 MB sind möglich. Datum, Kurs und unterstützte Attributformate müssen dem angezeigten Mapping entsprechen.

## Bestandslisten-CSV

Jede übernommene Zeile erzeugt einen Depotkauf mit passender Kontobelastung. Die ausgewählten Ziele gelten für die ganze Datei. Betrag, Wertpapier und Konto müssen in derselben Währung vorliegen. Die Vorschau markiert mögliche Doppelkäufe und lässt sie zunächst abgewählt. Der Abgleich mit vorhandenen Buchungen benötigt ein vollständiges Kaufpaar und denselben Zeitstempel. Fehlt das Datum in der CSV, gilt der jeweilige Einlesetag. Ein optionaler historischer Kurs gehört zum ausgewählten Kauf. Fehlerhafte Zeilen können in der Vorschau neben lesbaren Zeilen erscheinen und sperren die gesamte Übernahme. Projekt, Revision, vorhandene Wertpapiere und Ziele werden erneut geprüft. Vor dem atomaren SQLite-Schritt prüft Vermögen die XML-Darstellung der Änderungen. Ein Undo nimmt alle übernommenen Käufe und Kursänderungen gemeinsam zurück.
