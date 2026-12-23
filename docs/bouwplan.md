# Sluip — testronde met 1000 bestuurders en bouwplan

Dec 16, 2026 · @Mert

## Samenvatting

De webapp van Sluip houdt zich goed onder 1000 gesimuleerde bestuurders: geen enkele JavaScript-fout, geen kapotte tekst in beeld en bij elke storing een nette melding. De testronde vond twee echte fouten die ik zelf met het vloeiende pijltje heb geïntroduceerd (kaart niet te verschuiven tijdens de rit, pijltje uit het midden bij een niet-meedraaiende kaart); beide zijn opgelost en getest, maar nog niet geplaatst. De codecontrole vond vier ernstige punten, waarvan één je gratis TomTom-limiet kan opsouperen. Er ontbreken 19 functies ten opzichte van Waze en Google Maps; 10 daarvan zijn half gebouwd. Het bouwplan zet eerst de fouten recht en daarna de functies, in vijf fases.

CarPlay en de iPhone-app zelf zijn in deze ronde niet gereden, alleen nagelezen.

## Hoe getest

De 1000 bestuurders zijn geen echte mensen maar een testscript dat de webapp van Sluip in een browser doorloopt (versie '13 dec 22:50'). Elke bestuurder krijgt een eigen, herhaalbare mix van scherm, instellingen en handelingen.

| Wat varieerde | Waarden |
| --- | --- |
| Scherm | 375×667, 390×844, 430×932, tablet 820×1180, liggend 844×390, 1280×800 |
| Instellingen | spraak aan/uit, kaart licht/donker/automatisch, meedraaien aan/uit, 3D aan/uit, tol vermijden |
| Rit | start en bestemming rond 12 Nederlandse steden; 80% kort (binnen de stad), 20% tussen steden |
| Zoekopdrachten | adressen, winkels, tikfouten, 1 letter, 200 tekens, emoji, code-injectie |
| Handelingen (elk ±30% kans) | alternatieve route, tussenstop, tanken langs de route, melden, van de route afrijden, stoppen en hervatten, kaart verschuiven en terugcentreren, spraak uit, instellingen openen |
| Storingen (±30% van de bestuurders) | zoekfout 500, routefout 500, TomTom-limiet 403, lege route, trage server (2,5 s), geen zoekresultaten |

Na elke stap controleert het script: fouten in de console, NaN/undefined/null in beeld, tekst buiten het scherm, of het pijltje in beeld staat, of de app omrijdt na afwijken, en of aankomst wordt herkend.

Wat níet getest is:

- TomTom, HERE, Google, Overpass en Claude zijn nagebootst. Er is geen echte TomTom-aanvraag gedaan, dus je gratis limiet is niet aangesproken. Nagebootste routes zijn zigzaglijnen, geen echte wegen.
- CarPlay, de Live Activity en de iPhone-app zelf: die draaien alleen op iOS en zijn alleen via de codecontrole bekeken.
- Echte gps-ruis, tunnels, spraak en de AI-invoer.
- Het rijden gaat met sprongen van 150 m tot enkele kilometers per stap om 1000 ritten haalbaar te houden; meldingen over het pijltje bij grote sprongen zijn daarom met de hand nagelopen.

## Uitkomsten van de testronde

Alle 1000 bestuurders zijn doorgelopen zonder één JavaScript-fout, zonder NaN of ‘undefined’ in beeld en zonder tekst die buiten het scherm valt. Elke storing (server stuk, limiet op, geen route) gaf een nette melding. 695 bestuurders kwamen tot rijden, 637 kwamen aan; de rest stopte bewust eerder door een nagebootste storing of een zoekopdracht zonder resultaat.

