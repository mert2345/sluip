// Rooktest voor de webapp van Sluip (index.html).
// Laadt de pagina in een headless browser op telefoonformaat en controleert dat ze zonder
// JavaScript-fouten opstart en dat de belangrijkste onderdelen er zijn en reageren.
// Er wordt geen API-sleutel gebruikt en er gaan geen aanvragen naar TomTom of andere betaalde diensten:
// alles behalve de pagina zelf, de kaartbibliotheek, de lettertypen en de gratis kaarttegels wordt tegengehouden.
// Dit is een rooktest: hij bewijst niet dat navigeren, routes of CarPlay goed werken.
import { chromium } from 'playwright';
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const offlineLib = process.env.SLUIP_TEST_MAPLIBRE_DIR || ''; // alleen voor proefdraaien zonder internet
const types = { '.html': 'text/html; charset=utf-8', '.json': 'application/json', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.svg': 'image/svg+xml' };

const server = http.createServer((req, res) => {
  const rel = decodeURIComponent(new URL(req.url, 'http://x').pathname).replace(/^\/sluip\//, '/');
  const file = path.normalize(path.join(root, rel === '/' ? 'index.html' : rel));
  if (!file.startsWith(root + path.sep) || file.includes(path.sep + '.git') || !fs.existsSync(file) || fs.statSync(file).isDirectory()) { res.writeHead(404); res.end(); return; }
  res.writeHead(200, { 'content-type': types[path.extname(file)] || 'application/octet-stream' });
  fs.createReadStream(file).pipe(res);
});
await new Promise(r => server.listen(0, '127.0.0.1', r));
const base = `http://127.0.0.1:${server.address().port}/sluip/`;

const fouten = [];
const meld = (m) => { fouten.push(m); console.log('FOUT: ' + m); };
const browser = await chromium.launch();
const ctx = await browser.newContext({
  viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true, locale: 'nl-NL',
  geolocation: { latitude: 52.0705, longitude: 4.3007 }, permissions: ['geolocation'],
});
const page = await ctx.newPage();
const tegengehouden = new Set();
await page.route('**/*', (route) => {
  const u = new URL(route.request().url());
  if (u.hostname === '127.0.0.1') return route.continue();
  if (u.hostname === 'cdnjs.cloudflare.com') {
    if (offlineLib) {
      const f = path.join(offlineLib, path.basename(u.pathname).replace('.min.', '.'));
      if (fs.existsSync(f)) return route.fulfill({ path: f, headers: { 'access-control-allow-origin': '*' } });
    }
    return route.continue();
  }
  if (u.hostname === 'fonts.googleapis.com' || u.hostname === 'fonts.gstatic.com') return offlineLib ? route.abort() : route.continue();
  // De gratis kaarttegels mogen wel laden: zo ziet de test ook of de beveiligingsregel (CSP) de kaart niet blokkeert.
  if (u.hostname === 'tiles.openfreemap.org') return offlineLib ? route.abort() : route.continue();
  tegengehouden.add(u.hostname);
  return route.abort();
});
page.on('pageerror', (e) => meld('JavaScript-fout op de pagina: ' + String(e && e.message || e).slice(0, 300)));
// Elke overtreding van de beveiligingsregel (CSP) telt als fout: dan blokkeert de pagina iets wat ze zelf nodig heeft.
await page.exposeFunction('__cspFout', (d) => meld('de beveiligingsregel (CSP) blokkeert ' + d));
await page.addInitScript(() => {
  document.addEventListener('securitypolicyviolation', (e) => window.__cspFout(e.effectiveDirective + ' voor ' + String(e.blockedURI).slice(0, 120)));
});
page.on('dialog', (d) => d.dismiss().catch(() => {}));

const zichtbaar = (sel) => page.evaluate((s) => {
  const el = document.querySelector(s); if (!el) return null;
  const cs = getComputedStyle(el), r = el.getBoundingClientRect();
  return cs.display !== 'none' && cs.visibility !== 'hidden' && r.width > 0 && r.height > 0 && r.bottom > 0 && r.top < innerHeight;
}, sel);

try {
  await page.goto(base, { waitUntil: 'load', timeout: 60000 });
  await page.waitForTimeout(4000);

  if (!(await page.evaluate(() => typeof window.maplibregl === 'object' && !!window.maplibregl.Map))) meld('de kaartbibliotheek (maplibre-gl) is niet geladen');
  for (const id of ['map', 'q', 'gear', 'modal', 'key', 'sheet', 'navTop', 'gps', 'recenter']) {
    if (!(await page.$('#' + id))) meld('onderdeel #' + id + ' ontbreekt');
  }
  if (!(await page.$('#map canvas'))) meld('de kaart is niet getekend (geen canvas in #map)');
  if (!(await page.$('meta[http-equiv="Content-Security-Policy"]'))) meld('de Content-Security-Policy ontbreekt');
  if (await page.evaluate(() => { const k = document.querySelector('#key'); return !k || k.type !== 'password'; })) meld('het veld voor de API-sleutel is geen wachtwoordveld meer');

  // Bronvermelding van een kaartbron mag geen eigen HTML op de pagina zetten (GHSA-jrc7-96c5-q579); tekst en https-links blijven.
  const bron = await page.evaluate(async () => {
    /* global map */
    for (let i = 0; i < 40 && !map.isStyleLoaded(); i++) await new Promise((r) => setTimeout(r, 250));
    map.addSource('proef', { type: 'geojson', data: { type: 'FeatureCollection', features: [] }, attribution: '<b>Proefbron</b> <a href="https://example.org/">link</a>' });
    map.addLayer({ id: 'proef', type: 'circle', source: 'proef' });
    await new Promise((r) => setTimeout(r, 1500));
    const el = document.querySelector('.maplibregl-ctrl-attrib-inner');
    return { tekst: el.textContent, vet: !!el.querySelector('b'), link: !!el.querySelector('a[href="https://example.org/"]') };
  });
  if (bron.vet) meld('de bronvermelding laat HTML van buiten door');
  if (!bron.tekst.includes('Proefbron') || !bron.link) meld('de bronvermelding van de kaart ontbreekt of mist haar links');

  // Zonder sleutel hoort de app om de instellingen te vragen of ze te kunnen openen.
  if (!(await zichtbaar('#modal'))) {
    if (await zichtbaar('#gear')) { await page.click('#gear'); await page.waitForTimeout(800); }
    if (!(await zichtbaar('#modal'))) meld('de instellingen gaan niet open');
  }
  // Instellingen weer sluiten als dat kan, en het zoekveld proberen.
  await page.keyboard.press('Escape'); await page.waitForTimeout(300);
  if (await zichtbaar('#q')) {
    await page.fill('#q', 'Den Haag Centraal');
    await page.waitForTimeout(1500);
    await page.keyboard.press('Enter');
    await page.waitForTimeout(1500);
  }
} catch (e) {
  meld('de test zelf liep vast: ' + String(e && e.message || e).slice(0, 300));
}

await browser.close();
server.close();
console.log('Tegengehouden hosts (verwacht, er gaat niets naar buiten): ' + ([...tegengehouden].sort().join(', ') || 'geen'));
if (fouten.length) { console.log(`\nRooktest MISLUKT: ${fouten.length} fout(en).`); process.exit(1); }
console.log('\nRooktest geslaagd.');
