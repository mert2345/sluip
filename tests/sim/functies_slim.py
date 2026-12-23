"""Functietest van de zelfstandige functies (23 dec 2026): vaste ritten, hervatten, vanzelf wisselen, tegoed per dienst, vrij rijden, pauze."""
import json
import sim1000 as S

res = {}
def ok(k, v): res[k] = bool(v); print(("OK   " if v else "FOUT ") + k)

with S.sync_playwright() as p:
    b = p.chromium.launch(args=["--use-gl=swiftshader", "--enable-unsafe-swiftshader"])
    d = S.Driver(7); d.fail = None
    ctx = b.new_context(viewport={"width": 390, "height": 844}, geolocation={"latitude": d.start[0], "longitude": d.start[1]}, permissions=["geolocation"])
    pg = ctx.new_page(); errs = []; pg.on("pageerror", lambda e: errs.append(str(e)))
    pg.add_init_script("localStorage.getItem('sluip.cfg')||localStorage.setItem('sluip.cfg',%s)" % json.dumps(json.dumps(dict(d.cfg, voice=False, sim=False))))
    pg.route("**/*", d.handle); pg.goto(S.APP); pg.wait_for_function("()=>pos&&mapReady", timeout=15000)

    # vaste ritten
    r = pg.evaluate("""()=>{const A={lat:52,lon:4.3},B={name:'B',lat:52.1,lon:4.4},C={name:'C',lat:52.2,lon:4.5},now=new Date(2026,11,23,8,0).getTime(),D=864e5,g=()=>{const q=guessDest(A,now);return q&&q.name};
      const add=(to,t)=>addVisit(Object.assign({t},A),to),o=[];visits=[];
      add(B,now-D);add(B,now-2*D);o.push(g());                          // 2 ritten: te weinig
      add(B,now-7*D);o.push(g());                                       // 3 werkdagen: B
      add(C,now-4*D);add(C,now-3*D);o.push(g());                        // zaterdag en zondag tellen niet mee op woensdag
      add(C,now-8*D);add(C,now-9*D);add(C,now-14*D);o.push(g());        // 3 tegen 3: geen gok
      o.push(guessDest(A,now+6*36e5));                                  // ander tijdstip
      o.push(guessDest(B,now));                                         // andere plek
      visits=[];add({name:'A2',lat:52.001,lon:4.3},now);o.push(visits.length);store.set('sluip.visits',[]);return o;}""")
    ok("gok op bestemming", r == [None, "B", "B", None, None, None, 0])

    # vertrekadvies: gewone vertrektijd, duur en dagen van een vaste rit; kaartje op het startscherm
    r = pg.evaluate("""async()=>{const A={lat:pos.lat,lon:pos.lon},B={name:'Werk',lat:pos.lat+.1,lon:pos.lon+.1},n=new Date();n.setHours(8,10,0,0);const now=n.getTime(),D=6048e5;visits=[];
      [1,2,3].forEach(k=>visits.push({n:'Werk',lat:B.lat,lon:B.lon,fl:A.lat,fo:A.lon,t:now-k*D,d:1500}));
      const g=guessDest(A,now),f=fixedTrips(now),o=[g.dep,g.dur,g.wd.length,f.length,f[0].dep,hm(g.dep-20),hm(-5)];
      const _f=fetchRoutes,_d=Date;fetchRoutes=async()=>[{pred:2100,delay:540}];guessC={};
      const box=document.createElement('div');box.innerHTML='<div><small>x<span id="guessT"></span></small><b>y</b></div>';document.body.appendChild(box);
      Date=class extends _d{constructor(...a){if(a.length)super(...a);else super(now-36e5)}};Date.now=()=>now-36e5;     // 07:10, een uur voor de gewone vertrektijd
      await guessTime(g);Date=_d;fetchRoutes=_f;o.push([...box.firstChild.children].map(e=>e.textContent).join('|'));box.remove();visits=[];guessC={};return o;}""")
    ok("vertrekadvies", r == [490, 1500, 1, 1, 490, "07:50", "23:55", "Vertrekadvies · 10 min drukker dan normaal|Vertrek om 08:00 naar Werk|nu 35 min, waarvan 9 min file · aankomst 08:35, zoals gewoonlijk"])
    if r[-1:] != ["Vertrekadvies · 10 min drukker dan normaal|Vertrek om 08:00 naar Werk|nu 35 min, waarvan 9 min file · aankomst 08:35, zoals gewoonlijk"]: print(r)

    # tegoed per dienst
    r = pg.evaluate("""()=>{const u=ttDay(),o=[];u.r=u.s=u.i=0;u.t=199000;u.w=0;ttWarn();o.push(checkEvery()<1e6,!!flowOk());u.t=170000;o.push(!!flowOk());navigating=true;o.push(!!flowOk());navigating=false;u.t=0;u.r=19500;o.push(checkEvery()>1e6,!!flowOk());u.r=0;return o;}""")
    ok("volle tegels stoppen de routecontrole niet, volle routes wel", r == [True, False, False, True, True, True])
    pg.wait_for_timeout(300)

    # vrij rijden
    al = "()=>$('alert').style.display==='block'"
    fix = "([v,h])=>onFix({lat:pos.lat,lon:pos.lon,speed:v,heading:h,acc:5,t:Date.now()})"
    pg.evaluate("()=>addReport('flex',{lat:pos.lat+.0027,lon:pos.lon},0)")     # zonder rijrichting, dus de plek zelf moet beslissen
    pg.evaluate(fix, [15, 0]); a1 = pg.evaluate(al); pg.evaluate(fix, [15, 180]); a2 = pg.evaluate(al); pg.evaluate(fix, [2, 0]); a3 = pg.evaluate(al)
    ok("flitser vooruit gemeld, achter je of stilstaand niet", [a1, a2, a3] == [True, False, False])
    pg.evaluate("()=>{myRep=[];store.set('sluip.rep',myRep)}")

    # rit starten, dan herladen
    pg.evaluate("p=>{chooseDest({name:'Doel',lat:p[0],lon:p[1]})}", list(d.dest)); pg.wait_for_selector("#go", state="visible", timeout=8000); pg.click("#go")
    pg.wait_for_function("()=>store.get('sluip.nav',null)", timeout=9000)
    pg.evaluate("()=>{tripM=5000;tripFrom='Klant A'}"); pg.wait_for_function("()=>store.get('sluip.nav',{}).m>=5000", timeout=9000)
    pg.reload(); pg.wait_for_function("()=>navigating", timeout=15000)
    ok("rit hervat na herladen", pg.evaluate("plan[0].name==='Doel'&&navN===1&&!!navFrom&&tripM>=5000&&tripFrom==='Klant A'"))
    pg.evaluate("stopNav(false)"); pg.reload(); pg.wait_for_timeout(3500)
    ok("na zelf stoppen niet hervat", not pg.evaluate("navigating"))
    pg.evaluate("()=>store.set('sluip.nav',{t:Date.now(),from:null,n:3})"); pg.reload(); pg.wait_for_timeout(3500)
    ok("na 3 keer herladen niet meer hervat", not pg.evaluate("navigating"))

    # vanzelf wisselen bij grote winst
    pg.click("#resume"); pg.wait_for_selector("#go", state="visible", timeout=8000); pg.click("#go"); pg.wait_for_function("()=>navigating")
    prep = """()=>{window.__f=window.__f||fetchAll;pending=null;fetchAll=async()=>{const n=Object.assign({},active,{pts:active.pts.map((q,i)=>i<3?q:{lat:q.lat+.01,lon:q.lon+.01}),ix:null,pred:100,created:Date.now()});window.__n=n;return[n,Object.assign({},active,{pred:%d})]};return recheck(false)}"""
    pg.evaluate(prep % 200); ok("kleine winst: geen voorstel", pg.evaluate("!pending"))
    pg.evaluate(prep % 280); ok("3 minuten winst: vragen, niet vanzelf", pg.evaluate("!!pending&&!pendAuto"))
    pg.click("#bNo"); pg.evaluate(prep % 280); ok("na Negeren niet opnieuw zeuren", pg.evaluate("!pending"))
    pg.evaluate(prep % 900); ok("veel grotere winst komt er wel door", pg.evaluate("!!pending&&pendAuto") and "vanzelf" in pg.inner_text("#bannerTxt"))
    pg.evaluate("()=>{pendingT=Date.now()-16000}"); pg.wait_for_timeout(1600)
    ok("na 15 seconden vanzelf gewisseld", pg.evaluate("active===__n&&!pending"))
    pg.evaluate("()=>{noT=0}"); pg.evaluate(prep % 900)
    pg.evaluate("()=>{pending=Object.assign({},pending,{pts:pending.pts.map(q=>({lat:q.lat+.1,lon:q.lon})),ix:null});pendingT=Date.now()-16000}"); pg.wait_for_timeout(1600)
    ok("afslag al voorbij: niet vanzelf wisselen", pg.evaluate("!!pending&&active!==pending"))
    pg.evaluate("()=>{fetchAll=__f;pending=null}")

    # pauze na 2 uur
    r = pg.evaluate("""()=>{const o=[],t=[],_t=toast;toast=m=>t.push(m);const go=()=>{pos.speed=20;stillT=0;navUpdate();},P=()=>t.some(m=>/pauze/.test(m));
      go();wheelT=Date.now()-73e5;wheelL=Date.now();go();o.push(P());t.length=0;go();o.push(P());
      wheelT=Date.now()-73e5;wheelL=Date.now()-7e5;go();o.push(P());toast=_t;return o;}""")
    ok("pauze na 2 uur, niet dubbel, niet na een echte pauze", r == [True, False, False])

    # aankomst wordt een vaste rit
    r = pg.evaluate("()=>{visits=[];navFrom={lat:dest.lat+.05,lon:dest.lon,t:Date.now()};stopNav(true);return[visits.length,store.get('sluip.visits',[]).length,store.get('sluip.nav',null)]}")
    ok("aankomst onthouden", r == [1, 1, None])
    ok("geen JS-fouten", not errs); print(errs[:3])
    b.close()
print(sum(res.values()), "/", len(res))
raise SystemExit(0 if all(res.values()) else 1)
