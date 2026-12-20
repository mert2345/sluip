# Sluip – audit (16 dec 2026)

Bestanden: `index.html` (versie '13 dec 22:50'), `ios-app/native/*.swift`. Alleen gelezen, niets gewijzigd. Regelnummers verwijzen naar die bestanden.

## 1. Bugs en risico's

### Hoog

**H1. Van-de-route-lus vreet de TomTom-limiet op** – `index.html` r. 1222, 1372-1381
Na 3 metingen met `curLoc.d>60` volgt `recheck(true)`. Daar zit geen wachttijd tussen, er wordt niet gekeken naar `ttFrac()` en ook niet naar de gps-nauwkeurigheid (`pos.acc`). Scenario: je staat op een grote parkeerplaats of in een parkeergarage met slechte gps, of je komt uit een tunnel met verspringende posities. Dan haalt de app elke ±3-4 s `fetchAll` op. Met `cfg.side` (staat standaard aan) zijn dat 2 TomTom-aanvragen per keer, plus HERE/Google. 10 minuten zo = ±300-400 aanvragen. De begrenzing bij 95% (`checkEvery`) geldt hier niet.
Fix: forceer hoogstens eens per 20-30 s, sla over als `acc>50` of `speed<2`, en laat `side` weg bij een geforceerde herberekening.

**H2. Herberekening komt binnen nadat het doel al is gewisseld** – r. 1372-1389 tegenover `nextLeg` r. 1204 en `reroute` r. 1193
`recheck` vraagt routes naar de `dest` die gold toen hij begon. Komt het antwoord pas binnen nadat `nextLeg()` (tussenstop bereikt) of `reroute()` (tankstation toegevoegd) is uitgevoerd, dan zet hij `setActive(best)` (bij force/auto) of een banner "X min sneller" met een route naar het oude doel. Dat gebeurt vooral vlak bij een tussenstop: je rijdt het parkeerterrein op, dat geeft een force-recheck (zie H1), en kort daarna wordt de stop als bereikt gezien.
Fix: onthoud aan het begin `const d0=dest,a0=active` en gooi het resultaat weg als `dest!==d0`. Laat `reroute` wachten op `checking` of `checking` zelf zetten.

**H3. CarPlay-toestand wordt vanaf twee threads beschreven** – `SluipLivePlugin.swift` r. 42-198 en `CarState.swift`
De pluginmethoden (`route`, `marks`, `options`, `pos`, `update`, `places`) passen `CarState.shared` direct aan. Capacitor roept die aan op zijn eigen achtergrondwachtrij. Op de main-thread lezen `tick()` (30×/s), `update(state:)` en `refresh()` dezelfde arrays (`route`, `marks`, `options`). Gelijktijdig lezen en schrijven van Swift-arrays kan een crash geven, en dan midden in een rit. *Vermoeden over de exacte wachtrij, maar alleen `alert/list/note/results` springen nu wel naar main.*
Fix: zet in elke pluginmethode de toewijzingen in `DispatchQueue.main.async { … }`, net als bij `alert`.

**H4. CarPlay start de navigatiesessie bij elke controle opnieuw** – `index.html` r. 1288 + `CarPlaySceneDelegate.swift` r. 922-934
`carKey` hangt af van `active.created`. Bij elke recheck (elke 30-60 s) komt er een vers opgehaalde route via `setActive(cur)`, ook als het dezelfde weg is. JS stuurt dan opnieuw `route` (tot 900 punten) en `routeVersion` gaat omhoog. Daardoor roept `refresh()` `session.cancelTrip()` + `startNavigationSession` aan. Gevolg: het afslagpaneel en de rijstroken knipperen of resetten elke minuut, en het instrumentenpaneel of dashboard begint opnieuw.
Fix: maak de sleutel van de geometrie (lengte afgerond + begin- en eindpunt) in plaats van `created`, en werk in Swift bij een nieuwe route alleen de lijn bij zonder de sessie te herstarten.

### Middel

