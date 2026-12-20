import json, sim1000 as S
with S.sync_playwright() as p:
    b=p.chromium.launch(args=["--use-gl=swiftshader","--enable-unsafe-swiftshader"])
    d=S.Driver(7);d.fail=None;base=d.handle
    def h(route):
        if "openchargemap" in route.request.url:
            q=d.dest
            return route.fulfill(json=[{"AddressInfo":{"Title":"Laadplein Test","Latitude":d.start[0],"Longitude":d.start[1]},"StatusTypeID":50,"Connections":[{"ConnectionTypeID":25,"PowerKW":11},{"ConnectionTypeID":33,"PowerKW":150}]},
              {"AddressInfo":{"Title":"Kapotte paal","Latitude":d.start[0],"Longitude":d.start[1]},"StatusTypeID":30,"Connections":[{"ConnectionTypeID":25,"PowerKW":22}]}])
        return base(route)
    pg=b.new_page(viewport={"width":390,"height":844});errs=[];pg.on("pageerror",lambda e:errs.append(str(e)))
    pg.add_init_script("localStorage.setItem('sluip.cfg',%s)"%json.dumps(json.dumps(dict(d.cfg,ocmKey='X'))))
    pg.route("**/*",h);pg.goto(S.APP);pg.wait_for_timeout(1500)
    pg.evaluate("p=>onFix({lat:p[0],lon:p[1],speed:0,heading:null,acc:5,t:Date.now(),sim:true})",list(d.start))
    pg.fill("#q","Hoefkade");pg.wait_for_selector("#res div",timeout=8000);pg.query_selector_all("#res div")[0].click();pg.wait_for_selector("#ev",state="visible",timeout=8000)
    pg.click("#ev");pg.wait_for_selector("#pick [data-p]",timeout=8000);t=pg.inner_text("#pick");print(t);print("OK" if "Type 2" in t and "150 kW" in t and "Kapotte" not in t else "FOUT",errs)
