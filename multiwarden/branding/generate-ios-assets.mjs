#!/usr/bin/env node
/**
 * Multiwarden: draws the iOS app's icons and logos into multiwarden/ios/.
 *
 * multiwarden/scripts/apply-branding.py then copies them over Bitwarden's files. The pictures
 * are committed, so this only needs to run again when the Multiwarden artwork changes. It needs
 * Playwright's Chromium (`npm i -g playwright && npx playwright install chromium`).
 *
 *   node multiwarden/branding/generate-ios-assets.mjs
 */
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const out = join(root, "multiwarden/ios");

// The keyhole and the wordmark from the Multiwarden logo (wordmark-source.svg, the same artwork
// as the browser extension and desktop app).
const source = readFileSync(join(here, "wordmark-source.svg"), "utf8");
const paths = [...source.matchAll(/<path[^>]*d="([^"]+)"/g)].map((match) => match[1]);
const keyhole = "M" + paths[0].split(" Z M")[1].replace(/ Z$/, "") + " Z";
const keyholeBox = { x: 13.3, y: 12.76, width: 11.4, height: 20.14 };
const wordmark = paths.slice(1);

const INDIGO_TOP = "#5E5FEB";
const INDIGO_BOTTOM = "#473ECF";

/** The keyhole on its own, for Icon Composer's glyph layer. */
function keyholeSvg(fill = "#ffffff") {
  const { x, y, width, height } = keyholeBox;
  const scale = 27; // about 300 x 540 points on the 1024 point icon canvas
  return `<svg width="${Math.round(width * scale)}" height="${Math.round(height * scale)}" viewBox="${x} ${y} ${width} ${height}" fill="none" xmlns="http://www.w3.org/2000/svg">
<path d="${keyhole}" fill="${fill}"/>
</svg>
`;
}

/** A full-bleed 1024 icon: indigo with the white keyhole, and an optional label. */
function appIconSvg(label) {
  const badge = label
    ? `<rect x="560" y="560" width="400" height="170" rx="28" fill="#ffffff"/>
       <text x="760" y="688" text-anchor="middle" font-family="Helvetica, Arial, sans-serif"
         font-weight="700" font-size="120" fill="${INDIGO_BOTTOM}">${label}</text>`
    : "";
  return `<svg width="1024" height="1024" viewBox="0 0 1024 1024" xmlns="http://www.w3.org/2000/svg">
  <defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="${INDIGO_TOP}"/><stop offset="1" stop-color="${INDIGO_BOTTOM}"/>
  </linearGradient></defs>
  <rect width="1024" height="1024" fill="url(#g)"/>
  <svg x="${512 - 150}" y="${512 - 270}" width="300" height="540"
    viewBox="${keyholeBox.x} ${keyholeBox.y} ${keyholeBox.width} ${keyholeBox.height}">
    <path d="${keyhole}" fill="#ffffff"/>
  </svg>
  ${badge}
</svg>`;
}

/** A transparent 1024 icon with a black keyhole (the action extension's monochrome icon). */
function monochromeSvg(label) {
  const badge = label
    ? `<rect x="560" y="560" width="400" height="170" rx="28" fill="#000000"/>
       <text x="760" y="688" text-anchor="middle" font-family="Helvetica, Arial, sans-serif"
         font-weight="700" font-size="120" fill="#ffffff">${label}</text>`
    : "";
  return `<svg width="1024" height="1024" viewBox="0 0 1024 1024" xmlns="http://www.w3.org/2000/svg">
  <svg x="${512 - 200}" y="${512 - 360}" width="400" height="720"
    viewBox="${keyholeBox.x} ${keyholeBox.y} ${keyholeBox.width} ${keyholeBox.height}">
    <path d="${keyhole}" fill="#000000"/>
  </svg>
  ${badge}
</svg>`;
}

/**
 * The template logo on the launch, landing and registration screens: the keyhole mark and the
 * "Multiwarden" wordmark in white (iOS tints it), fitted into Bitwarden's 282 x 44 logo size.
 */