**M1. Aankomst wordt alleen herkend vlak bij het eindpunt van de route** – r. 1221
Aankomst vereist `left<40 && d<60`. Bij een bestemming op een terrein of parkeerplaats eindigt de TomTom-route op de dichtstbijzijnde weg. Parkeer je meer dan 60 m verderop, dan wordt aankomst nooit gezien. De navigatie loopt dan door, met elke minuut rechecks of de lus uit H1, en na een tussenstop gaat de route niet verder. Er is ook geen time-out bij stilstand.
Fix: zie aankomst ook als `dist(pos, bestemming)<150` en de snelheid ±0 is, of na 3 min stilstand met `left<300`.

**M2. Spraakaanwijzing valt weg bij rotondes achter elkaar** – r. 711
`say()` slaat een tekst over die gelijk is aan de vorige binnen 90 s. Scenario: een N-weg met rotondes om de 500 m geeft twee keer "Neem op de rotonde de tweede afslag naar N206". De tweede wordt niet uitgesproken.
Fix: laat de dubbelcontrole afhangen van `x.id + lvl` in plaats van de tekst, of verkort hem tot ±5 s.

**M3. HERE/Google negeren "zonder tol/snelweg" uit de AI-invoer** – r. 415-436, 440-446
`fetchHere` en `fetchGoogle` kijken alleen naar `cfg.av*` en niet naar `tripAvoid` of `tripType`. Zeg je "naar Wenen zonder tolwegen" en zijn er extra sleutels ingesteld, dan kan een HERE- of Google-route met tol als snelste bovenaan komen, en ook later bij een recheck.
Fix: geef `tripAvoid` mee aan de `avoid`-parameters van HERE (`tollRoad`, `controlledAccessHighway`) en Google (`routeModifiers`).

**M4. `learn` groeit onbeperkt en kan de opslag volschrijven** – r. 341-352
Er wordt nooit opgeschoond. Elke cel (±110 m) × 4 richtingen × 72 tijdvakken krijgt een eigen sleutel. Een lange reis (NL→Turkije ±3.000 km) levert al tienduizenden sleutels op (±1-2 MB JSON). Safari staat ±5 MB toe voor de hele site. `store.set` slikt fouten in, dus als de opslag vol is, worden ook `sluip.cfg`, `sluip.tt` (de limietteller!) en `sluip.rep` stil niet meer opgeslagen. Daarnaast wordt elke 30 s de hele grote JSON opnieuw gemaakt (r. 1407).
Fix: begrens op bijv. 40k sleutels (verwijder die met `e[0]===1` als eerste) en toon een toast als `store.set` false teruggeeft.

**M5. Een stop voor tanken of pauze wordt aangezien als fout in de bron** – r. 1209, 1347, 452
`learnBias(startTimes, actual)` neemt de werkelijke tijd inclusief pauzes, en (na `bYes` of automatisch wisselen, r. 1386/1393) de oude `startTimes`. Na een tankstop via `nextLeg` telt de pauze mee in het volgende deel. Elke pauze trekt `srcBias` 20% richting ×1,6. Alle voorspellingen worden daardoor systematisch te pessimistisch.
Fix: tel stilstand van meer dan 2 min niet mee (die zit al in `learnFix`) en sla `learnBias` over als er onderweg van route is gewisseld.

**M6. Wedloop bij dubbel kiezen van een bestemming** – r. 904-921
`compute()` heeft geen bewaking. Tik je snel na elkaar op twee bestemmingen (recent, CarPlay-lijst), dan kan het tragere eerste antwoord als laatste binnenkomen. Je ziet dan routes naar A terwijl `dest`, de speld en de naam B zijn. `moreRoutes` en `previewAlerts` hebben wel een `dest!==d0`-controle, `compute` niet.
Fix: een volgnummer per aanroep, en een verouderd antwoord negeren.

**M7. Fallback-ladder bij een 400-fout kost tot 5-8 aanvragen** – r. 675-686
Elke 400 leidt tot een nieuwe aanvraag met minder `sectionType`. Een echte "NO_ROUTE_FOUND" (ook een 400, bijvoorbeeld een eiland met "vermijd veerboten") kost zo 5 aanvragen, met 5xx-pogingen erbovenop nog meer. Dit gebeurt per `fetchRoutes` en loopt parallel met de side-route.
Fix: lees de fouttekst en val alleen terug bij een melding over `sectionType`.

