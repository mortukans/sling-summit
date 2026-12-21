// App Store listing for Sling Summit 1.0.0 (idempotent: PATCHes whatever exists).
//   node tools/asc/listing.mjs   → text, categories, age rating, content rights, review details
// URLs are set only when the site answers, so a dead link never goes to review.
import { asc } from './client.mjs';

const APP = '6849858199';
const VERSION = '1.0.0';
const SITE = 'https://mortukans.github.io/sling-summit';
const LOCALE = 'en-GB';

const SUBTITLE = 'Slingshot sled ride downhill';
const PROMO = 'Pull back the giant slingshot, let go in the green, and ride the mountain. How far can Pip fly this week?';
const KEYWORDS = 'sled,snow,slingshot,launch,ski,tube,downhill,polar bear,winter,arcade,casual,upgrade,distance,mountain';
const DESCRIPTION = `Pull back. Let go. Ride the mountain.

Pip the polar bear cub sits in a snow tube at the top of a giant slingshot. Pull back, release in the green zone for a perfect launch, and steer with one thumb down a 3D mountain full of trees, rocks, ramps and gold coins.

ONE THUMB, BIG AIR
• Slide your thumb to steer around trees, rocks and fences
• Hit ramps for big air and trick landings that give you extra speed
• Boost pads, golden flakes and coin trails on every slope
• Fire a Rocket when you need one more push

30 HAND-MADE LEVELS IN 3 WORLDS
Frostfield Hills, Pinewood Pass and Aurora Ridge, each with its own slopes, weather and sky. Collect three golden flakes in each level and reach the finish flag.

UPGRADE AND FLY FURTHER
Spend the coins from every run on a stronger sling, a faster tube and better grip. Every run goes a little further than the last.

FREE RIDE AND THE WEEKLY MOUNTAIN
An endless ride for your longest distance. Each week everyone rides the same mountain in every world, with Game Center leaderboards to see who went furthest.

DRESS UP PIP
Six sleds from the Classic to the Golden tube, plus hats and scarves from chests and daily rewards.

Every level can be finished without paying. Optional purchases: gem packs, No Ads, a one-time Starter Pack, and the Summit Club subscription (no ads between runs, bonus rewards without videos, 2× Free Ride coins, 50 gems a week and a club sled each season). Summit Club renews automatically, yearly (with a 3-day free trial) or monthly, until you cancel in your Apple Account settings at least 24 hours before renewal.

Terms of Use: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Privacy Policy: ${SITE}/privacy.html`;

const REVIEW_NOTES = `Sling Summit is a one-thumb slingshot sled game. No account or sign-in is needed.

Main flow: first launch plays a short tutorial ride (pull back the sling, let go in the green zone, then slide a thumb left/right to steer). After that, Home → PLAY opens the world map → pick a level → pull and release the sling.

Purchases: Home → Shop (gem packs, Starter Pack lv.slingsummit.starter, No Ads lv.slingsummit.noads). Summit Club subscription (lv.slingsummit.club.yearly with a 3-day free trial, lv.slingsummit.club.monthly): tap the crown on Home. Restore Purchases is in Settings and on the paywall.

Game Center is optional; it is used only for the weekly Free Ride leaderboards (Home → Ranks).`;

const app = (await asc('GET', `/apps/${APP}`)).data;
const siteUp = await fetch(`${SITE}/privacy.html`).then(r => r.ok).catch(() => false) && await fetch(`${SITE}/`).then(r => r.ok).catch(() => false);
console.log('site reachable:', siteUp);

let ver = (await asc('GET', `/apps/${APP}/appStoreVersions?filter[platform]=IOS&limit=5`)).data.find(v => v.attributes.appStoreState === 'PREPARE_FOR_SUBMISSION');
if (ver.attributes.versionString !== VERSION) {
  ver = (await asc('PATCH', `/appStoreVersions/${ver.id}`, { data: { type: 'appStoreVersions', id: ver.id, attributes: { versionString: VERSION } } })).data;
  console.log('version renamed to', VERSION);
}
await asc('PATCH', `/appStoreVersions/${ver.id}`, { data: { type: 'appStoreVersions', id: ver.id,
  attributes: { copyright: '2026 Mārtiņš Mortukāns', releaseType: 'MANUAL' } } });

