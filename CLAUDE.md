# Sluip — werkinstructies voor Claude Code

Sluip is Mert Akay's eigen navigatie-app (Waze-achtig, alleen voor eigen gebruik): snelste route inclusief tussenstraatjes, elke 30–60 s herchecken, zelf lerend. Draait als webapp op GitHub Pages en als iPhone-app (Capacitor-omhulsel) met CarPlay, via TestFlight (geen App Store).

**Taal:** antwoord en commitberichten altijd in het Nederlands. Mert is geen programmeur: leg uit in gewone woorden, zeg eerlijk wat wel en niet getest is.

## Opbouw

| Onderdeel | Waar | Opmerking |
| --- | --- | --- |
| Webapp | `index.html` (één bestand, ±150 kB) | KERN-script (logica, geen DOM) + SCHERM-script. Live op https://mert2345.github.io/sluip/ zodra `main` gepusht is |
| Versie | `const VER='…'` in `index.html` | Bij elke wijziging bijwerken (datum + tijd); de app ververst zichzelf als de versie op de site anders is |
| Kaartstijlen | `kaart-*.json` | Voor de native CarPlay-kaart (MapLibre Native) |
| iOS/CarPlay | `ios-app/native/*.swift` | `CarPlaySceneDelegate` (kaart, CPMapTemplate, navigatiesessie, rijstroken, snelheidsvakje), `CarState` (gedeelde toestand, alleen op main-thread schrijven), `SluipLivePlugin` (brug JS↔native, `Capacitor.nativePromise('SluipLive', …)`), `DashboardSceneDelegate` (CarPlay-dashboard), `SluipWidgets` (Live Activity) |
| Bouwstraat | `.github/workflows/ios.yml` | macOS-runner: `npx cap add ios`, `add_widget.rb`, python-patches op Info.plist/AppDelegate/SceneDelegate, archiveren, TestFlight-upload **alleen op `main`**. Op tak `carplay`: simulatorproef met CarPlay-venster, schermafbeeldingen als artifact `simulator`, logregels `SLUIPTEST` |
| Webtest CI | `.github/workflows/web.yml`, `tests/web/smoke.mjs` | |
| Simulatietest | `tests/sim/sim1000.py` | Gesimuleerde bestuurders met nagebootste TomTom/Overpass (kost géén TomTom-tegoed). `python sim1000.py <start> <aantal> uit.jsonl`, daarna `python samenvatting.py uit*.jsonl`. Playwright + Chromium nodig: staat in `.venv` (niet in git; opnieuw maken met `py -m venv .venv`, `pip install playwright`, `playwright install chromium`) |
| Functietests | `tests/sim/functies_fase3.py`, `tests/sim/laadpalen.py`, `tests/sim/functies_slim.py` | Losse controles van de functies uit fase 3/4 en van de zelfstandige functies van 23 dec |
| Rijdende test wegbeeld | `tests/sim/wegbeeld.py` | `python wegbeeld.py snelweg` (of `knooppunt`, `stad`, `wissel`, `storing`, `laden` = slecht bereik en nieuwe route, `auto` = doorsturen naar CarPlay) `[map voor foto's]`; echte wegen in `weg-*.json` (OpenStreetMap, ODbL). `KAART=dark` voor nacht, `TRAAG=4` bootst een tragere telefoon na (alleen los draaien) |
| Bouwplan | `docs/bouwplan.md` | Testronde (1000 bestuurders) + fases 0–5, afgevinkt tot 16 dec 2026 |
| Codecontrole | `docs/codecontrole-dec-2026.md` | Bevindingen H1–H4, M1–M10 en ontbrekende functies |

## Werkwijze

