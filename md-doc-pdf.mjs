// Markdown normale → PDF A4.
// Uso: node md-doc-pdf.mjs file.md file.pdf stile.css [pagine]
import { readFileSync, writeFileSync, unlinkSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { marked } from 'marked';
import puppeteer from 'puppeteer-core';
import { PDFDocument } from 'pdf-lib';
import { imposeToPages } from './fit-pages.mjs';

const [mdPath, pdfPath, cssPath, rawPages] = process.argv.slice(2);
if (!mdPath || !pdfPath || !cssPath) {
  console.error('Uso: node md-doc-pdf.mjs file.md file.pdf stile.css [pagine]');
  process.exit(1);
}
const maxPages = rawPages ? Number(rawPages) : 0;
if (rawPages && (!Number.isInteger(maxPages) || maxPages < 1)) {
  console.error('-Pagine vuole un intero da 1 in su.');
  process.exit(1);
}

const browsers = [
  'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
  'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
  'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
  'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
];
const executablePath = browsers.find((p) => existsSync(p));
if (!executablePath) {
  console.error('Serve Microsoft Edge o Google Chrome per il PDF documento.');
  process.exit(1);
}

const css = readFileSync(cssPath, 'utf8');
const body = marked.parse(readFileSync(mdPath, 'utf8'));
const base = pathToFileURL(dirname(mdPath) + '/').href;
const html = `<!DOCTYPE html><html><head><meta charset="utf-8"><base href="${base}"><style>${css}</style></head><body>${body}</body></html>`;

const pdfOptions = {
  format: 'A4',
  printBackground: true,
  margin: { top: '16mm', right: '16mm', bottom: '16mm', left: '16mm' },
};

async function pageCount(bytes) {
  const doc = await PDFDocument.load(bytes);
  return doc.getPageCount();
}

const browser = await puppeteer.launch({
  executablePath,
  headless: true,
  args: ['--disable-gpu', '--allow-file-access-from-files'],
});
const tmpHtml = join(dirname(mdPath), `.pdf-src-${process.pid}.html`);
writeFileSync(tmpHtml, html, 'utf8');
try {
  const page = await browser.newPage();
  await page.goto(pathToFileURL(tmpHtml).href, { waitUntil: 'load' });

  async function render(scale) {
    await page.evaluate((zoom) => {
      document.body.style.zoom = String(zoom);
    }, scale);
    const buf = await page.pdf(pdfOptions);
    return { buf, count: await pageCount(buf), scale };
  }

  let chosen = await render(1);
  if (maxPages > 0 && chosen.count > maxPages) {
    let low = 0.45;
    let high = 1;
    let best = null;
    for (let i = 0; i < 8; i++) {
      const mid = (low + high) / 2;
      const attempt = await render(mid);
      if (attempt.count <= maxPages) {
        best = attempt;
        low = mid;
      } else {
        high = mid;
      }
    }
    chosen = best ?? (await render(low));
    if (chosen.count > maxPages) {
      const imposed = await imposeToPages(chosen.buf, maxPages);
      chosen = { buf: imposed.bytes, count: imposed.to, scale: chosen.scale, imposed: true, from: imposed.from };
    }
    const pct = Math.round(chosen.scale * 100);
    if (chosen.imposed) {
      console.log('Testo al ' + pct + '%, poi ' + chosen.from + ' pagine accorpate in ' + maxPages);
    } else {
      const label = chosen.count === 1 ? 'pagina' : 'pagine';
      console.log('Rimpaginato al ' + pct + '%: ' + chosen.count + ' ' + label);
    }
  }

  writeFileSync(pdfPath, chosen.buf);
} finally {
  try {
    unlinkSync(tmpHtml);
  } catch {
    // il file temporaneo può mancare se la scrittura non è partita
  }
  await browser.close();
}