**M8. Live Activity start niet als de rit vanuit CarPlay begint met de iPhone op slot** – `SluipLivePlugin.swift` r. 146-155
iOS staat `Activity.request` alleen toe als de app op de voorgrond staat. Bij een start vanuit CarPlay met de telefoon in je zak faalt elke `update`, en dan is er geen vergrendelscherm of Dynamic Island voor die rit.
Fix: probeer opnieuw bij `appWillEnterForeground`. Het CarPlay-scherm zelf werkt wel.

**M9. Tunnels en gps-verlies** – r. 831-833, 858-868, 871-878
Zonder metingen wordt `navUpdate` niet aangeroepen. Afstand en ETA bevriezen, en het pijltje schuift hoogstens 2 s door (`guess`). Een afslag in de tunnel (bijv. A2 Maastricht/Koning Willem-Alexandertunnel) wordt gemist en `gpsChip` wordt tijdens navigatie verborgen, dus er is geen melding "gps kwijt". Na de tunnel kan een eerste slechte meting H1 starten.
Fix: gegist bestek langs de route (`pointAt(active, off + v·dt)`) tot er weer een meting is, plus de nauwkeurigheidsgrens uit H1.

**M10. Webview herladen tijdens CarPlay-rit laat CarPlay in "navigeren" hangen** (vermoeden) – `CarState.navigating` wordt alleen door `end` uitgezet
Herstart iOS het webproces op de achtergrond (bij geheugendruk), dan vergeet JS de rit en verstuurt het nooit `end`. CarPlay blijft dan het oude afslagpaneel tonen. Na herladen hervat de app de rit ook niet vanzelf (alleen de knop "Onderbroken rit").
Fix: stuur bij het opstarten altijd `SluipLive.end` als er niet genavigeerd wordt, of hervat `sluip.plan` automatisch als het minder dan 10 min oud is.

### Laag

- **L1** r. 541: het opschonen van `camStore` gaat via `Object.keys`. Numerieke sleutels staan oplopend in plaats van in volgorde van toevoegen, dus de *oudste OSM-id's* (vaak vaste flitsers) worden als eerste gewist. Flitsers die uit OSM verdwijnen blijven bovendien voor altijd staan. Fix: binnen de opgehaalde bbox eerst de oude flitsers wissen en dan opnieuw vullen.
- **L2** r. 1057: `dayClock` noemt elke dag die niet vandaag is "morgen". Een gepland vertrek van gisteren 23:30 staat om 00:15 als "morgen 23:30" op het beginscherm (r. 1011 laat het 1 uur staan).
- **L3** r. 1065/1077: Vertrektijd rekent alleen tot de eerste tussenstop, maar de herinnering zegt "naar [eindbestemming] · aankomst rond …", en die aankomsttijd klopt dan niet.
- **L4** r. 1428: de back-up bevat geen `favs`, `recents`, `sluip.rep` (ook geen flexflitsers die "voor altijd" blijven staan) en geen `srcBias`. Na een nieuwe installatie ben je die kwijt.
- **L5** r. 1434: bij een geïmporteerde back-up worden `trips` niet op getallen gecontroleerd, dus `t.a/t.p` kan "NaN min naast de voorspelling" tonen (r. 1416).
- **L6** r. 1012/982: `tripAvoid` en `tripType` worden niet in `sluip.plan` bewaard. "Verder" na een onderbroken rit vergeet dan "zonder tol".
- **L7** r. 1444-1445: `chkVer` laadt de pagina vanzelf opnieuw als je niet navigeert, dus ook midden in het kiezen van een route (bijv. na even naar WhatsApp). De gekozen route en tussenstops zijn dan weg.
- **L8** r. 1317-1318 en 1065: vertrektijd kost 7 aanvragen (telefoon) of 8 (CarPlay), na elkaar, met de volledige `sectionType`-set. `computeTravelTimeFor` en `sectionType` zijn hier overbodig.
- **L9** `CarPlaySceneDelegate.swift` r. 837-854: zoeken in CarPlay doet bij elke toets vanaf 3 tekens een TomTom-zoekaanvraag. Op de telefoon is er 350 ms vertraging (r. 898), in CarPlay niet.
- **L10** `CarPlaySceneDelegate.swift` r. 624-626 (vermoeden): `didUpdatePanGestureWithTranslation` geeft de totale verschuiving sinds het begin van het gebaar. `pan(by:)` telt die bij elke update opnieuw op, dus de kaart schiet steeds verder door.
- **L11** r. 1265/1288-1292 + Swift `places` r. 46: de TomTom-sleutel gaat naar CarPlay voor verkeerstegels. Die tegels tellen niet mee in `ttCount('t')`, dus de teller rekent te laag. De tegelteller (r. 726) telt omgekeerd ook tegels die uit de cache komen.
- **L12** r. 1284: `liveUpdate` slaat een wijziging binnen 2 s na de vorige over en stuurt die later niet alsnog. Sta je stil vlak na een afslagwissel, dan kunnen het afslagpaneel in CarPlay (`car.text/symbol` komen alleen via `update`) en de Live Activity de vorige afslag blijven tonen.
- **L13** r. 1154, 657: als de actieve route van HERE/Google komt, kan elke recheck (`setActive(cur)` met een vers opgehaalde HERE-route) opnieuw een TomTom-`tomtomGuide`-aanvraag starten, en tot die terug is zijn de rijstroken weg.
- **L14** r. 1086/1428: `URL.createObjectURL` wordt nooit vrijgegeven (klein lek).
- **L15** r. 648: het model `claude-haiku-5-5` staat vast in de code. Als dat model verdwijnt, valt de app stil terug op `parseSimple` (wordt wel opgevangen).

