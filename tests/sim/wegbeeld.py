"""Rijdende test van het wegbeeld met rijstroken, op echte wegen (weg-*.json, (c) OpenStreetMap-bijdragers, ODbL).
Gebruik: python wegbeeld.py <proef> [map voor schermafbeeldingen]   proef = snelweg | knooppunt | stad | wissel | storing"""
import sys, os, json, math, heapq
import sim1000 as S
HERE = os.path.dirname(os.path.abspath(__file__))
def ds(a, b): return math.hypot((a[0]-b[0])*111320, (a[1]-b[1])*111320*math.cos(math.radians(a[0])))
def brg(a, b): return math.degrees(math.atan2((b[1]-a[1])*math.cos(math.radians(a[0])), b[0]-a[0]))

def pad(E, stad):
    """langste kortste pad: snelweg -> afrit, of dwars door de stad"""
    G = {}
    for w in E:
        t = w['tags']; h = t['highway']
        if h == 'living_street' or not stad and h == 'residential' or t.get('access') in ('no', 'private') or t.get('motor_vehicle') == 'no': continue
        P = [(p['lat'], p['lon']) for p in w['geometry']]; one = t.get('oneway') == 'yes' or h.startswith('motorway') or t.get('junction') == 'roundabout'
        for a, b in zip(P, P[1:]):
            G.setdefault(a, []).append((b, w))
            if not one: G.setdefault(b, []).append((a, w))
    inn = {b for a in G for b, w in G[a]}
    start = [k for i, k in enumerate(G) if i % 90 == 0] if stad else [a for a in G if a not in inn and any(w['tags']['highway'] == 'motorway' for b, w in G[a])]
    best = (0, None)
    for s in start:
        D = {s: 0}; pv = {}; Q = [(0, s)]
        while Q:
            d, a = heapq.heappop(Q)
            if d > D[a]: continue
            for b, w in G.get(a, []):
                n = d + ds(a, b)
                if n < D.get(b, 1e9): D[b] = n; pv[b] = (a, w); heapq.heappush(Q, (n, b))
        for k, d in D.items():
            if d <= best[0] or d > 4500 or k not in pv or not stad and pv[k][1]['tags']['highway'] not in ('primary', 'trunk', 'secondary', 'motorway'): continue
            p = []; x = k
            while x in pv: p.append((pv[x][0], x, pv[x][1])); x = pv[x][0]
            if stad or any(w['tags']['highway'] == 'motorway_link' for *_, w in p): best = (d, p[::-1])
    return best[1]

def antwoord(p):
    """TomTom-antwoord bij een pad, met aanwijzingen en rijstroken"""
    pts = [p[0][0]] + [b for _, b, _ in p]; cum = [0]
    for a, b in zip(pts, pts[1:]): cum.append(cum[-1] + ds(a, b))
    q = lambda i: {'latitude': pts[i][0], 'longitude': pts[i][1]}
    ins = [dict(routeOffsetInMeters=0, travelTimeInSeconds=0, maneuver='DEPART', message='Vertrek', roadNumbers=[p[0][2]['tags'].get('ref', '')], point=q(0))]; sec = []
    for i in range(1, len(p)):
        a, b = p[i-1][2]['tags'], p[i][2]['tags']; d = (brg(pts[i], pts[i+1]) - brg(pts[i-1], pts[i]) + 540) % 360 - 180; o = dict(routeOffsetInMeters=round(cum[i]), travelTimeInSeconds=round(cum[i]/20), message='', point=q(i))
        if a['highway'] == 'motorway' and b['highway'] == 'motorway_link': ins.append(dict(o, maneuver='MOTORWAY_EXIT_RIGHT', exitNumber='10', signpostText='Testrichting', roadNumbers=[]))
        elif abs(d) > 40 and a.get('name') != b.get('name'): ins.append(dict(o, maneuver='TURN_RIGHT' if d > 0 else 'TURN_LEFT', street=b.get('name', 'Zijweg'), roadNumbers=[]))
    ins.append(dict(routeOffsetInMeters=round(cum[-1]), travelTimeInSeconds=round(cum[-1]/20), maneuver='ARRIVE', message='', point=q(-1)))
    M = {'slight_right': 'SLIGHT_RIGHT', 'right': 'RIGHT', 'left': 'LEFT', 'slight_left': 'SLIGHT_LEFT'}
    for i, (_, _, w) in enumerate(p):
        T = w['tags'].get('turn:lanes'); n = next((x for x in ins if x['routeOffsetInMeters'] > cum[i] + 3), None)
        if not T or 'merge' in T or not n: continue
        want = 'RIGHT' if 'RIGHT' in n['maneuver'] else 'LEFT' if 'LEFT' in n['maneuver'] else 'STRAIGHT'
        L = [[M.get(x, 'STRAIGHT') for x in l.split(';')] for l in T.split('|')]
        o = [dict(directions=l, **({'follow': next(x for x in l if want in x)} if any(want in x for x in l) else {})) for l in L]
        if any('follow' in x for x in o): sec.append(dict(sectionType='LANES', startPointIndex=i, endPointIndex=i+1, lanes=o))
    return dict(summary=dict(lengthInMeters=round(cum[-1]), travelTimeInSeconds=round(cum[-1]/20), trafficDelayInSeconds=0), legs=[dict(points=[q(i) for i in range(len(pts))])], guidance=dict(instructions=ins), sections=sec), pts