| Bevinding | Hoe vaak | Echt of testscript? |
| --- | --- | --- |
| Kaart is tijdens de rit niet te verschuiven als ‘meedraaien’ aan staat: de kaart springt meteen terug, de terugcentreerknop verschijnt niet | 156 van de 239 bestuurders die het probeerden | **Echt.** Ontstaan door mijn vloeiende-pijltje-wijziging (build 1.0.52). Oplossing is gemaakt en getest, nog niet live |
| Pijltje (deels) buiten beeld bij een niet-meedraaiende kaart | 19 van 135 ritten | **Deels echt.** De rand van het routeoverzicht (320 px onder) bleef hangen en schoof het pijltje omlaag. Oplossing gemaakt en getest. De rest komt door de grote sprongen in de test |
| Zoeken naar ‘A4’ geeft niets | 47 van 47 | **Echt, klein.** Zoeken begint pas bij 3 tekens |
| Aankomst niet herkend na een tussenstop | 51 van 198 ritten met tussenstop | **Testscript.** Het script zag het einde van het eerste deel aan voor de eindbestemming; met de hand nagelopen |
| Niet omgereden na afwijken | 6 van 203 | **Testscript.** De nagebootste zigzagroute kruiste het afwijkpad |
| Knop niet aan te klikken | 14 | **Testscript.** Knop werd net opnieuw getekend |

TomTom-verbruik: gemiddeld 4,4 routeaanvragen per korte rit zonder afwijken, hoogstens 15. Afwijken van de route kostte in de test geen opvallend aantal extra aanvragen; het lek uit de codecontrole (H1) treedt pas op als je minutenlang naast de route staat, en dat is niet nagebootst.

**Tweede ronde na alle fases (16 december 2026):** 984 van de 1000 bestuurders liepen door (16 vielen weg door een herstart van de testomgeving). Nog steeds geen JavaScript-fouten en geen kapotte tekst in beeld. Kaart verschuiven met meedraaien mislukte nog bij 2 van de 237 (was 156 van 239). Eén nieuwe fout gevonden en opgelost: een foutmelding als je stopt op het moment dat een tussenstop bereikt wordt. Gemiddeld 4,3 TomTom-routeaanvragen per korte rit. De CarPlay-proef in de simulator toonde routekeuze, rit met rijstroken, melding, instellingen en bericht zonder crash.

**Derde ronde (23 december 2026), op de versie met de zelfstandige functies:** alle 1000 bestuurders zijn doorgelopen, nu op je eigen Windows-pc (8 tegelijk, met de videokaart). De bestuurders deden drie nieuwe dingen: rijden zonder bestemming met een flitser vooruit (320 bestuurders), een vaste rit laten voorstellen (313) en de app midden in de rit herladen (290). 970 hadden geen enkele bevinding. Geen JavaScript-fouten in de app zelf.

| Bevinding | Hoe vaak | Echt of testscript? |
| --- | --- | --- |
| Geluidsknop niet aan te tikken op het kleinste scherm (375 breed) met een tussenstop: het onderpaneel werd hoger en viel over de knop | 5 | **Echt**, zat ook al in de versie van 19 dec. Opgelost: de knoppen volgen nu de hoogte van het paneel. Alle 5 opnieuw gereden: goed |
| Zoeken naar een tussenstop gaf niets | 11 | **Testscript.** Bij deze bestuurders was de zoekdienst expres stukgemaakt |
| Op de bestemming, maar de navigatie loopt door | 6 | **Testscript.** Bij een trage server zag het script het einde van het eerste deel aan voor de eindbestemming; één keer waren tussenstop en bestemming dezelfde plek en verzon de nagebootste route een omweg |
| Niet omgereden na afwijken | 4 | **Testscript.** Het afwijkpad liep toevallig over de nagebootste route (gemeten: 6 m van de route) |
| Rit niet hervat na stoppen | 3 | **Testscript.** Bij een trage server klikte het script te vroeg |
| Geheugen van het testscript vol | 1 | **Testscript.** Opgelost (kaartvoorraad begrensd) |

Na het herstel zijn de 30 bestuurders met een bevinding opnieuw gereden (29 goed, 1 te vroege klik van het script bij een trage server, daarna aangepast en goed) en 120 nieuwe bestuurders (117 goed). Bij die 3 liep de testbrowser zelf vast; bij 8 herhalingen van dezelfde bestuurder, ook op de oude versie, gebeurde dat niet meer. De oorzaak is niet bewezen; het lijkt de testbrowser onder drukte. De volledige 1000 zijn na het herstel niet nog eens gereden.

