// Internal TestFlight group with access to all builds + the owner as tester; prints build states.
//   node tools/asc/testers.mjs
import { asc, BUNDLE_ID } from './client.mjs';
const app = (await asc('GET', `/apps?filter[bundleId]=${BUNDLE_ID}`)).data[0];
console.log('app', app.attributes.name, app.id);
let groups = (await asc('GET', `/apps/${app.id}/betaGroups`)).data;
let g = groups.find((x) => x.attributes.isInternalGroup);
if (!g) {
  g = (await asc('POST', '/betaGroups', { data: { type: 'betaGroups', attributes: { name: 'Internal', isInternalGroup: true, hasAccessToAllBuilds: true },
    relationships: { app: { data: { type: 'apps', id: app.id } } } } })).data;
  console.log('created group', g.id);
}
const testers = (await asc('GET', `/betaGroups/${g.id}/betaTesters`)).data;
if (!testers.length) {
  // Copy the owner's tester email from another app's internal group (tester ids are per app).
  const other = (await asc('GET', `/betaTesters?limit=5&filter[apps]=6844737939`)).data[0];
  const email = other?.attributes.email;
  if (!email) throw new Error('no tester email found to copy');
  await asc('POST', '/betaTesters', { data: { type: 'betaTesters', attributes: { email, firstName: other.attributes.firstName, lastName: other.attributes.lastName },
    relationships: { betaGroups: { data: [{ type: 'betaGroups', id: g.id }] } } } });
  console.log('added tester');
} else console.log('testers:', testers.length);
const builds = (await asc('GET', `/builds?filter[app]=${app.id}&sort=-uploadedDate&limit=3&include=buildBetaDetail`));
for (const b of builds.data) {
  const d = builds.included?.find((i) => i.id === b.relationships.buildBetaDetail?.data?.id);
  console.log('build', b.attributes.version, b.attributes.processingState, d?.attributes.internalBuildState);
}
