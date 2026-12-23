"""1000 gesimuleerde bestuurders lopen Sluip door met nagebootste TomTom/Overpass-antwoorden.
Gebruik: python3 sim1000.py <start> <aantal> <uitvoer.jsonl>
Elke bestuurder (seed = nummer) kiest willekeurig: scherm, instellingen, startpunt, zoekopdracht,
route-alternatief, tussenstop, melden, afwijken van de route, stoppen en hervatten, rijden tot aankomst.
Na elke stap: JS-fouten, NaN/undefined in beeld, pijltje in beeld, aankomst gedetecteerd.
shortcut: nagebootste routes zijn rechte zigzaglijnen, geen echte wegen; voor echte routes is TomTom nodig (kost limiet).
"""
import json, math, random, sys, time, traceback, base64
from urllib.parse import urlparse, unquote
from playwright.sync_api import sync_playwright

import os, pathlib
APP = os.environ.get("SLUIP_APP") or (pathlib.Path(__file__).resolve().parents[2] / "index.html").as_uri()
PNG = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=")
CITIES = [("Den Haag", 52.078, 4.288), ("Rotterdam", 51.922, 4.479), ("Amsterdam", 52.370, 4.895), ("Utrecht", 52.090, 5.121),
          ("Delft", 52.011, 4.357), ("Leiden", 52.160, 4.497), ("Eindhoven", 51.441, 5.470), ("Groningen", 53.219, 6.566),
          ("Zwolle", 52.516, 6.083), ("Breda", 51.589, 4.776), ("Maastricht", 50.851, 5.690), ("Schiphol", 52.310, 4.768)]
QUERIES = ["Hoefkade 12, Den Haag", "Albert Heijn", "Shell", "Centraal Station", "schiphol", "Utrecht", "Lidl Rijswijk",
           "kerkstraat 1", "Ikea Delft", "Hoefkaade", "A4", "'; DROP TABLE x;--", "<img src=x onerror=alert(1)>", "🍕 pizza",
           "a", "Laan van Nieuw Oost-Indië 300", "Maasvlakte", "x" * 200, "Ziekenhuis HMC Bronovo", "1234AB"]
VIEWS = [(375, 667), (390, 844), (430, 932), (820, 1180), (844, 390), (1280, 800)]
MANS = ["TURN_LEFT", "TURN_RIGHT", "KEEP_LEFT", "KEEP_RIGHT", "BEAR_LEFT", "BEAR_RIGHT", "SHARP_LEFT", "SHARP_RIGHT",
        "ROUNDABOUT_RIGHT", "ROUNDABOUT_LEFT", "MOTORWAY_EXIT_RIGHT", "ENTER_MOTORWAY", "MAKE_UTURN", "STRAIGHT", "SWITCH_MOTORWAY_LEFT"]
STREETS = ["Hoefkade", "Vaillantlaan", "Teststraat", "Kerklaan", "A4", "A13", "N44", "Laan van NOI", "Utrechtsebaan", "Wouwermanstraat"]


def dist(a, b):
    return math.hypot((b[0] - a[0]) * 111195, (b[1] - a[1]) * 111195 * math.cos(math.radians(52)))


