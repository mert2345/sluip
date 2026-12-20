"""Functietest fase 3: elke nieuwe functie één keer aanroepen met nagebootste diensten."""
import json, sys
import sim1000 as S  # noqa

res = {}
def ok(k, v): res[k] = v; print(("OK  " if v else "FOUT") + " " + k)

with S.sync_playwright() as p:
    b = p.chromium.launch(args=["--use-gl=swiftshader", "--enable-unsafe-swiftshader"])
    d = S.Driver(7); d.fail = None
    posted = []
    base = d.handle
    def handle(route):
        u = route.request.url
        if "calculateRoute" in u and route.request.method == "POST" and "avoidAreas" in (route.request.post_data or ""):
            posted.append(route.request.post_data)
        if "computeBestOrder=true" in u:
            r = S.make_route(d.rng, d.start, d.dest, .003)
            return route.fulfill(json={"routes": [r], "optimizedWaypoints": [{"providedIndex": 0, "optimizedIndex": 1}, {"providedIndex": 1, "optimizedIndex": 0}]})
        if "open-meteo" in u:
            from datetime import datetime, timedelta, timezone
            t0 = datetime.now(timezone.utc).replace(minute=0, second=0, microsecond=0)
            times = [(t0 + timedelta(hours=h)).strftime("%Y-%m-%dT%H:00") for h in range(48)]
            one = {"hourly": {"time": times, "temperature_2m": [0.5] * 48, "precipitation": [0.8] * 48, "wind_gusts_10m": [70] * 48}}
            return route.fulfill(json=[one] * 4)
        if "overpass" in u and "low_emission_zone" in route.request.url.replace("%22", '"'):
            pts = d.start
            return route.fulfill(json={"elements": [{"type": "relation", "id": 1, "tags": {"name": "Milieuzone Testplaats"}, "bounds": {"minlat": pts[0] - 1, "maxlat": pts[0] + 1, "minlon": pts[1] - 1, "maxlon": pts[1] + 1}}]})
        if "overpass" in u and "parking" in route.request.url:
            q = d.dest
            return route.fulfill(json={"elements": [{"type": "node", "id": 5, "lat": q[0] + .001, "lon": q[1], "tags": {"amenity": "parking", "name": "Garage Centrum", "fee": "yes", "capacity": "300"}}]})
        return base(route)
    ctx = b.new_context(viewport={"width": 390, "height": 844}, accept_downloads=True); pg = ctx.new_page()
    errs = []; pg.on("pageerror", lambda e: errs.append(str(e)))
    pg.add_init_script("localStorage.setItem('sluip.cfg',%s)" % json.dumps(json.dumps(dict(d.cfg, voice=False))))
    pg.route("**/*", handle); pg.goto(S.APP); pg.wait_for_timeout(1500)
    pg.evaluate("p=>onFix({lat:p[0],lon:p[1],speed:0,heading:null,acc:5,t:Date.now(),sim:true})", list(d.start))
    # gebied vermijden via vinger op de kaart
    pg.evaluate("()=>map.fire('contextmenu',{lngLat:map.getCenter(),point:{x:100,y:100}})"); pg.wait_for_timeout(200)
    pg.click("#pick [data-p='0']"); ok("gebied vermijden opgeslagen", pg.evaluate("cfg.avoidAreas.length") == 1)
    # route kiezen
    pg.fill("#q", "Hoefkade"); pg.wait_for_selector("#res div", timeout=8000); pg.query_selector_all("#res div")[0].click()
    pg.wait_for_selector("#go", state="visible", timeout=8000); pg.wait_for_timeout(2500)
    ok("vermeden gebied in routeaanvraag (POST)", len(posted) > 0)
    txt = pg.inner_text("#sheet")
    ok("weer in routekeuze", "Weer onderweg" in txt and "gladheid" in txt)
    ok("milieuzone in routekeuze", "Milieuzone Testplaats" in txt)
    pg.click("#svFav"); ok("plek bewaard", pg.evaluate("favs.list&&favs.list.length") == 1)
    # tussenstops: twee toevoegen en optimaliseren
    for k in range(2):
        pg.click("#addStop"); pg.fill("#q", "Shell %d" % k); pg.wait_for_selector("#res div", timeout=8000); pg.query_selector_all("#res div")[0].click()
        pg.wait_for_selector("#go", state="visible", timeout=8000); pg.wait_for_timeout(800)
    names = pg.evaluate("plan.map(q=>q.name)")
    ok("3 punten in plan", len(names) == 3)
    pg.click("#optStops"); pg.wait_for_timeout(2500)
    ok("volgorde gewisseld", pg.evaluate("plan.map(q=>q.name)") == [names[1], names[0], names[2]])
    pg.wait_for_selector("#go", state="visible", timeout=8000)
    pg.click("#go"); pg.wait_for_timeout(1500); ok("rit gestart", pg.evaluate("navigating"))
    # overslaan
    pg.click("#more"); pg.wait_for_timeout(200)
    items = pg.inner_text("#pick"); ok("meer-menu heeft overslaan/parkeren/volgorde", all(x in items for x in ["overslaan", "Parkeren", "Volgorde"]))
    pg.click("#pickX")
    pg.evaluate("skipStop()"); pg.wait_for_timeout(2000); ok("tussenstop overgeslagen", pg.evaluate("plan.length") == 2)
    # parkeren
    pg.evaluate("findParking()"); pg.wait_for_selector("#pick [data-p]", timeout=8000)
    ok("parkeerlijst", "Garage Centrum" in pg.inner_text("#pick"))
    pg.click("#pick [data-p='0']"); pg.wait_for_timeout(2000)
    ok("parkeergarage als eindbestemming", "Garage Centrum" in pg.evaluate("plan[plan.length-1].name"))
    # te hard: piep
    pg.evaluate("()=>{window.__b=0;const _b=beep;beep=()=>{__b++;};}")
    pg.evaluate("()=>{active.limits=[{a:0,b:1e9,v:50}];overT=0;beepT=0;pos.speed=25;navUpdate();overT=Date.now()-3000;navUpdate();}")
    ok("piep bij te hard rijden", pg.evaluate("__b") == 1)
    # file op snelweg: korte file wordt gemeld
    pg.evaluate("()=>{const o=curLoc.off;alerts=[{id:'f1',cat:6,delay:30,off:o+1800,lat:pos.lat,lon:pos.lon}];alertSaid={};window.__s=[];const _s=say;say=t=>__s.push(t);pos.speed=30;navUpdate();}")
    ok("filestaart gemeld", any("file" in t.lower() or "Let op" in t for t in pg.evaluate("__s")))
    # aankomst buiten simulatie: kilometers en parkeerplek
    pg.evaluate("()=>{cfg.sim=false;tripM=12345;startT=Date.now()-600000;}")
    pg.evaluate("()=>{plan=[plan[plan.length-1]];dest=plan[0];stopNav(true);}"); pg.wait_for_timeout(500)
    ok("rit in kilometerlog", pg.evaluate("kmLog.length") == 1 and pg.evaluate("kmLog[0].km") == 12.3)
    ok("parkeerplek bewaard", pg.evaluate("!!store.get('sluip.park',null)"))
    pg.evaluate("idle()"); pg.wait_for_timeout(300)
    ok("startscherm toont parkeerplek en opgeslagen plek", "geparkeerd" in pg.inner_text("#sheet") and "Opgeslagen" in pg.inner_text("#sheet"))
    # export CSV
    pg.click("#gear"); pg.wait_for_timeout(300)
    with pg.expect_download() as dl: pg.click("#kmExp")
    csv = open(dl.value.path(), encoding="utf-8-sig").read()
    ok("CSV-export", "12,3" in csv and "datum" in csv)
    with pg.expect_download() as dl: pg.click("#exp")
    bk = json.load(open(dl.value.path()))
    ok("back-up bevat favorieten, kilometers en gebieden", bool(bk.get("favs", {}).get("list")) and len(bk.get("kmLog", [])) == 1 and len(bk.get("avoidAreas", [])) == 1)
    pg.evaluate("()=>{favs={};kmLog=[];cfg.avoidAreas=[];}")
    pg.set_input_files("#impFile", dl.value.path()); pg.wait_for_timeout(800)
    ok("back-up teruggezet", pg.evaluate("(favs.list||[]).length===1&&kmLog.length===1&&cfg.avoidAreas.length===1"))
    pg.click("#avClear"); ok("gebieden wissen", pg.evaluate("cfg.avoidAreas.length") == 0)
    ok("geen JS-fouten", not errs); print(errs[:3])
    b.close()
print(sum(res.values()), "/", len(res))