Tijdens het bouwen zijn nog twee oudere fouten gevonden en hersteld: de kaart was zonder ‘meedraaien’ tijdens de rit soms niet te verschuiven, en in de kilometerregistratie stond bij ‘van’ de bestemming zelf.

Niet getest in deze ronde: CarPlay en de iPhone-app (alleen de webapp), echte TomTom-antwoorden, en rijden in een echte auto.

## Fouten uit de codecontrole

Naast de testronde is de hele code (webapp en CarPlay) regel voor regel nagelezen. Vier fouten zijn ernstig; drie daarvan zijn in de code nagekeken, de vierde (H3) is een sterk vermoeden.

| # | Fout | Wat er misgaat | Ernst | Nagekeken |
| --- | --- | --- | --- | --- |
| H1 | Herberekenen buiten de route zonder rem | Sta je >60 m naast de route (parkeerplaats, slechte gps na een tunnel), dan vraagt Sluip elke ±3 s een nieuwe route: 2 TomTom-aanvragen per keer, honderden in 10 minuten. Telt niet mee in de zuinige stand. | Hoog | Ja |
| H2 | Route naar het oude doel | Komt een controle binnen ná het bereiken van een tussenstop of het toevoegen van een tankstation, dan kan de route weer naar het vorige doel gaan. | Hoog | Vermoeden, logica klopt |
| H3 | CarPlay-gegevens vanaf twee threads | De brug van de telefoon schrijft routes, meldingen en positie op een achtergrondthread terwijl CarPlay ze 30× per seconde leest. Kan een crash midden in een rit geven. | Hoog | Vermoeden |
| H4 | CarPlay herstart elke controle | Elke 30–60 s krijgt CarPlay een ‘nieuwe’ route, ook als de weg gelijk is. Het afslagpaneel en de rijstroken knipperen of beginnen opnieuw. | Hoog | Ja |
| M1 | Aankomst alleen binnen 40 m van het routeeinde | Parkeer je verderop (terrein, garage), dan loopt de navigatie door en blijft hij aanvragen doen. | Middel | Ja |
| M2 | Tweede rotonde zonder spraak | Gelijke aanwijzing binnen 90 s wordt niet uitgesproken. | Middel | Nee |
| M4 | Geleerde reistijden groeien onbeperkt | Na lange ritten (bijv. naar Turkije) kan de opslag vollopen; daarna wordt ook de TomTom-teller niet meer bewaard. | Middel | Nee |
| M5 | Pauzes maken voorspellingen te somber | Een tank- of plaspauze wordt geleerd als ‘de bron zat ernaast’. | Middel | Nee |
| M6 | Snel twee bestemmingen kiezen | Het tragere antwoord kan als laatste binnenkomen: je ziet routes naar A terwijl B gekozen is. | Middel | Nee |
| M7 | Tot 5–8 aanvragen bij één fout | Een ‘geen route mogelijk’ wordt steeds opnieuw geprobeerd met minder gegevens. | Middel | Nee |
| M8 | Live Activity start niet vanuit CarPlay met telefoon op slot | iOS staat dat alleen op de voorgrond toe. | Middel | Nee |
| M9 | Tunnels | Afstand en aankomsttijd bevriezen, geen melding ‘gps kwijt’, afslag in de tunnel wordt gemist. | Middel | Nee |
| M10 | CarPlay blijft ‘navigeren’ na herladen | Als iOS de webweergave herstart, krijgt CarPlay nooit ‘rit gestopt’. | Middel | Vermoeden |

Daarnaast zijn er 15 kleinere punten (o.a. ‘morgen’ bij een vertrektijd van gisteren, back-up zonder favorieten, zoeken in CarPlay bij elke toetsaanslag). Geen gaten voor het injecteren van code gevonden: alle tekst gaat veilig het scherm op.

## Ontbrekende functies

Vergeleken met Waze, Google Maps en Apple Maps (stand medio 2026, uit eigen kennis, niet online nagezocht) ontbreken 19 functies; 10 daarvan zijn half gebouwd. Alles hieronder kan gratis blijven, behalve waar dat staat.