- **Webwijziging:** `index.html` aanpassen → scripts controleren (`node -e` met `new Function` per `<script>`) → `tests/sim/sim1000.py` op een paar bestuurders → `VER` bijwerken → push naar `main`. Geen nieuwe TestFlight-build nodig.
- **Native wijziging:** op tak `carplay` (bijwerken met `main`), pushen → simulatorproef bekijken (artifact `simulator`, `car*.png`) → bij succes `carplay` samenvoegen met `main` → TestFlight-build (buildnummer staat in de log als `MARKETING_VERSION=1.0.x`).
- Er kan niet lokaal voor iOS gecompileerd worden (Windows-pc, geen Mac); de simulatorproef in CI is de controle.
- **1000 bestuurders draaien op deze pc:** 8 processen van 125 tegelijk, mét de videokaart: `SLUIP_CHROMIUM="--use-angle=d3d11 --enable-gpu --ignore-gpu-blocklist"` (±35 min, pc blijft bruikbaar). Geen korte `timeout` om `sim1000.py` zetten: afkappen staat in de uitslag als "Page crashed". Zonder videokaart of met 16 tegelijk loopt de pc vast (100% processor, geheugen vol). `PYTHONUTF8=1` zetten. Test een kopie van `index.html` (`SLUIP_APP=file:///…`), zodat je intussen kunt doorwerken.
- **CLAUDE.md bijhouden:** na elke wijziging of nieuwe afspraak dit bestand meteen bijwerken (vooral "Stand", "Vaste afspraken" en de versie) en meecommitten.

## Vaste afspraken met Mert

- **Gratis blijven.** TomTom-tegoed is **per maand en per dienst** (gecontroleerd in MyTomTom op 19 dec 2026): routes 20.000, zoeken 2.500, verkeersmeldingen 2.500, verkeerstegels 200.000. De teller in de app (`TT_LIM`, `ttCount`, `ttFrac`) waarschuwt op 80% en 95%. Verbruik in dec: tegels ±36% in twee weken (krapst).
- Wachtwoorden, codes, `.p8`-sleutel en API-sleutels vult Mert zelf in (API-sleutels in de app bij Instellingen; Apple-sleutel als GitHub-secret). Nooit zelf invullen of in de code zetten.
- Geen onofficiële Waze/Flitsmeister-data.
- Ontwerpen eerst laten zien voordat er gebouwd wordt (Design-canvas "Cockpit"-stijl).
- Doorlopend akkoord (12 dec 2026, opnieuw bevestigd op 30 dec 2026) voor beveiligingsupdates: aparte tak, mag naar `main` als CI groen is; anders PR open laten en melden. De geplande cloudtaak "Sluip dagelijkse beveiligingscontrole" (elke dag rond 06:26) doet dit zelf. Raakt een update `ios-app/**`, dan krijgt Mert vanzelf een nieuwe TestFlight-build.
- Snelheidspiep is bewust verwijderd (19 dec 2026): niet terugzetten.
- Opdracht van 23 dec 2026: de app zo slim en zelfstandig mogelijk maken; nieuwe functies eerst als keuzelijst aan Mert tonen.

## Gegevens (geen geheimen)

- Repo: `mert2345/sluip`, takken `main` (live) en `carplay` (proef).
- Sinds 20 dec 2026 wordt er gewerkt in Claude Code op Mert's Windows-pc, map `C:\Users\mert\projects\sluip`. `gh` staat daar niet; pushen kan via `git` (inloggen bij GitHub doet Mert zelf).
- Apple: Team ID 92NKGHZ8MQ, app `nl.mertakay.sluip`, CarPlay-navigatierecht toegekend. Secrets in GitHub: `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_KEY_P8`, `ASC_ISSUER_ID`.
- TomTom-account: MyTomTom (my.tomtom.com) met Mert's Gmail; het oude developer-portal kent het account niet.

## Stand op 31 dec 2026