def make_route(rng, a, b, wiggle):
    """Zigzagroute van a naar b met hoeken (afslagen), punten om de ~60 m."""
    if dist(a, b) < 50: wiggle = 0     # zelfde plek (tussenstop = bestemming): geen zigzag van honderden meters verzinnen
    corners = [a]
    n = rng.randint(2, 6)
    for i in range(1, n):
        f = i / n
        corners.append((a[0] + (b[0] - a[0]) * f + rng.uniform(-1, 1) * wiggle, a[1] + (b[1] - a[1]) * f + rng.uniform(-1, 1) * wiggle))
    corners.append(b)
    pts, cum, ins, L = [], [], [], 0.0
    for i in range(len(corners) - 1):
        p, q = corners[i], corners[i + 1]
        d = dist(p, q); k = max(1, int(d / 60))
        for j in range(k):
            f = j / k; pt = (p[0] + (q[0] - p[0]) * f, p[1] + (q[1] - p[1]) * f)
            if pts: L += dist(pts[-1], pt)
            pts.append(pt); cum.append(L)
        if i < len(corners) - 2:
            ins.append(len(pts))
    L += dist(pts[-1], b); pts.append(b); cum.append(L)
    speed = rng.choice([8, 12, 20, 28])
    T = int(L / speed) + 1
    instr = [{"routeOffsetInMeters": 0, "travelTimeInSeconds": 0, "message": "Vertrek", "maneuver": "DEPART", "point": {"latitude": a[0], "longitude": a[1]}}]
    secs = [{"sectionType": "SPEED_LIMIT", "startPointIndex": 0, "endPointIndex": len(pts) - 1, "maxSpeedLimitInKmh": rng.choice([30, 50, 80, 100, 130])}]
    for idx in ins:
        if idx >= len(pts): continue
        m = rng.choice(MANS); st = rng.choice(STREETS)
        it = {"routeOffsetInMeters": int(cum[idx]), "travelTimeInSeconds": int(cum[idx] / speed), "message": m.lower().replace("_", " ") + " naar " + st,
              "maneuver": m, "street": st, "point": {"latitude": pts[idx][0], "longitude": pts[idx][1]}}
        if m.startswith("ROUNDABOUT"): it["roundaboutExitNumber"] = rng.randint(1, 4)
        if rng.random() < .4: it["roadNumbers"] = [rng.choice(["A4", "A13", "N44", "S100"])]
        if rng.random() < .4: it["signpostText"] = rng.choice(["Rotterdam", "Delft Centrum", "Utrecht", "Den Haag-Zuid"])
        instr.append(it)
        if rng.random() < .6 and idx > 4:
            nl = rng.randint(2, 5); fol = rng.randrange(nl)
            secs.append({"sectionType": "LANES", "startPointIndex": idx - 4, "endPointIndex": idx, "lanes": [
                dict({"directions": rng.sample(["LEFT", "STRAIGHT", "RIGHT", "SLIGHT_LEFT", "SLIGHT_RIGHT"], rng.randint(1, 2))}, **({"follow": "STRAIGHT"} if i == fol else {}))
                for i in range(nl)], "laneSeparators": []})
    instr.append({"routeOffsetInMeters": int(L), "travelTimeInSeconds": T, "message": "Bestemming bereikt", "maneuver": "ARRIVE", "point": {"latitude": b[0], "longitude": b[1]}})
    return {"sections": secs, "summary": {"lengthInMeters": int(L), "travelTimeInSeconds": T, "trafficDelayInSeconds": rng.choice([0, 0, 60, 300]),
            "departureTime": "2026-12-16T08:00:00+01:00", "arrivalTime": "2026-12-16T08:30:00+01:00"},
            "legs": [{"points": [{"latitude": p[0], "longitude": p[1]} for p in pts], "summary": {"lengthInMeters": int(L), "travelTimeInSeconds": T}}],
            "guidance": {"instructions": instr}}


CACHE = {}


def cached(route):
    """Kaartbibliotheek, stijl en tegels één keer per proces ophalen: spaart de gratis kaartserver en maakt de test sneller."""
    u = route.request.url
    if u not in CACHE:
        r = route.fetch()
        if not r.ok: return route.fulfill(response=r)
        if len(CACHE) > 1500: CACHE.clear()     # anders loopt het geheugen vol na een paar honderd bestuurders
        CACHE[u] = (r.body(), {k: v for k, v in r.headers.items() if k in ("content-type", "access-control-allow-origin")})
    body, h = CACHE[u]
    return route.fulfill(body=body, headers=h)


