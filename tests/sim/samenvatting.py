"""Telt de uitkomsten van sim1000.py op. Gebruik: python samenvatting.py uit1.jsonl uit2.jsonl ..."""
import collections, json, sys

rs = [json.loads(l) for f in sys.argv[1:] for l in open(f, encoding="utf-8")]
rs = list({r["seed"]: r for r in rs}.values())     # opnieuw gereden bestuurder: de laatste uitslag telt
soort, vb = collections.Counter(), {}
for r in rs:
    for k in {i["kind"] for i in r["issues"]} | ({"JS-FOUT"} if r["errors"] else set()):
        soort[k] += 1
        vb.setdefault(k, []).append((r["seed"], r["errors"][0] if k == "JS-FOUT" else next(i["detail"] + " [" + i["step"] + "]" for i in r["issues"] if i["kind"] == k)))
print(len(rs), "bestuurders,", len({r["seed"] for r in rs}), "verschillend,", sum(1 for r in rs if not r["issues"] and not r["errors"]), "zonder bevinding, gemiddeld", round(sum(r["calls"]["route"] for r in rs) / max(1, len(rs)), 1), "routeaanvragen")
for k, n in soort.most_common():
    print("\n%s: %d" % (k, n))
    for s, t in vb[k][:6]: print("  #%d %s" % (s, t))
