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
| Simulatietest | `tests/sim/sim1000.py` | Gesimuleerde bestuurders met nagebootste TomTom/Overpass (kost géén TomTom-tegoed). `python3 sim1000.py <start> <aantal> uit.jsonl`. Playwright + Chromium nodig |
| Functietests | `tests/sim/functies_fase3.py`, `tests/sim/laadpalen.py` | Losse controles van de functies uit fase 3/4 |
| Bouwplan | `docs/bouwplan.md` | Testronde (1000 bestuurders) + fases 0–5, afgevinkt tot 16 dec 2026 |
| Codecontrole | `docs/codecontrole-dec-2026.md` | Bevindingen H1–H4, M1–M10 en ontbrekende functies |

## Werkwijze

- **Webwijziging:** `index.html` aanpassen → scripts controleren (`node -e` met `new Function` per `<script>`) → `tests/sim/sim1000.py` op een paar bestuurders → `VER` bijwerken → push naar `main`. Geen nieuwe TestFlight-build nodig.
- **Native wijziging:** op tak `carplay` (bijwerken met `main`), pushen → simulatorproef bekijken (artifact `simulator`, `car*.png`) → bij succes `carplay` samenvoegen met `main` → TestFlight-build (buildnummer staat in de log als `MARKETING_VERSION=1.0.x`).
- Er kan niet lokaal voor iOS gecompileerd worden (Windows-pc, geen Mac); de simulatorproef in CI is de controle.
- **CLAUDE.md bijhouden:** na elke wijziging of nieuwe afspraak dit bestand meteen bijwerken (vooral "Stand", "Vaste afspraken" en de versie) en meecommitten.

## Vaste afspraken met Mert

- **Gratis blijven.** TomTom-tegoed is **per maand en per dienst** (gecontroleerd in MyTomTom op 19 dec 2026): routes 20.000, zoeken 2.500, verkeersmeldingen 2.500, verkeerstegels 200.000. De teller in de app (`TT_LIM`, `ttCount`, `ttFrac`) waarschuwt op 80% en 95%. Verbruik in dec: tegels ±36% in twee weken (krapst).
- Wachtwoorden, codes, `.p8`-sleutel en API-sleutels vult Mert zelf in (API-sleutels in de app bij Instellingen; Apple-sleutel als GitHub-secret). Nooit zelf invullen of in de code zetten.
- Geen onofficiële Waze/Flitsmeister-data.
- Ontwerpen eerst laten zien voordat er gebouwd wordt (Design-canvas "Cockpit"-stijl).
- Doorlopend akkoord (12 dec 2026) voor beveiligingsupdates: aparte tak, mag naar `main` als CI groen is; anders PR open laten en melden.
- Snelheidspiep is bewust verwijderd (19 dec 2026): niet terugzetten.

## Gegevens (geen geheimen)

- Repo: `mert2345/sluip`, takken `main` (live) en `carplay` (proef).
- Sinds 20 dec 2026 wordt er gewerkt in Claude Code op Mert's Windows-pc, map `C:\Users\mert\projects\sluip`. `gh` staat daar niet; pushen kan via `git` (inloggen bij GitHub doet Mert zelf).
- Apple: Team ID 92NKGHZ8MQ, app `nl.mertakay.sluip`, CarPlay-navigatierecht toegekend. Secrets in GitHub: `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_KEY_P8`, `ASC_ISSUER_ID`.
- TomTom-account: MyTomTom (my.tomtom.com) met Mert's Gmail; het oude developer-portal kent het account niet.

## Stand op 20 dec 2026

- Live webversie `19 dec 14:25`, TestFlight build 1.0.60.
- Fases 0–3 klaar; fase 4: laadpalen (Open Charge Map, sleutel optioneel) en CarPlay-dashboard klaar.
- **Niet gebouwd:** matrixborden/NDW (eigen server nodig), meldingen en aankomsttijd delen (database-account nodig), Siri in de auto, brandstofprijzen, offline routes.
- **Nog niet in de auto getest:** CarPlay-dashboard, Live Activity met telefoon op slot, tunnel-schatting, kaart verschuiven tijdens de rit, rijstroken onder het afslagpaneel, pijltje (eerder onzichtbaar op CarPlay; nu eigen laag, oorzaak niet bewezen).
- Volgende stap: Mert maakt een proefrit en stuurt foto's van wat niet klopt.
