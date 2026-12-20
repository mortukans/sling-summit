import { asc, BUNDLE_ID } from './client.mjs';
const b = (await asc('GET', `/bundleIds?filter[identifier]=${BUNDLE_ID}`)).data.find((x) => x.attributes.identifier === BUNDLE_ID);
const caps = (await asc('GET', `/bundleIds/${b.id}/bundleIdCapabilities`)).data.map((c) => c.attributes.capabilityType);
if (!caps.includes('ICLOUD')) {
  await asc('POST', '/bundleIdCapabilities', { data: { type: 'bundleIdCapabilities', attributes: { capabilityType: 'ICLOUD',
    settings: [{ key: 'ICLOUD_VERSION', options: [{ key: 'XCODE_6', enabled: true }] }] },
    relationships: { bundleId: { data: { type: 'bundleIds', id: b.id } } } } });
  console.log('enabled iCloud');
}
console.log((await asc('GET', `/bundleIds/${b.id}/bundleIdCapabilities`)).data.map((c) => c.attributes.capabilityType).join(', '));