| Functie | Nu in Sluip | Nut voor jou | Grootte | Gratis |
| --- | --- | --- | --- | --- |
| Snelheidswaarschuwing met geluid | Alleen een rood getal | Flitsers en trajectcontroles | S | Ja |
| Tussenstop overslaan of volgorde optimaliseren | Tijdens de rit niet aan te passen | Klusdagen met meerdere adressen | S | Ja (TomTom) |
| Meer opgeslagen plekken | Alleen Thuis, Werk en 6 recente | Vaste klanten, familie, sportschool | S | Ja |
| Waarschuwing staart van de file | Alleen bij incidenten van 2+ min | Kop-staartbotsingen op de A-wegen | S | Ja |
| Gebied of weg vermijden | Alleen via de AI-invoer | Bekende knelpunten links laten liggen | S | Ja (TomTom) |
| Weer langs de route | Geen | Gladheid, storm op lange ritten | S | Ja (Open-Meteo) |
| Volledige back-up | Zonder favorieten en eigen meldingen | Nieuwe telefoon | S | Ja |
| Milieu- en zero-emissiezones | Geen | Steeds meer steden, ook voor een bus | S/M | Ja |
| Kilometerregistratie zakelijk | Bewaart alleen tijden | Rittenadministratie voor je eenmanszaak, export naar CSV | S/M | Ja |
| Parkeren bij de bestemming | Geen | Garages, P+R, ‘waar sta ik geparkeerd’ | S/M | Ja, behalve vrije plekken |
| Gegist bestek in tunnels | Pijltje stopt na 2 s | Coen-, Maas-, Beneluxtunnel | M | Ja |
| Matrixborden en dynamische maxima | Vaste limiet van TomTom | 100/130, spitsstroken open of dicht | M/L | Ja (NDW open data) |
| Meldingen delen met anderen | Alleen op je eigen telefoon | De kern van Waze | M | Ja (gratis database) |
| Live aankomsttijd delen via link | Vaste tekst | Laten zien waar je bent | M | Ja (zelfde database) |
| Laadpalen met stekker en beschikbaarheid | Alleen naam en omrijtijd | Je hybride laden | M | Deels |
| Brandstofprijzen | Stations zonder prijs | 20+ cent per liter verschil | M | Lastig |
| Spraakbediening en Siri in de auto | Inspreken alleen op de telefoon | Handsfree is verplicht | M | Ja |
| CarPlay-dashboard (afslag naast de muziek) | Geen | Afslag zien zonder Sluip open | M | Ja |
| Offline kaart en route | Geen | Buitenland zonder roaming | L | Kaart ja, route nee |

Uit de testronde kwam één kleine wens bij: wegnummers van 2 tekens (‘A4’, ‘N3’) zijn niet te zoeken, omdat zoeken pas bij 3 tekens begint.

## Bouwplan

Volgorde: eerst wat nu kapot is, dan wat je gratis limiet of een rit in gevaar brengt, dan pas nieuwe functies. Elke fase eindigt met een nieuwe TestFlight-build en een proefrit.

### Fase 0 — regressies herstellen (klaar om te plaatsen)

- [x] Kaart weer verschuifbaar tijdens de rit met meedraaien aan
- [x] Rand van het routeoverzicht weghalen bij niet-meedraaien, zodat het pijltje in het midden staat

Live sinds 16 december 2026 (webversie ’16 dec 09:35’).

### Fase 1 — gratis limiet en stabiliteit

- [x] H1: herberekenen buiten de route hoogstens elke 30 s, niet bij slechte gps of stilstand, zonder zijroute
- [x] M1: aankomst ook herkennen binnen 150 m van de bestemming, of na 3 min stilstand vlak bij het einde
- [x] M7: bij ‘geen route mogelijk’ niet 5–8 keer opnieuw proberen
- [x] H4: CarPlay start de rit alleen opnieuw bij een andere bestemming
- [x] H3: CarPlay-gegevens alleen op de hoofdthread aanpassen
- [x] H2 en M6: antwoorden voor een oud doel of een oude zoekopdracht weggooien

### Fase 2 — betrouwbaar onderweg