Onveilige invoer: geen XSS gevonden. Zoekresultaten, labels, stationsnamen en de AI-notitie gaan door `esc()` of `textContent`. De Swift→JS-brug laat alleen vaste opdrachtnamen toe en zet tekst om via JSON (`CarState.js`). Het overgebleven risico zijn de API-sleutels in `localStorage` en `'unsafe-inline'` in de CSP, en de app vermeldt dat zelf.

### Verbruik TomTom-limiet (2.500/dag) samengevat
Normaal gebruik: recheck = 2 aanvragen (hoofdroute + zijroute) per 60 s, of 3 per minuut in de spits. Dat is ±120-180 per uur, plus ±12 per uur voor incidenten. Een woon-werkrit van 2×45 min kost zo ±250-300 per dag, dus dat is prima. De echte lekken zijn **H1** (lus bij van de route raken), **M1** (navigatie die blijft doorlopen als je geparkeerd staat) en **M7** (de fallback-ladder). Snelle winst: geen zijroute bij recheck op een snelweg of boven 80 km/u, en geen recheck als de snelheid langer dan 3 min ±0 is.

## 2. Ontbrekende of halve functies (vergeleken met Waze / Google Maps / Apple Maps)

Legenda: **[half]** = deels in de code aangetroffen. Grootte S/M/L. "Gratis" = kan zonder betaalde API.

