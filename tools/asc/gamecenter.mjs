// Game Center for Sling Summit: enables it on the app and creates one weekly Free Ride leaderboard per world
// (design doc § 5.4: everyone rides the same mountain each ISO week, resets Monday 00:00 UTC).
// Idempotent.   node tools/asc/gamecenter.mjs
import { asc } from './client.mjs';
const APP = '6849858199';
const START = '2026-12-28T00:00:00Z'; // next Monday, 00:00 UTC (matches FreeRideGenerator.weeklySeed)
const BOARDS = [
  { id: 'lv.slingsummit.weekly.frostfield', ref: 'Weekly Free Ride · Frostfield', name: 'Frostfield Hills · This week' },
  { id: 'lv.slingsummit.weekly.pinewood', ref: 'Weekly Free Ride · Pinewood', name: 'Pinewood Pass · This week' },
  { id: 'lv.slingsummit.weekly.aurora', ref: 'Weekly Free Ride · Aurora', name: 'Aurora Ridge · This week' },
];

let gc = null;
try { gc = (await asc('GET', `/apps/${APP}/gameCenterDetail`)).data; } catch { /* none yet */ }
if (!gc) {
  gc = (await asc('POST', '/gameCenterDetails', { data: { type: 'gameCenterDetails', attributes: {},
    relationships: { app: { data: { type: 'apps', id: APP } } } } })).data;
  console.log('Game Center enabled', gc.id);
} else console.log('Game Center already on', gc.id);

const have = (await asc('GET', `/gameCenterDetails/${gc.id}/gameCenterLeaderboards?limit=50`)).data;
for (const b of BOARDS) {
  let lb = have.find(x => x.attributes.vendorIdentifier === b.id);
  if (!lb) {
    lb = (await asc('POST', '/gameCenterLeaderboards', { data: { type: 'gameCenterLeaderboards',
      attributes: { referenceName: b.ref, vendorIdentifier: b.id, defaultFormatter: 'INTEGER', submissionType: 'BEST_SCORE',
        scoreSortType: 'DESC', scoreRangeStart: '0', scoreRangeEnd: '100000',
        recurrenceStartDate: START, recurrenceDuration: 'PT168H', recurrenceRule: 'FREQ=DAILY;INTERVAL=7' },
      relationships: { gameCenterDetail: { data: { type: 'gameCenterDetails', id: gc.id } } } } })).data;
    console.log(b.id, 'created', lb.id);
  }
  const locs = (await asc('GET', `/gameCenterLeaderboards/${lb.id}/localizations`)).data;
  if (!locs.some(l => l.attributes.locale === 'en-US')) {
    await asc('POST', '/gameCenterLeaderboardLocalizations', { data: { type: 'gameCenterLeaderboardLocalizations',
      attributes: { locale: 'en-US', name: b.name, formatterSuffix: ' m', formatterSuffixSingular: ' m' },
      relationships: { gameCenterLeaderboard: { data: { type: 'gameCenterLeaderboards', id: lb.id } } } } });
    console.log(b.id, 'localization added');
  }
}
console.log('leaderboards:', (await asc('GET', `/gameCenterDetails/${gc.id}/gameCenterLeaderboards?limit=50`)).data.map(x => x.attributes.vendorIdentifier).join(', '));