function logoSvg(scale) {
  const width = 282 * scale;
  const height = 44 * scale;
  const mark = `<path d="${paths[0]}" fill="#ffffff" fill-rule="evenodd"/>`;
  const words = wordmark.map((d) => `<path d="${d}" fill="#ffffff"/>`).join("");
  return `<svg width="${width}" height="${height}" viewBox="-2 -2 331 49" preserveAspectRatio="xMidYMid meet" xmlns="http://www.w3.org/2000/svg">${mark}${words}</svg>`;
}

const pngs = [
  ["Bitwarden/Application/Support/Assets.xcassets/AppIcon.appiconset/Icon-1024.png", appIconSvg(), 1024, 1024],
  ["Bitwarden/Application/Support/Assets.xcassets/AppIcon-Beta.appiconset/AppIcon-Beta.png", appIconSvg("BETA"), 1024, 1024],
  ["Bitwarden/Application/Support/Assets.xcassets/AppIcon-Dev.appiconset/AppIcon-Dev.png", appIconSvg("DEV"), 1024, 1024],
  ["BitwardenWatchApp/Assets.xcassets/AppIcon.appiconset/Icon-1024.png", appIconSvg(), 1024, 1024],
  ["BitwardenWatchApp/Assets.xcassets/AppIcon-Beta.appiconset/AppIcon-Beta.png", appIconSvg("BETA"), 1024, 1024],
  ["BitwardenWatchApp/Assets.xcassets/AppIcon-Dev.appiconset/AppIcon-Dev.png", appIconSvg("DEV"), 1024, 1024],
  ["BitwardenWatchWidgetExtension/Assets.xcassets/AppIcon.appiconset/Icon-1024.png", appIconSvg(), 1024, 1024],
  ["BitwardenActionExtension/Application/Support/Assets.xcassets/AppIcon.appiconset/AppIcon-Monochrome.png", monochromeSvg(), 1024, 1024],
  ["BitwardenActionExtension/Application/Support/Assets.xcassets/AppIcon-Beta.appiconset/AppIcon-Beta-Monochrome.png", monochromeSvg("BETA"), 1024, 1024],
  ["BitwardenActionExtension/Application/Support/Assets.xcassets/AppIcon-Dev.appiconset/AppIcon-Dev-Monochrome.png", monochromeSvg("DEV"), 1024, 1024],
];
for (const folder of [
  "Bitwarden/Application/Support/Assets.xcassets/logoBitwarden.imageset",
  "BitwardenShared/UI/Platform/Application/Support/Images.xcassets/logo.imageset",
]) {
  pngs.push([`${folder}/logo.png`, logoSvg(1), 282, 44]);
  pngs.push([`${folder}/logo@2x.png`, logoSvg(2), 564, 88]);
  pngs.push([`${folder}/logo@3x.png`, logoSvg(3), 846, 132]);
}

const svgs = [
  ["Bitwarden/Application/Support/AppIcon.icon/Assets/Bitwarden shield.svg", keyholeSvg()],
  ["Bitwarden/Application/Support/AppIcon-Beta.icon/Assets/Subtract.svg", keyholeSvg()],
  ["Bitwarden/Application/Support/AppIcon-Dev.icon/Assets/Subtract.svg", keyholeSvg()],
];

for (const [path, svg] of svgs) {
  mkdirSync(dirname(join(out, path)), { recursive: true });
  writeFileSync(join(out, path), svg);
}

const browser = await chromium.launch();
const page = await browser.newPage({ deviceScaleFactor: 1 });
for (const [path, svg, width, height] of pngs) {
  await page.setViewportSize({ width, height });
  await page.setContent(
    `<html><body style="margin:0;background:transparent">${svg}</body></html>`,
  );
  const png = await page.locator("svg").first().screenshot({ omitBackground: true });
  mkdirSync(dirname(join(out, path)), { recursive: true });
  writeFileSync(join(out, path), png);
  console.log(`wrote multiwarden/ios/${path}`);
}
await browser.close();