class Driver:
    def __init__(self, seed):
        self.seed = seed
        self.rng = random.Random(seed)
        r = self.rng
        self.view = r.choice(VIEWS)
        self.cfg = {"key": "TEST", "sim": True, "voice": r.random() < .5, "mapStyle": r.choice(["light", "dark", "auto"]),
                    "rotate": r.random() < .8, "view3d": r.random() < .5, "avToll": r.random() < .2}
        c = r.choice(CITIES)
        self.start = (c[1] + r.uniform(-.02, .02), c[2] + r.uniform(-.02, .02))
        d = r.choice(CITIES)
        far = r.random() < .2
        self.dest = (d[1] + r.uniform(-.02, .02), d[2] + r.uniform(-.02, .02)) if far else (self.start[0] + r.uniform(-.03, .03), self.start[1] + r.uniform(-.04, .04))
        self.query = r.choice(QUERIES)
        self.fail = r.choice([None] * 12 + ["search500", "route500", "route403", "slow", "noresults", "routeEmpty"])
        self.actions = [a for a in ["alt", "stop", "report", "deviate", "pause", "fuel", "settings", "recenter", "mute", "theme", "vrij", "vast", "herladen"] if r.random() < .3]
        self.log, self.issues, self.calls = [], [], {"route": 0, "search": 0, "along": 0, "incidents": 0, "other": 0}

    def issue(self, kind, detail):
        self.issues.append({"kind": kind, "detail": str(detail)[:300], "step": self.log[-1] if self.log else ""})

    def handle(self, route):
        u = route.request.url; r = self.rng
        try:
            if "api.tomtom.com" in u and "/routing/" in u:
                self.calls["route"] += 1
                if self.fail == "route500" and self.calls["route"] == 1: return route.fulfill(status=500, body="err")
                if self.fail == "route403": return route.fulfill(status=403, json={"error": "Over the limit quota"})
                if self.fail == "routeEmpty": return route.fulfill(json={"routes": []})
                if self.fail == "slow": time.sleep(2.5)
                path = unquote(urlparse(u).path).split("/calculateRoute/")[1].split("/")[0]
                locs = [tuple(map(float, x.split(","))) for x in path.split(":")]
                alt = 0
                q = urlparse(u).query
                if "maxAlternatives=" in q: alt = int(q.split("maxAlternatives=")[1].split("&")[0])
                rs = []
                for k in range(1 + min(alt, 2)):
                    rr = None
                    for i in range(len(locs) - 1):
                        part = make_route(r, locs[i], locs[i + 1], .004 + .006 * k)
                        if rr is None: rr = part
                        else:
                            rr["legs"] += part["legs"]
                            rr["summary"]["lengthInMeters"] += part["summary"]["lengthInMeters"]; rr["summary"]["travelTimeInSeconds"] += part["summary"]["travelTimeInSeconds"]
                    rs.append(rr)
                return route.fulfill(json={"routes": rs})
            if "api.tomtom.com" in u and "searchAlongRoute" in u:
                self.calls["along"] += 1
                p = self.start
                return route.fulfill(json={"results": [{"poi": {"name": "Shell " + str(i)}, "address": {"freeformAddress": "Testweg " + str(i)},
                                    "position": {"lat": p[0] + .002 * i, "lon": p[1] + .002 * i}, "detourTime": 60 * i} for i in range(r.randint(0, 4))]})
            if "api.tomtom.com" in u and "/search/" in u:
                self.calls["search"] += 1
                if self.fail == "search500": return route.fulfill(status=500, body="err")
                if self.fail == "noresults": return route.fulfill(json={"results": []})
                d = self.dest
                if "Shell" in unquote(u): d = ((self.start[0] + d[0]) / 2 + .003, (self.start[1] + d[1]) / 2)  # tussenstop halverwege, niet op de bestemming
                return route.fulfill(json={"results": [{"address": {"freeformAddress": "Resultaat %d, Testplaats" % i, "municipality": "Testplaats"},
                                    "poi": {"name": "Plek %d" % i} if i % 2 else None, "type": "POI" if i % 2 else "Point Address",
                                    "position": {"lat": d[0] + .001 * i, "lon": d[1] + .001 * i}} for i in range(r.randint(1, 5))]})
            if "incidentDetails" in u:
                self.calls["incidents"] += 1
                p = self.start
                return route.fulfill(json={"incidents": [{"type": "Feature", "geometry": {"type": "LineString", "coordinates": [[p[1] + .003 * i, p[0] + .002 * i], [p[1] + .003 * i + .001, p[0] + .002 * i]]},
                                    "properties": {"id": "x%d" % i, "iconCategory": r.choice([1, 6, 8, 9, 14]), "magnitudeOfDelay": r.randint(0, 4), "delay": r.choice([0, 120, 600]),
                                                   "events": [{"description": "Ongeval"}]}} for i in range(r.randint(0, 3))]})
            if "overpass" in u:
                self.calls["other"] += 1
                p = self.start
                return route.fulfill(json={"elements": [{"type": "node", "id": i, "lat": p[0] + .003 * i, "lon": p[1] + .001, "tags": {"highway": "speed_camera", "maxspeed": "50"}} for i in range(r.randint(0, 3))]})
            if u.startswith("file://"): return route.continue_()
            if "cdnjs.cloudflare.com" in u or "unpkg" in u or "openfreemap" in u or "fonts.g" in u: return cached(route)
            self.calls["other"] += 1
            if u.endswith(".png") or "tile" in u: return route.fulfill(body=PNG, content_type="image/png")
            return route.fulfill(status=404, body="")
        except Exception as e:
            if "disposed" not in repr(e) and "closed" not in repr(e): self.issue("harness", "handler: " + repr(e))     # pagina al gesloten: geen fout
            try: route.abort()
            except Exception: pass


