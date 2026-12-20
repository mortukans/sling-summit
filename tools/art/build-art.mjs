// Builds the app's images from the designer hand-off (handoff/, not in git) into
// app/SlingSummit/Assets.xcassets. Everything visual comes from the designer's SVG:
//  - UI icons, track objects, Pip poses, sleds: inline <svg> icons in design/html, picked by content hash
//  - world backdrops and menu backgrounds: the 393x852 scene <svg> of a screen, cropped
//  - logo + app icon: brand/
// Run: cd tools/art && npm i && node build-art.mjs   (needs Google Chrome installed)
import puppeteer from 'puppeteer-core';
import { mkdirSync, readdirSync, writeFileSync, copyFileSync, existsSync, rmSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';

import { fileURLToPath } from 'node:url';
const ROOT = fileURLToPath(new URL('../../', import.meta.url)).replace(/\\/g, '/');
const H = ROOT + 'handoff/package/SlingSummit-Handoff/';
const HTML = H + 'design/html/';
const CAT = ROOT + 'app/SlingSummit/Assets.xcassets/';
const CHROME = process.env.CHROME ?? 'C:/Program Files/Google/Chrome/Application/chrome.exe';

// name -> [icon hash (8 hex), width in pt]  (rendered @3x)
const ICONS = {
  'icon.coin': ['6d68334f', 30], 'icon.plus': ['03316206', 24], 'icon.gem': ['e8588fab', 30], 'icon.star': ['3b88fb84', 40],
  'icon.star.empty': ['0178b794', 40], 'icon.flake': ['6d3ba07a', 30], 'icon.chest': ['ba03863e', 64], 'icon.trophy': ['2e7598b7', 32],
  'icon.crown': ['e8a7da93', 32], 'icon.play': ['03cd3ca0', 28], 'icon.sling': ['5dcb47a5', 48], 'icon.sled': ['208d1186', 48],
  'icon.income': ['02a59e0e', 48], 'icon.calendar': ['7d9fb1ce', 32], 'icon.hanger': ['3bc5a236', 32], 'icon.shop': ['33f1f180', 32],
  'icon.gear': ['9c68fce6', 32], 'icon.pause': ['747c50d3', 28], 'icon.rocket': ['19ceeafe', 40], 'icon.magnet': ['fc9d9593', 32],
  'icon.map': ['726a7330', 28], 'icon.sound': ['a24fa232', 28], 'icon.music': ['c0c564cd', 28], 'icon.haptic': ['48743caa', 28],
  'icon.globe': ['ebad8d70', 28], 'icon.restore': ['aa846013', 28], 'icon.ad': ['4a7fb3c1', 28], 'icon.share': ['7c1efe0e', 28],
  'icon.home': ['81d848ad', 28], 'icon.back': ['19d9b3af', 28], 'icon.flag': ['fde1afe4', 28], 'icon.close': ['f5933140', 28],
  'icon.info': ['f1936623', 28], 'icon.lock': ['8730aa6d', 28], 'icon.check': ['d7646d81', 28], 'icon.par': ['add71dc0', 28],
  'icon.restart': ['30adf050', 28], 'icon.cleanrun': ['46c55fad', 28], 'icon.sun': ['ab1f754b', 32], 'icon.sunset': ['cbd57041', 32],
  'icon.night': ['a07a8aba', 32], 'icon.hat': ['2f9941d2', 40], 'icon.scarf': ['ea3001e2', 40], 'icon.check.mint': ['294e990d', 28],
  'icon.chest.open': ['120c9884', 96], 'icon.mail': ['c99d265e', 28], 'icon.doc': ['8e637f40', 28], 'icon.info.blue': ['bdd5efe1', 28],
  'icon.wifi.off': ['b1defb2f', 64], 'icon.x.red': ['c3941d07', 28], 'icon.checkmark.dark': ['b967f593', 28],
  // Pip
  'pip.front': ['34641a36', 180], 'pip.beanie': ['280059e2', 180], 'pip.back': ['4cbf64f6', 180], 'pip.tube': ['98bfe65f', 220],
  'pip.avatar': ['4f611773', 64], 'pip.cheer': ['332ee39a', 200], 'pip.sling': ['24d8e246', 220], 'pip.tube.small': ['e000c34c', 120],
  // track objects (billboards in the ride)
  'obj.boostPad': ['5840e273', 120], 'obj.crystalPad': ['d79f9976', 120], 'obj.ramp': ['af5583a5', 120], 'obj.tree': ['265a2cd2', 140],
  'obj.rock': ['9a71acb2', 110], 'obj.snowman': ['a897b785', 110], 'obj.log': ['dba9f653', 160], 'obj.roller': ['502e94ef', 110],
  'obj.coin': ['768e1497', 80], 'obj.flake': ['a48c35aa', 110], 'obj.gem': ['562a896f', 80],
  // sleds (wardrobe + ride tint)
  'sled.classic': ['7ff7b379', 120], 'sled.berry': ['77fbce3c', 120], 'sled.mint': ['d22cf6c6', 120], 'sled.crystal': ['d960c6fb', 120],
  'sled.golden': ['e1ee60e6', 120], 'sled.oak': ['6ce705de', 120],
  // world thumbnails
  'thumb.frostfield': ['ddd5f8e7', 160], 'thumb.pinewood': ['08a0dee8', 160], 'thumb.aurora': ['aaa640d1', 160],
};
// name -> [screen, y0, y1]  scene crops, full width (393 pt), @3x
const SCENES = {
  'bg.ride.frostfield': ['09-Ride-Level', 0, 262], 'bg.ride.pinewood': ['10-Ride-Trick', 0, 262], 'bg.ride.aurora': ['18-Leaderboard', 0, 262],
  'bg.home': ['04-Home', 0, 852, 'nopip'], 'bg.map': ['06-World-map', 0, 852], 'bg.aurora': ['21-Summit-Club-paywall', 0, 852],
  'bg.locked': ['26-Locked-world', 0, 852], 'bg.pinewood': ['27-Loading', 0, 852],
};

const b = await puppeteer.launch({ executablePath: CHROME, headless: true });
const page = await b.newPage(); await page.setViewport({ width: 393, height: 852 });

function imageset(name, pngPath) {
  const dir = CAT + name + '.imageset/';
  if (existsSync(dir)) rmSync(dir, { recursive: true });
  mkdirSync(dir, { recursive: true });
  copyFileSync(pngPath, dir + name + '.png');
  writeFileSync(dir + 'Contents.json', JSON.stringify({ images: [{ idiom: 'universal', filename: name + '.png', scale: '3x' }], info: { author: 'xcode', version: 1 } }, null, 1));
}
async function renderSVG(svg, w, h, out) {
  const q = await b.newPage(); await q.setViewport({ width: Math.ceil(w), height: Math.ceil(h) });
  await q.setContent(`<html><body style="margin:0;background:transparent">${svg}</body></html>`);
  await q.screenshot({ path: out, omitBackground: true, clip: { x: 0, y: 0, width: Math.ceil(w), height: Math.ceil(h) } });
  await q.close();
}

// 1. icons
const want = new Map(Object.entries(ICONS).map(([n, [h, pt]]) => [h, { n, pt }]));
const found = new Map();
for (const f of readdirSync(HTML).filter((f) => /^\d\d-.*\.html$/.test(f))) {
  await page.goto('file:///' + HTML + f, { waitUntil: 'load' });
  const icons = await page.evaluate(() => {
    const defs = [...document.querySelectorAll('svg defs')].map((d) => d.outerHTML).join('');
    return [...document.querySelectorAll('svg')].filter((s) => { const vb = s.getAttribute('viewBox') || ''; return vb && vb !== '0 0 393 852'; })
      .map((s) => ({ vb: s.getAttribute('viewBox'), body: s.innerHTML, defs }));
  });
  for (const ic of icons) {
    const h = createHash('md5').update(ic.vb + ic.body).digest('hex').slice(0, 8);
    if (want.has(h) && !found.has(h)) found.set(h, ic);
  }
}
const tmp = ROOT + 'tools/art/.tmp/'; mkdirSync(tmp, { recursive: true });
for (const [h, { n, pt }] of want) {
  const ic = found.get(h);
  if (!ic) { console.warn('MISSING icon', n, h); continue; }
  const [, , vw, vh] = ic.vb.split(/\s+/).map(Number);
  const W = pt * 3, Hh = Math.round(W * vh / vw);
  await renderSVG(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="${ic.vb}" width="${W}" height="${Hh}">${ic.defs}${ic.body}</svg>`, W, Hh, tmp + n + '.png');
  imageset(n, tmp + n + '.png');
}
// 1b. Pip on every sled: swap the tube gradient colours (nTubeU / nTubeB / nTubeV / nTubeHole)
const TUBE = ['#B4E4FF', '#46ABFF', '#1A6CD4', '#0B3F97', '#062A6B', '#2C80E0'];
const SLEDS = {
  berry: ['#FFC9DB', '#FF5C8E', '#D62F66', '#8E1642', '#5C0A2A', '#E2477A'],
  mint: ['#CCFFEC', '#4DEBB7', '#18B887', '#0B7A5A', '#064A37', '#22C994'],
  crystal: ['#E8D6FF', '#B57CFF', '#7E3FE0', '#4A1FA0', '#2C0F66', '#8F52EB'],
  golden: ['#FFF3B5', '#FFD24D', '#F0A000', '#A86400', '#6B3E00', '#F2B21E'],
  oak: ['#F2CC9A', '#C98A4B', '#9A5F2A', '#5E3714', '#3A200A', '#A86A33'],
};
for (const [base, hash, pt] of [['pip.back', '4cbf64f6', 180], ['pip.tube', '98bfe65f', 220]]) {
  const ic = found.get(hash); if (!ic) continue;
  const [, , vw, vh] = ic.vb.split(/\s+/).map(Number);
  const W = pt * 3, Hh = Math.round(W * vh / vw);
  for (const [sled, cols] of Object.entries(SLEDS)) {
    let svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${ic.vb}" width="${W}" height="${Hh}">${ic.defs}${ic.body}</svg>`;
    TUBE.forEach((c, i) => { svg = svg.split(c).join(cols[i]).split(c.toLowerCase()).join(cols[i]); });
    const n = `${base}.${sled}`;
    await renderSVG(svg, W, Hh, tmp + n + '.png');
    imageset(n, tmp + n + '.png');
  }
}
// 2. scenes
for (const [n, [screen, y0, y1, opt]] of Object.entries(SCENES)) {
  await page.goto('file:///' + HTML + screen + '.html', { waitUntil: 'load' });
  const svg = await page.evaluate((y0, y1, opt) => {
    const s = [...document.querySelectorAll('svg')].find((s) => s.getAttribute('viewBox') === '0 0 393 852');
    const c = s.cloneNode(true);
    if (opt === 'nopip') { // drop the node right after the <!--PIP--> comment
      const kids = [...c.childNodes]; const i = kids.findIndex((k) => k.nodeType === 8 && /PIP/.test(k.data));
      if (i >= 0) { let j = i + 1; while (kids[j] && kids[j].nodeType !== 1) j++; kids[j]?.remove(); }
    }
    const defs = [...document.querySelectorAll('svg defs')].map((d) => d.outerHTML).join('');
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 ${y0} 393 ${y1 - y0}" width="${393 * 3}" height="${(y1 - y0) * 3}" preserveAspectRatio="xMidYMin slice">${defs}${c.innerHTML}</svg>`;
  }, y0, y1, opt);
  await renderSVG(svg, 393 * 3, (y1 - y0) * 3, tmp + n + '.png');
  imageset(n, tmp + n + '.png');
}
// 3. brand
imageset('logo', H + 'brand/logo.png');
const ai = CAT + 'AppIcon.appiconset/';
if (existsSync(ai)) rmSync(ai, { recursive: true });
mkdirSync(ai, { recursive: true });
copyFileSync(H + 'brand/app-icon-1024.png', ai + 'AppIcon.png');
writeFileSync(ai + 'Contents.json', JSON.stringify({ images: [{ filename: 'AppIcon.png', idiom: 'universal', platform: 'ios', size: '1024x1024' }], info: { author: 'xcode', version: 1 } }, null, 1));
writeFileSync(CAT + 'Contents.json', JSON.stringify({ info: { author: 'xcode', version: 1 } }, null, 1));
console.log('icons', found.size, '/', want.size, 'scenes', Object.keys(SCENES).length);
await b.close();