- [x] M9: gegist bestek in tunnels (tot 90 s) en een melding ‘geen gps-signaal’
- [x] M2: tweede rotonde ook uitspreken
- [x] M10 en M8: CarPlay valt terug naar de vrije kaart na herladen; Live Activity probeert opnieuw zodra de telefoon open gaat
- [x] M4 en M5: geleerde tijden begrensd op 40.000 metingen; pauzes en routewissels tellen niet mee bij het leren
- [x] Zoeken vanaf 2 tekens, zodat ‘A4’ werkt
- [x] Extra: CarPlay-kaart schoot door bij verschuiven; zoeken in CarPlay wacht 0,35 s na het typen

### Fase 3 — kleine nieuwe functies (S, gratis)

- [x] Piep bij te hard rijden (na 2 s, hoogstens eens per 30 s; uit te zetten bij Instellingen)
- [x] Tussenstops overslaan (meer-menu) en de volgorde laten optimaliseren (routekeuze en meer-menu)
- [x] Plekken bewaren (‘Bewaren’ in de routekeuze, lijst ‘Opgeslagen’ op het startscherm)
- [x] Staart van de file: op de snelweg ook korte files melden, al op 2 km
- [x] Gebied vermijden: vinger op de kaart, hoogstens 10 gebieden, wissen bij Instellingen
- [x] Volledige back-up (favorieten, recente plekken, meldingen, bijsturing, kilometers, vermeden gebieden)
- [x] Milieuzones in de buurt van de route (benadering via de omtrek van de zone)
- [x] Kilometerregistratie: elke rit met datum, van, naar en km; export naar CSV bij Instellingen
- [x] Parkeerplek wordt onthouden bij aankomst; parkeerplaatsen en garages bij de bestemming via het meer-menu
- [x] Weer langs de route in de routekeuze (regen, temperatuur, gladheid, windstoten)

### Fase 4 — grotere functies (M)

- [ ] Matrixborden en dynamische maxima uit NDW open data — niet gebouwd: NDW levert grote bestanden zonder toegang vanuit een browser; daarvoor is een eigen server nodig
- [ ] Meldingen delen en live aankomsttijd delen — niet gebouwd: vraagt een gratis database-account (bijv. Supabase) dat jij moet aanmaken
- [x] Laadpalen met stekker, vermogen en status via Open Charge Map (gratis sleutel invullen bij Instellingen; kapotte palen worden weggelaten)
- [ ] Spraakbediening en Siri in de auto — niet gebouwd: groot native werk (Siri-intenties), eerst de rest testen
- [x] CarPlay-dashboard: volgende afslag naast de muziek, met Thuis en Werk als snelknoppen

### Fase 4b — slim en zelfstandig (23 december 2026, getest, live sinds 23 december 23:18)

- [x] Bestemming raden: na 3 dezelfde ritten vanaf dezelfde plek en rond hetzelfde tijdstip stelt Sluip die plek voor, met de reistijd van nu
- [x] Rit vanzelf hervatten als de iPhone de app tijdens het rijden herstart
- [x] Bij 5 minuten winst of meer vanzelf wisselen na 15 seconden (uit te zetten); na ‘Negeren’ 10 minuten geen nieuw voorstel
- [x] Flitsers en eigen meldingen ook zonder bestemming
- [x] Pauzevoorstel na 2 uur rijden
- [x] TomTom-tegoed per dienst bewaakt; verkeerskleuren zuiniger (grotere tegels, bij 80% alleen tijdens de rit)
- [x] Vertrekadvies voor vaste ritten: advies op het startscherm en een melding in de iPhone-app 20 minuten voor de gewone vertrektijd
- [ ] Slim tanken — niet gebouwd: alleen gewenst met een koppeling met de My Cupra-app, en die is er niet officieel

### Fase 5 — alleen als het gratis kan

- [ ] Brandstofprijzen langs de route — niet gebouwd: geen gratis bron met actuele Nederlandse prijzen
- [ ] Offline kaart — niet gebouwd: kaart kan gratis, maar routes offline niet

Beantwoord op 19 december 2026: het gratis TomTom-tegoed geldt per maand en per dienst (routes 20.000, zoeken 2.500, verkeersmeldingen 2.500, verkeerstegels 200.000).