def scan(pg):
    """Zichtbare tekst die nooit in beeld hoort, plus de staat van de rit."""
    return pg.evaluate("""()=>{
      const vis=e=>{if(!e)return false;const s=getComputedStyle(e);if(s.display==='none'||s.visibility==='hidden'||+s.opacity===0)return false;const r=e.getBoundingClientRect();return r.width>0&&r.height>0;};
      const bad=[];document.querySelectorAll('body *').forEach(e=>{if(e.children.length)return;if(!vis(e))return;const t=(e.textContent||'').trim();
        if(/\\bNaN\\b|undefined|\\[object|Infinity|null km|null min/.test(t))bad.push((e.id||e.className||e.tagName)+': '+t.slice(0,80));
        const r=e.getBoundingClientRect();if(t&&!e.closest('.maplibregl-marker')&&(r.right>innerWidth+2||r.left<-2)&&r.width<innerWidth)bad.push('buiten beeld: '+(e.id||e.className)+': '+t.slice(0,40));});
      const me=document.querySelector('.me');let meIn=null;if(me){const r=me.getBoundingClientRect();meIn=r.width>0&&r.left>-60&&r.top>-60&&r.right<innerWidth+60&&r.bottom<innerHeight+60;}
      return {bad:[...new Set(bad)].slice(0,8),nav:typeof navigating!=='undefined'&&navigating,meIn,dist:document.getElementById('mDist')&&document.getElementById('mDist').textContent,
        eta:document.getElementById('sEta')&&document.getElementById('sEta').textContent,simOff:typeof simOff!=='undefined'?simOff:null,len:typeof active!=='undefined'&&active?active.len:null,
        follow:typeof follow!=='undefined'&&follow,toast:(window.__t||[]).slice(-3).join(' | ')+' || '+(document.getElementById('sheet')?document.getElementById('sheet').innerText.slice(0,120):''),
        opts:document.querySelectorAll('.opt').length,banner:document.getElementById('banner')&&getComputedStyle(document.getElementById('banner')).display}}""")