const vl = (await asc('GET', `/appStoreVersions/${ver.id}/appStoreVersionLocalizations`)).data.find(l => l.attributes.locale === LOCALE);
const vAttrs = { description: DESCRIPTION, keywords: KEYWORDS, promotionalText: PROMO };
if (siteUp) { vAttrs.supportUrl = `${SITE}/`; vAttrs.marketingUrl = `${SITE}/`; }
await asc('PATCH', `/appStoreVersionLocalizations/${vl.id}`, { data: { type: 'appStoreVersionLocalizations', id: vl.id, attributes: vAttrs } });
console.log('version text set:', KEYWORDS.length, 'keyword chars,', DESCRIPTION.length, 'description chars');

const info = (await asc('GET', `/apps/${APP}/appInfos`)).data.find(i => (i.attributes.appStoreState ?? i.attributes.state) !== 'READY_FOR_DISTRIBUTION');
const il = (await asc('GET', `/appInfos/${info.id}/appInfoLocalizations`)).data.find(l => l.attributes.locale === LOCALE);
const iAttrs = { name: 'Sling Summit', subtitle: SUBTITLE };
if (siteUp) iAttrs.privacyPolicyUrl = `${SITE}/privacy.html`;
await asc('PATCH', `/appInfoLocalizations/${il.id}`, { data: { type: 'appInfoLocalizations', id: il.id, attributes: iAttrs } });
await asc('PATCH', `/appInfos/${info.id}`, { data: { type: 'appInfos', id: info.id, relationships: {
  primaryCategory: { data: { type: 'appCategories', id: 'GAMES' } },
  primarySubcategoryOne: { data: { type: 'appCategories', id: 'GAMES_CASUAL' } },
  primarySubcategoryTwo: { data: { type: 'appCategories', id: 'GAMES_ARCADE' } } } } });
console.log('subtitle + categories set (Games › Casual, Arcade)');

// Age rating: cartoon sled game, nothing objectionable → 4+. No ad network in this build (advertising = false).
{
  const decl = (await asc('GET', `/appInfos/${info.id}/ageRatingDeclaration`)).data;
  const skip = ['kidsAgeBand', 'ageRatingOverride', 'ageRatingOverrideV2', 'koreaAgeRatingOverride', 'developerAgeRatingInfoUrl', 'gracRatingClassificationNumber'];
  const attrs = Object.fromEntries(Object.keys(decl.attributes).filter(k => !skip.includes(k)).map(k => [k, 'NONE']));
  for (let t = 0; t < 40; t++) {
    try { await asc('PATCH', `/ageRatingDeclarations/${decl.id}`, { data: { type: 'ageRatingDeclarations', id: decl.id, attributes: attrs } }); console.log('age rating answered (4+)'); break; }
    catch (e) {
      const bools = [...e.message.matchAll(/attribute '(\w+)'\. Expected a BOOLEAN/g)].map(m => m[1]);
      if (!bools.length) { console.log('age rating:', e.message.slice(0, 300)); break; }
      for (const k of bools) attrs[k] = false;
    }
  }
}

try { await asc('PATCH', `/apps/${APP}`, { data: { type: 'apps', id: APP, attributes: { contentRightsDeclaration: 'DOES_NOT_USE_THIRD_PARTY_CONTENT' } } }); console.log('content rights set'); }
catch (e) { console.log('content rights:', e.message.slice(0, 200)); }

const uz = (await asc('GET', '/apps/6816056345/appStoreVersions?limit=1')).data[0];
const contact = (await asc('GET', `/appStoreVersions/${uz.id}/appStoreReviewDetail`)).data.attributes;
const rAttrs = { contactFirstName: contact.contactFirstName, contactLastName: contact.contactLastName, contactPhone: contact.contactPhone,
  contactEmail: contact.contactEmail, demoAccountRequired: false, notes: REVIEW_NOTES };
let rd = null;
try { rd = (await asc('GET', `/appStoreVersions/${ver.id}/appStoreReviewDetail`)).data; } catch { /* none yet */ }
if (rd) await asc('PATCH', `/appStoreReviewDetails/${rd.id}`, { data: { type: 'appStoreReviewDetails', id: rd.id, attributes: rAttrs } });
else await asc('POST', '/appStoreReviewDetails', { data: { type: 'appStoreReviewDetails', attributes: rAttrs, relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: ver.id } } } } });
console.log('review details + notes set');
