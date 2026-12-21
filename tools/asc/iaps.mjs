// Creates the one-time purchases (No Ads, Starter Pack, 4 gem packs) in App Store Connect.
// Idempotent: re-running skips whatever already exists.   node tools/asc/iaps.mjs
// Prices from design doc § 9.2, base territory Latvia, Apple's equalised price elsewhere.
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { asc } from './client.mjs';

const APP = '6849858199';
const here = path.dirname(fileURLToPath(import.meta.url));
const SHOP_SHOT = path.join(here, '..', '..', 'design-review', '3d-v2-shots', '19_shop.png');
const NOTE = 'Open the app and tap Shop on Home. Gem packs, the Starter Pack and No Ads are listed there. ' +
  'Gems buy Rockets, Magnets, coin bundles and outfits for Pip. Every level can be finished without paying.';
const ITEMS = [
  { productId: 'lv.slingsummit.noads', name: 'No Ads', type: 'NON_CONSUMABLE', price: '4.99',
    title: 'No Ads', desc: 'Removes ads between runs. Bonus videos stay optional.' },
  { productId: 'lv.slingsummit.starter', name: 'Starter Pack', type: 'NON_CONSUMABLE', price: '2.99',
    title: 'Starter Pack', desc: '300 gems, the Mint Racer sled and 3 Rockets.' },
  { productId: 'lv.slingsummit.gems80', name: 'Gems 80', type: 'CONSUMABLE', price: '0.99', title: '80 Gems', desc: 'A handful of gems for boosters and outfits.' },
  { productId: 'lv.slingsummit.gems450', name: 'Gems 450', type: 'CONSUMABLE', price: '4.99', title: '450 Gems', desc: 'A pouch of gems for boosters and outfits.' },
  { productId: 'lv.slingsummit.gems1000', name: 'Gems 1000', type: 'CONSUMABLE', price: '9.99', title: '1,000 Gems', desc: 'A chest of gems for boosters and outfits.' },
  { productId: 'lv.slingsummit.gems2200', name: 'Gems 2200', type: 'CONSUMABLE', price: '19.99', title: '2,200 Gems', desc: 'A mountain of gems for boosters and outfits.' },
];

async function all(p) {
  const out = []; let next = p;
  while (next) {
    const r = await asc('GET', next);
    out.push(...r.data);
    next = r.links?.next ? r.links.next.replace('https://api.appstoreconnect.apple.com/v1', '').replace('https://api.appstoreconnect.apple.com', '') : null;
  }
  return out;
}
const territories = (await all('/territories?limit=200')).map(t => t.id);
const existing = await all(`/apps/${APP}/inAppPurchasesV2?limit=200`);

for (const it of ITEMS) {
  let iap = existing.find(x => x.attributes.productId === it.productId);
  if (!iap) {
    iap = (await asc('POST', '/v2/inAppPurchases', { data: { type: 'inAppPurchases',
      attributes: { name: it.name, productId: it.productId, inAppPurchaseType: it.type, reviewNote: NOTE, familySharable: false },
      relationships: { app: { data: { type: 'apps', id: APP } } } } })).data;
    console.log(it.productId, 'created', iap.id);
  }
  const locs = await all(`/v2/inAppPurchases/${iap.id}/inAppPurchaseLocalizations`);
  if (!locs.some(l => l.attributes.locale === 'en-US')) {
    await asc('POST', '/inAppPurchaseLocalizations', { data: { type: 'inAppPurchaseLocalizations',
      attributes: { locale: 'en-US', name: it.title, description: it.desc }, relationships: { inAppPurchaseV2: { data: { type: 'inAppPurchases', id: iap.id } } } } });
    console.log(it.productId, 'localization added');
  }
  try {
    await asc('POST', '/inAppPurchaseAvailabilities', { data: { type: 'inAppPurchaseAvailabilities', attributes: { availableInNewTerritories: true },
      relationships: { inAppPurchase: { data: { type: 'inAppPurchases', id: iap.id } },
        availableTerritories: { data: territories.map(id => ({ type: 'territories', id })) } } } });
    console.log(it.productId, 'available in', territories.length, 'territories');
  } catch (e) { console.log(it.productId, 'availability:', e.message.slice(0, 160)); }
  let hasPrice = false;
  try { hasPrice = !!(await asc('GET', `/v2/inAppPurchases/${iap.id}/iapPriceSchedule`)).data; } catch { /* none */ }
  if (!hasPrice) {
    const points = await all(`/v2/inAppPurchases/${iap.id}/pricePoints?filter[territory]=LVA&limit=200`);
    const base = points.find(x => x.attributes.customerPrice === it.price);
    if (!base) throw new Error(`no LVA price point ${it.price}`);
    await asc('POST', '/inAppPurchasePriceSchedules', { data: { type: 'inAppPurchasePriceSchedules', relationships: {
        inAppPurchase: { data: { type: 'inAppPurchases', id: iap.id } },
        baseTerritory: { data: { type: 'territories', id: 'LVA' } },
        manualPrices: { data: [{ type: 'inAppPurchasePrices', id: '${p0}' }] } } },
      included: [{ type: 'inAppPurchasePrices', id: '${p0}', attributes: { startDate: null },
        relationships: { inAppPurchasePricePoint: { data: { type: 'inAppPurchasePricePoints', id: base.id } } } }] });
    console.log(it.productId, 'price €' + it.price, '(base Latvia, equalised elsewhere)');
  }
  let shot = null;
  try { shot = (await asc('GET', `/v2/inAppPurchases/${iap.id}/appStoreReviewScreenshot`)).data; } catch { /* none */ }
  if (!shot) {
    const bytes = readFileSync(SHOP_SHOT);
    const res = (await asc('POST', '/inAppPurchaseAppStoreReviewScreenshots', { data: { type: 'inAppPurchaseAppStoreReviewScreenshots',
      attributes: { fileName: 'shop.png', fileSize: bytes.length }, relationships: { inAppPurchaseV2: { data: { type: 'inAppPurchases', id: iap.id } } } } })).data;
    for (const op of res.attributes.uploadOperations) {
      const r = await fetch(op.url, { method: op.method, headers: Object.fromEntries(op.requestHeaders.map(h => [h.name, h.value])), body: bytes.subarray(op.offset, op.offset + op.length) });
      if (!r.ok) throw new Error('upload ' + r.status);
    }
    await asc('PATCH', `/inAppPurchaseAppStoreReviewScreenshots/${res.id}`, { data: { type: 'inAppPurchaseAppStoreReviewScreenshots', id: res.id,
      attributes: { uploaded: true, sourceFileChecksum: createHash('md5').update(bytes).digest('hex') } } });
    console.log(it.productId, 'review screenshot uploaded');
  }
  console.log(it.productId, 'state', (await asc('GET', `/v2/inAppPurchases/${iap.id}`)).data.attributes.state);
}
