// Store-readiness snapshot for Sling Summit.  node tools/asc/status.mjs
import { asc } from './client.mjs';
const APP = '6849858199';
const g = async (p) => { try { return await asc('GET', p); } catch (e) { return { error: e.message.slice(0, 200) }; } };
const v = await g(`/apps/${APP}/appStoreVersions?limit=3`);
console.log('versions', v.data?.map(x => `${x.attributes.versionString} ${x.attributes.appStoreState}`));
const infos = await g(`/apps/${APP}/appInfos`);
console.log('appInfos', infos.data?.map(i => `${i.id} ${i.attributes.appStoreState ?? i.attributes.state} ${i.attributes.appStoreAgeRating}`));
if (v.data?.[0]) { const l = await g(`/appStoreVersions/${v.data[0].id}/appStoreVersionLocalizations`); console.log('locales', l.data?.map(x => x.attributes.locale)); }
const iaps = await g(`/apps/${APP}/inAppPurchasesV2?limit=50`);
console.log('iaps', iaps.data?.map(x => `${x.attributes.productId} ${x.attributes.state}`) ?? iaps.error);
const sg = await g(`/apps/${APP}/subscriptionGroups`);
console.log('sub groups', sg.data?.map(x => x.attributes.referenceName) ?? sg.error);
const gc = await g(`/apps/${APP}/gameCenterDetail`);
console.log('game center', gc.data ? gc.data.id : gc.error);
const pr = await g(`/apps/${APP}/appPriceSchedule`);
console.log('price schedule', pr.data ? 'set' : pr.error);
const ag = await g(`/apps/${APP}/agreements`);
