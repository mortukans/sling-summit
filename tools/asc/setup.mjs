// One-off App Store Connect setup through the API: bundle id + Game Center capability, and a status check.
//   node tools/asc/setup.mjs
import { asc, BUNDLE_ID } from './client.mjs';

let b = (await asc('GET', `/bundleIds?filter[identifier]=${BUNDLE_ID}`)).data.find((x) => x.attributes.identifier === BUNDLE_ID);
if (!b) {
  b = (await asc('POST', '/bundleIds', { data: { type: 'bundleIds', attributes: { identifier: BUNDLE_ID, name: 'Sling Summit', platform: 'IOS' } } })).data;
  console.log('registered bundle id', b.id);
} else console.log('bundle id exists', b.id);

const caps = (await asc('GET', `/bundleIds/${b.id}/bundleIdCapabilities`)).data.map((c) => c.attributes.capabilityType);
console.log('capabilities:', caps.join(', ') || '(none)');
if (!caps.includes('GAME_CENTER')) {
  await asc('POST', '/bundleIdCapabilities', { data: { type: 'bundleIdCapabilities', attributes: { capabilityType: 'GAME_CENTER' },
    relationships: { bundleId: { data: { type: 'bundleIds', id: b.id } } } } });
  console.log('enabled Game Center');
}
const apps = (await asc('GET', `/apps?filter[bundleId]=${BUNDLE_ID}`)).data;
console.log(apps.length ? `app record: ${apps[0].attributes.name} (${apps[0].id})` : 'no app record yet: create it in App Store Connect (the API cannot)');