LAGEN = "()=>JSON.stringify(map.getStyle().layers.filter(l=>!/^w[A-Z]/.test(l.id)).map(l=>[l.id,(l.layout||{}).visibility||'visible',(l.layout||{})['text-pitch-alignment']||'']))"
MEET = """()=>{const o={n:0,wissel:0,max:0,scheef:0,sprong:0,vals:[]};let was=Weg.shown,t0=performance.now(),b0=null;window.__m=o;const f=t=>{if(window.__klaar)return;o.n++;const dt=t-t0;if(dt>o.max)o.max=dt;if(dt>50)o.vals.push(Math.round(dt));t0=t;if(Weg.shown!==was){o.wissel++;was=Weg.shown;}
  if(Weg.shown&&shown){const w=wegSnap(shown);if(!w)o.scheef=99;else{const a=WG.to({lon:shown[0],lat:shown[1]}),b=WG.to({lon:w.p[0],lat:w.p[1]});o.scheef=Math.max(o.scheef,Math.hypot(a[0]-b[0],a[1]-b[1]));}
    if(b0!=null)o.sprong=Math.max(o.sprong,Math.abs(((shownBrg-b0+540)%360)-180)/Math.max(1,dt/16));b0=shownBrg;}requestAnimationFrame(f);};requestAnimationFrame(f);}"""

