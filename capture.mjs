import puppeteer from 'puppeteer';
import { fileURLToPath } from 'url';
import path from 'path';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const htmlPath = `file://${path.join(__dirname, 'screenshots.html')}`;
const outDir = path.join(__dirname, 'screenshots');

const screens = [
  'Splash Screen',
  'Install Gate',
  'Live — Awake',
  'Live — Critical Alert',
  'Live — No Face',
  'History',
  'Settings',
  'Contact Modal',
];

const filenames = [
  '01-splash',
  '02-install-gate',
  '03-live-awake',
  '04-live-critical',
  '05-live-no-face',
  '06-history',
  '07-settings',
  '08-contact-modal',
];

(async () => {
  const browser = await puppeteer.launch({ headless: true });
  const page = await browser.newPage();
  await page.setViewport({ width: 1920, height: 1200, deviceScaleFactor: 3 });
  await page.goto(htmlPath, { waitUntil: 'networkidle0', timeout: 15000 });

  // Wait for fonts to load
  await page.evaluateHandle('document.fonts.ready');
  await new Promise(r => setTimeout(r, 1000));

  const phones = await page.$$('.phone');
  console.log(`Found ${phones.length} phone mockups`);

  for (let i = 0; i < phones.length; i++) {
    const filename = `${outDir}/${filenames[i]}.png`;
    await phones[i].screenshot({ path: filename, type: 'png' });
    console.log(`Saved: ${filename} (${screens[i]})`);
  }

  await browser.close();
  console.log('\nDone! All screenshots saved to ./screenshots/');
})();