def run(pg_ctx_factory, seed):
    d = Driver(seed)
    t0 = time.time()
    ctx = pg_ctx_factory(d)
    pg = ctx.new_page()
    errs = []
    pg.on("pageerror", lambda e: errs.append("pageerror: " + str(e)[:300]))
    pg.on("console", lambda m: m.type == "error" and errs.append("console: " + m.text[:300]))
    pg.add_init_script("localStorage.getItem('sluip.cfg')||localStorage.setItem('sluip.cfg',%s);window.speechSynthesis&&(window.speechSynthesis.speak=()=>{});" % json.dumps(json.dumps(d.cfg)))
    pg.route("**/*", d.handle)
    step = lambda s: d.log.append(s)

    def check(label, expect_nav=None, arrow=True):
        st = scan(pg)
        for b in st["bad"]: d.issue("ui-tekst", label + " · " + b)
        if expect_nav is not None and st["nav"] != expect_nav and not (expect_nav and "Aangekomen" in (st["toast"] or "")): d.issue("staat", "%s: navigatie=%s verwacht %s (toast: %s)" % (label, st["nav"], expect_nav, (st["toast"] or "")[:80]))
        if arrow and st["nav"] and st["follow"] and st["meIn"] is False:
            pg.wait_for_timeout(2500); st = scan(pg)     # de kaart schuift na een testsprong nog na; pas echt fout als het pijltje ook dan nog weg is
        if arrow and st["nav"] and st["follow"] and st["meIn"] is False: d.issue("pijltje", label + ": pijltje buiten beeld")
        return st

    try:
        step("laden")
        pg.goto(APP); pg.wait_for_timeout(1200)
        pg.evaluate("()=>{window.__t=[];const _t=toast;toast=function(m,ms){__t.push(String(m));return _t.apply(this,arguments)}}")
        check("na laden")
        step("startpunt")
        pg.evaluate("p=>onFix({lat:p[0],lon:p[1],speed:0,heading:null,acc:5,t:Date.now(),sim:true})", list(d.start))
        if "settings" in d.actions:
            step("instellingen openen")
            pg.click("#gear", timeout=10000); pg.wait_for_timeout(300); check("instellingen")
            pg.click("#close", timeout=10000); pg.wait_for_timeout(200)
        if "vrij" in d.actions:
            step("rijden zonder bestemming")
            # eigen melding 300 m recht vooruit: die moet zonder route gemeld worden
            pg.evaluate("()=>{const q={lat:pos.lat+.0027,lon:pos.lon};addReport('flex',Object.assign({heading:0},q),0);onFix({lat:pos.lat,lon:pos.lon,speed:15,heading:0,acc:5,t:Date.now(),sim:true});}")
            pg.wait_for_timeout(200)
            if not pg.is_visible("#alert"): d.issue("vrij rijden", "geen waarschuwing voor flitser 300 m vooruit")
            check("vrij rijden")
            pg.evaluate("()=>{myRep=[];store.set('sluip.rep',myRep);onFix({lat:pos.lat,lon:pos.lon,speed:0,heading:null,acc:5,t:Date.now(),sim:true});}")
            if pg.is_visible("#alert"): d.issue("vrij rijden", "waarschuwing blijft staan bij stilstand")
        vast = False
        if "vast" in d.actions and dist(d.start, d.dest) > 600:
            step("vaste rit")
            pg.evaluate("p=>{for(let k=1;k<=4;k++)addVisit({lat:pos.lat,lon:pos.lon,t:Date.now()-k*6048e5},{name:'Vaste klant',lat:p[0],lon:p[1]});idle();}", list(d.dest))
            pg.wait_for_timeout(500); check("vaste rit")
            vast = pg.is_visible("#guessGo")
            if not vast: d.issue("vaste rit", "geen voorstel na 4 dezelfde ritten")
        if vast: pg.click("#guessGo")
        else: step("zoeken: " + d.query[:30])
        if not vast:
            pg.fill("#q", d.query)
            try: pg.wait_for_selector("#res div", state="visible", timeout=7000)
            except Exception: pass
            res = pg.query_selector_all("#res div")
            if not res:
                st = check("geen zoekresultaat")
                if d.fail not in ("search500", "noresults") and len(d.query) > 1:
                    d.issue("zoeken", "geen resultaten getoond voor '%s' (toast: %s)" % (d.query[:30], (st["toast"] or "")[:60]))
                # val terug op kaartkeuze: bestemming via de zoekfunctie werkt niet, dus stoppen
                return d, errs, time.time() - t0
            step("resultaat kiezen")
            pg.click("#res div >> nth=0", timeout=10000)
        try:
            pg.wait_for_selector("#go", state="visible", timeout=20000 if d.fail == "slow" else 6000)
        except Exception:
            st = check("geen routes")
            if d.fail not in ("route500", "route403", "routeEmpty"): d.issue("route", "geen routekeuze na kiezen bestemming (toast: %s)" % (st["toast"] or "")[:80])
            elif not (st["toast"] or "").strip(): d.issue("foutmelding", "%s: geen melding aan de gebruiker" % d.fail)
            return d, errs, time.time() - t0
        st = check("routekeuze")
        if "stop" in d.actions and pg.is_visible("#addStop"):
            step("tussenstop")
            pg.click("#addStop"); pg.wait_for_timeout(300); pg.fill("#q", "Shell")
            try: pg.wait_for_selector("#res div", state="visible", timeout=7000)
            except Exception: pass
            r2 = pg.query_selector_all("#res div")
            if r2: pg.click("#res div >> nth=0", timeout=10000); pg.wait_for_timeout(1500)
            elif d.fail not in ("search500", "noresults"): d.issue("tussenstop", "zoeken naar tussenstop gaf niets")
            check("na tussenstop")
        if "alt" in d.actions:
            opts = pg.query_selector_all(".opt")
            if len(opts) > 1:
                step("alternatief kiezen"); pg.click(".opt >> nth=-1", timeout=10000); pg.wait_for_timeout(300)
        if "fuel" in d.actions and pg.is_visible("#fuel"):
            step("tanken langs de route"); pg.click("#fuel"); pg.wait_for_timeout(1500); check("tanken")
            if pg.is_visible("#pickX"): pg.click("#pickX")
        step("start")
        if not pg.is_visible("#go"):
            d.issue("route", "startknop verdwenen na eerdere stappen"); return d, errs, time.time() - t0
        pg.click("#go"); pg.wait_for_timeout(1500)
        st = check("na start", True)
        if not st["nav"]: return d, errs, time.time() - t0
        L = st["len"] or 1
        prev_eta, n, arrived, deviated = None, 0, False, False
        last_off = 0
        stuck = 0
        while n < 80:
            n += 1
            if "deviate" in d.actions and not deviated and n == 5:
                step("afwijken van de route")
                deviated = True
                calls_before = d.calls["route"]
                pg.evaluate("()=>{cfg.sim=false}")
                base = pg.evaluate("()=>[pos.lat,pos.lon]")
                for k in range(8):
                    pg.evaluate("p=>onFix({lat:p[0],lon:p[1],speed:14,heading:90,acc:5,t:Date.now()})", [base[0] + .0012 * (k + 1), base[1] + .0016 * (k + 1)])
                    pg.wait_for_timeout(450)
                pg.wait_for_timeout(1500)
                if d.calls["route"] == calls_before and d.fail != "route403" and pg.evaluate("()=>curLoc.d>60"):     # het afwijkpad kan toevallig over de nagebootste route lopen
                    d.issue("omrijden", "na ~250 m van de route af geen nieuwe route aangevraagd · " + pg.evaluate("()=>JSON.stringify({d:Math.round(curLoc.d),offCount,checking,sindsOff:Date.now()-offT,nav:navigating,plan:plan.length,len:Math.round(active.len),off:Math.round(curLoc.off)})"))
                pg.evaluate("()=>{cfg.sim=true}")
                check("na afwijken", True)
                st = scan(pg); L = st["len"] or L
            if "report" in d.actions and n == 3:
                step("melden")
                pg.click("#rep", timeout=10000); pg.wait_for_timeout(300)
                t = pg.query_selector_all(".rtile")
                if t: t[d.rng.randrange(len(t))].click(); pg.wait_for_timeout(150)
                if pg.is_visible("#repGo"): pg.click("#repGo")
                else: d.issue("melden", "meldknop niet zichtbaar")
                pg.wait_for_timeout(300); check("na melden", True)
            if "pause" in d.actions and n == 7:
                step("stoppen en hervatten")
                pg.click("#stop"); pg.wait_for_timeout(600)
                st = check("na stoppen", False)
                if pg.is_visible("#resume"):
                    pg.click("#resume")
                    try: pg.wait_for_selector("#go", state="visible", timeout=20000)     # trage server: routes komen later
                    except Exception: pass
                    if pg.is_visible("#go"): pg.click("#go"); pg.wait_for_timeout(1200)
                    st = check("na hervatten", True)
                    if not st["nav"]: return d, errs, time.time() - t0
                else:
                    d.issue("hervatten", "geen knop om de onderbroken rit te hervatten"); return d, errs, time.time() - t0
            if "herladen" in d.actions and n == 9:
                step("app herladen tijdens de rit")
                pg.evaluate("()=>{cfg.sim=false;store.set('sluip.cfg',cfg);store.set('sluip.nav',{t:Date.now(),from:navFrom,n:0});}")
                pg.reload(); pg.wait_for_timeout(500)
                pg.evaluate("()=>{window.__t=[];const _t=toast;toast=function(m,ms){__t.push(String(m));return _t.apply(this,arguments)}}")
                try: pg.wait_for_function("()=>navigating", timeout=20000)
                except Exception: pass
                pg.evaluate("()=>{cfg.sim=true;store.set('sluip.cfg',cfg)}")
                st = check("na herladen", None if d.fail else True)
                if not st["nav"]: return d, errs, time.time() - t0
                L = st["len"] or L; last_off = 0
            if "recenter" in d.actions and n == 4:
                step("kaart verschuiven en terugcentreren")
                box = pg.viewport_size
                pg.mouse.move(box["width"] / 2, box["height"] / 2); pg.mouse.down(); pg.mouse.move(box["width"] / 2 + 120, box["height"] / 2 + 80, steps=5); pg.mouse.up()
                try: pg.wait_for_selector("#recenter", state="visible", timeout=3000)
                except Exception: pass
                if pg.is_visible("#recenter"): pg.click("#recenter"); pg.wait_for_timeout(600)
                else: d.issue("terugcentreren", "geen terugcentreerknop na verschuiven van de kaart")
                st = check("na terugcentreren", True)
                if not st["follow"]: d.issue("terugcentreren", "kaart volgt niet na terugcentreren")
            if "mute" in d.actions and n == 2 and pg.is_visible("#mute"):
                pg.click("#mute", timeout=10000)
            # rijden: sprong vooruit langs de route (alsof er tijd verstreken is)
            step("rijden %d" % n)
            jump = max(150, L / 25)
            pg.evaluate("j=>{if(active){simOff=Math.min(active.len,simOff+j);const p=pointAt(active,simOff);onFix({lat:p.lat,lon:p.lon,speed:28,heading:p.brg,acc:5,t:Date.now(),sim:true});}}", jump)
            # na een sprong van honderden meters schuift de kaart ±1 s mee; het pijltje alleen elke 5e stap na die tijd controleren
            if n % 5 == 0:
                pg.wait_for_timeout(1300); st = check("rijden")
            else:
                pg.wait_for_timeout(250); st = check("rijden", arrow=False)
            if not st["nav"]:
                arrived = True; break
            if st["simOff"] is not None and st["simOff"] <= last_off + 1: stuck += 1
            last_off = st["simOff"] or last_off
            if stuck > 5: d.issue("rijden", "rit komt niet vooruit (simOff blijft %s van %s)" % (st["simOff"], st["len"])); break
            if st["simOff"] and st["len"] and st["simOff"] >= st["len"]:
                try: pg.wait_for_function("()=>!navigating||simOff<active.len", timeout=20000)
                except Exception: pass
                st = check("op bestemming")
                if st["nav"] and st["simOff"] is not None and st["simOff"] < st["len"]:     # tussenstop bereikt: de rit gaat verder met het volgende deel
                    L = st["len"]; last_off = 0; continue
                if st["nav"]: d.issue("aankomst", "op de bestemming maar navigatie loopt nog door (afstand: %s) · %s" % (st["dist"], pg.evaluate("()=>JSON.stringify({off:Math.round(curLoc.off),len:Math.round(active.len),d:Math.round(curLoc.d),simOff:Math.round(simOff),plan:plan.length,legBusy,doel:Math.round(dist(pos,dest))})")))
                else: arrived = True
                break
        if not arrived: d.issue("aankomst", "bestemming niet bereikt binnen 80 stappen")
        else:
            step("aankomst")
            check("na aankomst", False)
    except Exception as e:
        d.issue("vastgelopen", repr(e)[:300])
        if os.environ.get("SLUIP_SHOT"):     # schermafbeelding van het moment waarop het misging
            try: pg.screenshot(path=os.path.join(os.environ["SLUIP_SHOT"], "vast%d.png" % seed))
            except Exception: pass
    finally:
        d.errs = errs
        try: ctx.close()
        except Exception: pass
    return d, errs, time.time() - t0


def main():
    a, n, out = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
    with sync_playwright() as p, open(out, "a") as f:
        b = p.chromium.launch(args=os.environ.get("SLUIP_CHROMIUM", "--use-gl=swiftshader --enable-unsafe-swiftshader --disable-gpu-vsync").split())     # met videokaart: SLUIP_CHROMIUM="--use-angle=d3d11 --enable-gpu"
        fac = lambda d: b.new_context(viewport={"width": d.view[0], "height": d.view[1]}, geolocation={"latitude": d.start[0], "longitude": d.start[1]}, permissions=["geolocation"])
        for s in range(a, a + n):
            d, errs, dt = run(fac, s)
            errs = [e for e in errs if "URL scheme \"file\"" not in e and "could not be decoded" not in e and "ERR_" not in e and "Failed to load resource" not in e]
            f.write(json.dumps({"seed": s, "view": d.view, "cfg": d.cfg, "fail": d.fail, "actions": d.actions, "query": d.query[:40],
                                "issues": d.issues, "errors": errs[:10], "calls": d.calls, "steps": d.log[-3:], "secs": round(dt, 1)}) + "\n")
            f.flush()
        b.close()


if __name__ == "__main__":
    main()