- Live webversie `31 dec 18:52
([^` (nieuw rijscherm; wegbeeld ook voor CarPlay, rijstroken eerder, strakkere lijn, laden hersteld), TestFlight-build van 31 dec avond met het nieuwe rijscherm (nummer: laatste geslaagde bouw op `main`), 1.0.92 (31 dec, eerste met het CarPlay-wegbeeld), daarvoor 1.0.81 (30 dec; 1.0.78 had nog oranje waarschuwingen; CarPlay en vergrendelscherm nog niet op een echt toestel bekeken; 1.0.75 van 30 dec was door de dagelijkse beveiligingscontrole, PR #8: alleen bouwgereedschap `tar` en `minimatch`, app zelf gelijk; 1.0.70 was die van 24 dec met logo B; 1.0.66 had de vertrekmelding; 1.0.65 kreeg geen bouwmachine en is afgebroken, 1.0.63 was die van 19 dec).
- Fases 0–3 klaar; fase 4: laadpalen (Open Charge Map, sleutel optioneel) en CarPlay-dashboard klaar.
- **Gebouwd op 23 dec, alleen webapp, live sinds 23 dec:**
  - Bestemming raden: na 3 dezelfde ritten vanaf dezelfde plek (±1 km), zelfde soort dag en ±90 min, stelt het startscherm (en de CarPlay-lijst) die plek voor met de reistijd van nu (`visits`, `addVisit`, `guessDest`, `guessTime`).
  - Rit vanzelf hervatten als iOS de app tijdens het rijden herlaadt (`sluip.nav`, `resumeNav`; hoogstens 10 min oud, hoogstens 3 keer).
  - Bij 5 min winst of meer vanzelf wisselen na 15 s, tenzij Mert op Negeren tikt (`cfg.big`, standaard aan, uit te zetten bij Instellingen). Na Negeren 10 min geen nieuw voorstel, tenzij de winst 5 min groeit.
  - Flitsers en eigen meldingen ook zonder bestemming (`freeDrive`, alleen OpenStreetMap, kost geen TomTom-tegoed).
  - Pauzevoorstel na 2 uur rijden.
  - TomTom-tegoed per dienst bewaakt (`ttFrac(k)`): volle kaarttegels leggen het zoeken naar snellere routes niet meer stil. Verkeerskleuren vanaf 80% alleen tijdens de rit, vanaf 95% uit; tegels van 512 px (ongeveer een kwart van het aantal aanvragen; of TomTom ze ook als één telt staat niet in hun documentatie).
  - Hersteld: geluidsknop viel op een smal scherm met tussenstop achter het onderpaneel (knoppen volgen nu de paneelhoogte, `--nb`); kaart verschuiven zonder meedraaien; 'van' in de kilometerregistratie was de bestemming zelf.
- **Vertrekadvies (23 dec, opdracht van Mert na het ontwerp in `docs/schermen/ontwerp-*.png`):**
  - Webapp: het kaartje van de geraden bestemming toont "Vertrek om … naar …", de reistijd van nu en hoeveel drukker dan normaal. "Normaal" is de mediaan van de eigen ritduur (`d` in `visits`, minstens 3 ritten met duur; ritten van vóór 23 dec hebben geen duur). `guessDest` geeft nu ook `dep`, `dur`, `wd`; `fixedTrips`, `hm`, `guessTime`.
  - iPhone-app: `depRemind()` geeft de vaste ritten door aan `SluipLive.remind`; die zet per weekdag een herhalende lokale melding klaar, 20 min voor de gewone vertrektijd (`cfg.advies`, standaard aan). De melding toont zelf geen file (iOS laat de app niet op de achtergrond rekenen). Oude builds kennen `remind` niet: de fout wordt genegeerd.
  - **Slim tanken is bewust niet gebouwd:** Mert wil het alleen met een koppeling met de My Cupra-app. Voor zover bekend bestaat daar geen officiële koppeling voor; de onofficiële vraagt zijn Cupra-wachtwoord en een eigen server.
- **Open: mail ITMS-90725 van App Store Connect na elke upload** (waarschuwing, upload slaagt): gebouwd met iOS 26.5 SDK, vanaf april 2027 eist Apple iOS 27 SDK (Xcode 27). `macos-latest` heeft alleen Xcode 26. Geprobeerd op 24 dec: `runs-on: xcode-27` (commit 6310d2f in de geschiedenis van `carplay`; die tak bouwt sinds 30 dec weer op `macos-latest`); twee keer geen bouwmachine gekregen (15 min wachtrij, afgebroken). `main` is niet aangepast. Opnieuw proberen, of wachten tot `macos-latest` Xcode 27 heeft. Let op: een build die 15 min in de wachtrij staat wordt afgebroken zonder iets te bouwen (ook 65 en 69); opnieuw starten helpt.
- **Wegbeeld met rijstroken (31 dec, opdracht van Mert naar voorbeeld van Apple Kaarten, ontwerp `docs/schermen/ontwerp-wegbeeld.png`):** `Weg*`/`weg*` in `index.html`, `cfg.weg` (standaard aan), ronde knop links tijdens de rit (`wegBtn`). Haalt per 3 km de wegen rond de route op bij Overpass (`wegFetch`, gratis), tekent ze op ware breedte (`wegBuild`: `lanes`, `placement`, `turn:lanes`, `shoulder`, `layer`) in één kaartbron `weg` (veertien losse bronnen was drie keer zo traag). Alleen viaducten die óver de route gaan komen omhoog. Advies per strook komt van TomTom, anders van de pijlen in OpenStreetMap. Het pijltje staat op de strook waar je hoort te rijden; gps kan de echte strook niet zien. Valt vanzelf terug op de gewone kaart als wegen ontbreken, je van de route af bent of de kaart verschuift. Verkeerskleuren staan in dit beeld uit. **Nog te doen:** proefrit op een echte iPhone en in de auto.
  - **CarPlay (31 dec, opdracht van Mert):** de webapp rekent de weg uit en stuurt hem met `SluipLive.weg` (`wegCar`) naar de auto, alleen als CarPlay is aangesloten (`pos` geeft `car` terug), ook met de telefoon op slot. Swift tekent hem (`drawWeg`, `showWeg`, `snap` in `CarMapViewController`). Vierde kaartknop wisselt tijdens de rit; "Kaart verschuiven" staat dan ook onder Meer. De iPhone-kaartbibliotheek kantelt hoogstens 60 graden, dus geen horizon zoals op de telefoon.
  - **Nieuw rijscherm (31 dec, keuze van Mert: brede lijn; voorbeelden `docs/schermen/ontwerp-rijscherm-*.png`):** de eigen weg (`m:1` in de wegvormen) is donker en alle andere wegen licht, 's nachts andersom (`WC`: `as`/`ax`); brede lijn met pijltjes (`wRG`, `wRC`, `wR`, `wRP`), pijltje rechtop, lage gebouwen, kleine rechte straatnamen, donker water. Knoppen tijdens de rit zijn groot met tekst eronder, snelheidsbord los boven de snelheid, regel "Volgende controle" weg (alleen nog de TomTom-waarschuwing). `wissel` in `wegbeeld.py` controleert de knoppen op 320, 375 en 430 px breed. CarPlay heeft dezelfde kleuren en lijn (`drawWeg`, `showWeg`); alleen de nachtstand is in de simulator bekeken.
  - **Lijn en stroken (31 dec, klachten van Mert):** de strook wordt voor de hele lijn in één keer gekozen, vooruitkijkend (`wegBuild`, 800 m op de snelweg), met rustige strookwissels vóór het voorsorteervak. Rijstroken in beeld 45 s vooraf (400 m tot 2 km, `laneNext`) en genoemd vanaf 1 km (`laneFor`), aangevuld met OpenStreetMap waar TomTom niets geeft (`laneSecs`). Meting op 8 plekken: grootste onechte knik van 7,9 naar 2,8 graden.
  - **Laden (31 dec):** bij elke routecontrole viel het wegbeeld kort weg; opgehaalde wegen worden nu onthouden (`wegSeen`). Mislukte kaarttegels en kaartstijl worden vanzelf opnieuw geprobeerd (`mapRetry`).
- **Google Maps (vraag van Mert, 31 dec): niet gebruiken voor wegen of rijstroken.** De voorwaarden verbieden overnemen in een eigen kaart en het is niet gratis. Alleen de bestaande routevergelijking met Mert's eigen Google-sleutel blijft.
- **CarPlay kaart verslepen (31 dec):** `didUpdatePanGestureWithTranslation` geeft stapjes, geen totaal. Sinds 16 dec trokken we stapjes van elkaar af, waardoor de kaart schokte of verkeerd ging. De simulatorproef kan een echte vingerbeweging niet nabootsen (`cliclick` komt niet aan); hij geeft de stapjes rechtstreeks aan de code en meet of de kaart meeschuift: goede kant op, geen sprong, 18,4 van elke 20 punten. In de auto nog te bevestigen.
- **Simulatorfoto's bekijken (31 dec):** `gh` ontbreekt en de ingebouwde browser kan niet opslaan; het artifact is wel te openen met `fetch` op de GitHub-pagina van de bouw (Mert is daar ingelogd). In de proef rijdt de gps over de A13 (`tests/sim/weg-auto.json`).
- **Hersteld op 31 dec:** wisselde de kaart tijdens de rit van dag naar nacht, dan verdween de route (`setStyle` zonder `diff:false` gaf geen `style.load`).
- **Kleur (30 dec, keuze van Mert):** hoofdkleur is fel turquoise `#2dd4bf` in plaats van oranje (voorbeelden in `docs/schermen/ontwerp-turquoise.png`). Web: `--acc`, `--ink` (tekst op de hoofdkleur) en de routelijn (`route`, `routeCase`) in `index.html`; native: `sluipAccent` in `CarPlaySceneDelegate`, `accent` in `SluipWidgets`, `DashboardSceneDelegate`; logo-bestanden. **Ook waarschuwingen zijn turquoise** (keuze van Mert op 30 dec, tegen het advies in: `--warn`, meldingsicoontjes `#0d9488`, tussenstop); de voorgestelde snellere route is lichtturquoise `#99f6e4`. Rood (flitsers, te hard) en blauw (politie) blijven. De filekleuren op de wegen komen als kant-en-klare plaatjes van TomTom en zijn niet aan te passen.
- **Logo:** Mert koos op 24 dec logo B "Om de file" (ontwerpen in `docs/logo/`). Bron: `logo.svg` (site, ook favicon), `logo-180.png` (beginscherm-icoon site), `ios-app/native/AppIcon.png` (1024 px, zonder doorzichtigheid; `ios.yml` zet hem over het standaardicoon van Capacitor). Opnieuw maken: SVG in een browser renderen (Playwright), zie de git-geschiedenis van 24 dec.
- Testronde 23 dec: 1000 bestuurders op de nieuwe versie, zie `docs/bouwplan.md`.
- Beveiliging nagelopen op 23 dec: `npm audit` iOS-pakketten 0 meldingen; geen geheimen in de git-geschiedenis; MapLibre 4.7.1 heeft één bekend lek (GHSA-jrc7-96c5-q579) dat met `cleanAttr` is afgedekt en getest, echte oplossing is MapLibre ≥ 5.24.1. **Open:** `main` is niet beschermd en de repo is openbaar (keuze van Mert, vermoedelijk het punt van Sluip Security van 13 dec); Hersteld op 24 dec (tak `beveiliging/bouwstraat-vaste-versies-20261224`, proefbouw groen): `xcodeproj` vast op 1.28.1 en `persist-credentials: false` bij het ophalen van de code. `brew install cliclick` kan geen vaste versie krijgen; draait alleen op de testtak, waar niets wordt ondertekend.
- **Niet gebouwd:** matrixborden/NDW (eigen server nodig), meldingen en aankomsttijd delen (database-account nodig), Siri in de auto, brandstofprijzen, offline routes.
- **Nog niet in de auto getest:** het wegbeeld, alles van 23 dec hierboven (ook de vertrekmelding: alleen gecompileerd in CI, nooit op een echte iPhone gezien), CarPlay-dashboard, Live Activity met telefoon op slot, tunnel-schatting, kaart verschuiven tijdens de rit, rijstroken onder het afslagpaneel, pijltje (eerder onzichtbaar op CarPlay; nu eigen laag, oorzaak niet bewezen).
- Volgende stap: Mert maakt een proefrit met de nieuwe versie en kiest welke functies uit de keuzelijst (vaste omweg onthouden, delen, Siri, MapLibre 5) gebouwd worden; ontwerp eerst laten zien.