| Functie | Waarom nuttig in NL | Grootte | Gratis |
|---|---|---|---|
| **Tussenstop overslaan, volgorde optimaliseren** [half: tussenstops bestaan (`plan`), maar zijn tijdens de rit niet weg te halen; sla je er een over, dan stuurt de herberekening je terug] | Klussen of afleveradressen op één dag | S | Ja (TomTom `computeBestOrder`) |
| **Waarschuwing bij te hard rijden met geluid** [half: alleen een rood getal, r. 1235] | Flitspalen en trajectcontroles: overal in NL | S | Ja |
| **Actuele en dynamische maxima (matrixborden, 100 overdag / 130 's avonds, spitsstroken open/dicht)** | Uniek voor NL. De TomTom-limiet is statisch, matrixborden overrulen die | M/L | Ja (NDW open data: MSI/matrix, DRIPs) |
| **Gedeelde meldingen (Waze-kern)** [half: `addReport`/`myRep` staan alleen op het eigen toestel] | Flitsers en politie van vrienden of familie zien | M | Ja met de gratis laag van een backend (Supabase/Cloudflare KV) |
| **Live ETA delen via een link** [half: `shareEta` stuurt een vaste tekst] | Laten zien waar je bent zonder dat de ander moet vragen | M | Ja (dezelfde gratis backend) |
| **Gegist bestek in tunnels** (zie M9) | Coen-, Maas-, Beneluxtunnel, A2 Maastricht | M | Ja |
| **Parkeren bij de bestemming** (garages, P+R, "waar sta ik geparkeerd") | Grote ergernis in steden. Apple en Google hebben het, Sluip niet | S (eigen plek onthouden) / M (garages via OSM/Overpass) | Ja. Beschikbaarheid van plekken is wel betaald |
| **Laadpalen met beschikbaarheid, stekkertype en vermogen** [half: `fetchAlong` 'ev' alleen met naam en omrijtijd] | Hybride/EV: bezette palen vermijden | M | Deels (Open Charge Map gratis, live beschikbaarheid meestal betaald) |
| **Brandstofprijzen langs de route** [half: tankstations zonder prijs] | NL-prijsverschillen van 20+ cent per liter | M | Lastig: geen goede gratis NL-API |
| **Rittenregistratie voor zakelijke ritten** [half: `trips` bewaart tijd, maar geen km of adressen] | Kilometerregistratie voor de Belastingdienst (zzp/eenmanszaak) en export naar CSV | S/M | Ja |
| **Meer opgeslagen plaatsen** [half: alleen Thuis, Werk en 6 recente] | Vaste klanten, familie, sportschool | S | Ja |
| **Spraakbediening tijdens het rijden en Siri/CarPlay-spraak** [half: inspreken alleen in de webinvoer via `webkitSpeechRecognition`, niet in CarPlay] | Handsfree is verplicht (handheld-boete) | M (App Intents/SiriKit) | Ja |
| **CarPlay Dashboard/instrumentenpaneel** [half: alleen de Live Activity, geen `CPTemplateApplicationDashboardSceneDelegate`] | Volgende afslag naast de muziek | M | Ja |
| **Milieuzones en zero-emissiezones waarschuwen/vermijden** | Steeds meer NL-steden (ZE-zones bestelauto's sinds 2025), ook relevant voor een bedrijfsbus | S/M | Ja (statische lijst/GeoJSON) |
| **Gebied of weg vermijden** (bijv. "niet door Rotterdam-centrum") [half: alleen via AI-tussenpunten] | Bekende knelpunten links laten liggen | S | Ja (TomTom `avoidAreas`) |
| **Offline kaart en route** | Buitenland en Turkije-trip zonder roaming | L | Kaart deels (OpenFreeMap/PMTiles), routeren offline niet gratis |
| **Weer langs de route** | Gladheid en storm op lange ritten | S | Ja (Open-Meteo) |
| **Back-up/synchronisatie van alles** (favorieten, meldingen, bias) [half, zie L4] | Nieuwe telefoon | S | Ja |
| **Waarschuwing voor de staart van een file** [half: alleen incidenten met ≥120 s vertraging, r. 1240] | Kop-staartbotsingen op de A-wegen | S | Ja (TomTom flow is al binnen) |

Niet gecontroleerd met WebSearch. De vergelijking is gebaseerd op bekende functies van Waze, Google en Apple tot medio 2026.

## 3. Wat al goed is ingebouwd

- Een vakjesrooster (`rIndex`) maakt `locate` ook snel op routes van 2.500 km. Lange ritten worden lichter gecontroleerd (`checkEvery`).
- Zelflerende reistijd per cel × richting × tijdvak, gecombineerd met live TomTom en gewogen naar afstand (`predict`). Ritten waarbij je geparkeerd stond worden uitgefilterd.
- De limietteller met waarschuwingen bij 80/95% en een zuinige stand. Een 403 met "quota" wordt goed herkend.
- Routes van meerdere bronnen (TomTom/HERE/Google) worden samengevoegd via overlap. Begeleiding van HERE/Google wordt via TomTom aangevuld met rijstroken en limieten.
- Spits- en knelpuntlogica (`hotAhead`/`hotCheck`) met een lagere wisseldrempel vlak voor de laatste afslag.
- Trajectcontrole met gemiddelde snelheid. Flitsers uit OSM met reserve-cache en drie Overpass-servers.
- Rijstroken en limieten zijn optioneel opgebouwd, met terugval als TomTom een soort weigert.
- Veilige uitvoer: `esc()` overal waar HTML wordt gemaakt, en de JS-brug in Swift laat alleen vaste opdrachten toe.
- Het vloeiende pijltje (telefoon en CarPlay) loopt op de beeldklok van het autoscherm en blijft zo werken als de telefoon op slot zit.
- Vertrektijd met herinnering (native melding of .ics) en AI-invoer met een offline terugval (`parseSimple`, landen → doorgaande stad).