def main(proef, uit=None):
    data = {'wissel': 'snelweg', 'storing': 'snelweg'}.get(proef, proef); els = json.load(open(HERE + '/weg-%s.json' % data, encoding='utf8'))
    A, pts = antwoord(pad(els['elements'], data == 'stad')); fout = []; d = S.Driver(7); d.fail = None; stand = {'stuk': proef == 'storing', 'n': 0}
    ok = lambda c, t: (print('OK  ' if c else 'FOUT', t), c or fout.append(t))
    with S.sync_playwright() as pw:
        b = pw.chromium.launch(args=os.environ.get('SLUIP_CHROMIUM', '').split())
        c = b.new_context(viewport=dict(width=390, height=844), geolocation=dict(latitude=pts[0][0], longitude=pts[0][1]), permissions=['geolocation']); pg = c.new_page(); js = []
        if os.environ.get('TRAAG'): c.new_cdp_session(pg).send('Emulation.setCPUThrottlingRate', dict(rate=int(os.environ['TRAAG'])))     # nabootsing van een tragere telefoon
        pg.on('pageerror', lambda e: js.append(str(e))); pg.on('console', lambda m: m.type == 'error' and 'wegbeeld' in m.text and js.append(m.text))
        pg.add_init_script("localStorage.setItem('sluip.cfg',%s)" % json.dumps(json.dumps(dict(d.cfg, voice=False, sim=False, rotate=True, mapStyle=os.environ.get('KAART', 'light'), traffic=False, incidents=False, side=False))))
        def h(r):
            u = r.request.url
            if '/routing/' in u: return r.fulfill(json=dict(routes=[A]))
            if 'overpass' in u:
                if r.request.method == 'GET': return r.fulfill(json=dict(elements=[]))
                stand['n'] += 1; return r.fulfill(status=504, body='') if stand['stuk'] else r.fulfill(json=els)
            d.handle(r)
        pg.route('**/*', h); pg.goto(os.environ.get('SLUIP_APP', 'file:///' + HERE.replace('\\', '/') + '/../../index.html')); pg.wait_for_function('()=>pos&&mapReady')
        voor = pg.evaluate(LAGEN)
        pg.evaluate("p=>chooseDest({name:'Testdoel',lat:p[0],lon:p[1]})", list(pts[-1])); pg.wait_for_selector('#go', state='visible'); pg.evaluate('()=>{cfg.sim=true}'); pg.click('#go')
        foto = lambda n: uit and pg.screenshot(path='%s/%s-%s.png' % (uit, proef, n))
        if proef == 'storing':
            pg.wait_for_timeout(5000); ok(not pg.evaluate('Weg.shown') and stand['n'] == 3, 'wegen niet op te halen: gewone kaart blijft, 3 servers geprobeerd'); ok(pg.evaluate("getComputedStyle($('navTop')).display") == 'block', 'navigatie loopt door'); n = stand['n']
            pg.wait_for_timeout(4000); ok(stand['n'] == n, 'niet meteen opnieuw blijven vragen'); stand['stuk'] = False; pg.evaluate('()=>{Weg.wait=0}'); pg.wait_for_function('()=>Weg.shown', timeout=8000); ok(True, 'zodra de wegen er weer zijn komt het wegbeeld vanzelf')
        else: pg.wait_for_function('()=>Weg.shown', timeout=12000); ok(True, 'wegbeeld komt vanzelf in beeld')
        if proef in ('snelweg', 'knooppunt', 'stad'):
            ex = pg.evaluate("()=>{const x=active.ins[0];return x?x.off:0}"); pg.evaluate('o=>{simOff=Math.max(0,o)}', ex - 420 if proef != 'stad' else 0); pg.wait_for_timeout(3500); pg.evaluate(MEET)
            for i in range(9): pg.wait_for_timeout(3000); foto(i)
            m = pg.evaluate('()=>{window.__klaar=1;return window.__m}'); print('    ', {k: (round(v, 1) if isinstance(v, float) else v) for k, v in m.items()}, 'stand', pg.evaluate('[Math.round(curLoc.off),Math.round(active.len),pos.speed]'))
            ok(m['wissel'] == 0, 'geen heen-en-weer springen tussen de beelden'); ok(m['scheef'] < 4, 'pijltje blijft op de rijstrook'); ok(m['sprong'] < 6, 'kaart draait vloeiend mee')
            ok(pg.evaluate("()=>{const r=$('navTop').getBoundingClientRect();return [...document.querySelectorAll('#navTop *')].every(e=>{const q=e.getBoundingClientRect();return !q.width||q.right<=r.right+1&&q.left>=r.left-1;})}"), 'niets steekt buiten het bovenpaneel')
        if proef == 'wissel':
            pg.click('#wegBtn'); pg.wait_for_timeout(700); ok(not pg.evaluate('Weg.shown') and pg.evaluate(LAGEN) == voor, 'knop: gewone kaart precies zoals eerst'); foto('gewoon'); ok(pg.evaluate("getComputedStyle($('v3d')).display") != 'none', '3D-knop is terug')
            pg.click('#wegBtn'); pg.wait_for_timeout(700); ok(pg.evaluate('Weg.shown'), 'knop: terug naar wegbeeld')
            for _ in range(8): pg.evaluate("()=>$('wegBtn').click()")
            pg.wait_for_timeout(1500); ok(pg.evaluate('Weg.shown'), 'acht keer snel tikken gaat goed')
            pg.evaluate("()=>{follow=false;$('recenter').style.display='block'}"); pg.wait_for_timeout(1500); ok(not pg.evaluate('Weg.shown'), 'rondkijken op de kaart toont de gewone kaart'); pg.evaluate("()=>$('recenter').click()"); pg.wait_for_timeout(1800); ok(pg.evaluate('Weg.shown'), 'centreren brengt het wegbeeld terug')
            pg.evaluate("()=>{cfg.mapStyle='dark';applyStyle()}"); pg.wait_for_timeout(5000); ok(pg.evaluate("Weg.shown&&curStyle==='dark'&&document.body.classList.contains('nacht')"), 'van dag naar nacht tijdens de rit'); foto('nacht')
            pg.evaluate('()=>setActive(Object.assign({},active))'); pg.wait_for_timeout(3500); ok(pg.evaluate('Weg.shown&&Weg.rt===active'), 'nieuwe route: wegbeeld gaat mee')
            pg.set_viewport_size(dict(width=375, height=667)); pg.wait_for_timeout(1500); foto('klein')
            ok(pg.evaluate("()=>{const v=['wegBtn','rep','mute','navTop','sheet'].map(i=>[i,$(i).getBoundingClientRect()]).filter(x=>x[1].width);return !v.some(([a,p],i)=>v.some(([c,q],j)=>j>i&&p.left<q.right-1&&q.left<p.right-1&&p.top<q.bottom-1&&q.top<p.bottom-1))}"), 'klein scherm: knoppen en panelen overlappen niet')
            pg.evaluate("()=>{cfg.mapStyle='light';applyStyle()}"); pg.wait_for_timeout(3500); pg.evaluate("()=>stopNav(false)"); pg.wait_for_timeout(1200)
            ok(pg.evaluate(LAGEN) == voor and not pg.evaluate("document.body.classList.contains('weg')") and pg.evaluate('map.getPitch()<=65'), 'stoppen: kaart helemaal terug zoals voor de rit'); ok(pg.evaluate("getComputedStyle($('wegBtn')).display") == 'none', 'knop weg buiten de rit')
        ok(not js, 'geen JS-fouten ' + str(js[:3])); b.close()
    print(proef, 'GOED' if not fout else 'FOUT %s' % fout); return 1 if fout else 0
if __name__ == '__main__': sys.exit(main(*sys.argv[1:]))
