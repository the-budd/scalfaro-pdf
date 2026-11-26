// Se un PDF ha più di N pagine, le riduce e le accorpa su N fogli A4.
// Uso: node fit-pages.mjs file.pdf N
import { readFileSync, writeFileSync } from 'node:fs';
import { PDFDocument } from 'pdf-lib';

const A4 = [595.28, 841.89];

export async function imposeToPages(bytes, maxPages) {
  const src = await PDFDocument.load(bytes);
  const total = src.getPageCount();
  if (total <= maxPages) {
    return { bytes, from: total, to: total, mode: 'ok' };
  }

  const perSheet = Math.ceil(total / maxPages);
  const cols = Math.ceil(Math.sqrt(perSheet));
  const rows = Math.ceil(perSheet / cols);
  const out = await PDFDocument.create();
  const srcPages = src.getPages();

  for (let sheet = 0; sheet < maxPages; sheet++) {
    const page = out.addPage(A4);
    const cellW = A4[0] / cols;
    const cellH = A4[1] / rows;
    for (let i = 0; i < perSheet; i++) {
      const index = sheet * perSheet + i;
      if (index >= total) break;
      const embedded = await out.embedPage(srcPages[index]);
      const col = i % cols;
      const row = Math.floor(i / cols);
      const scale = Math.min(cellW / embedded.width, cellH / embedded.height) * 0.96;
      const w = embedded.width * scale;
      const h = embedded.height * scale;
      const x = col * cellW + (cellW - w) / 2;
      const y = A4[1] - (row + 1) * cellH + (cellH - h) / 2;
      page.drawPage(embedded, { x, y, width: w, height: h });
    }
  }

  return { bytes: await out.save(), from: total, to: maxPages, mode: 'impose' };
}

const isCli = process.argv[1] && process.argv[1].endsWith('fit-pages.mjs');
if (isCli) {
  const [pdfPath, rawPages] = process.argv.slice(2);
  const maxPages = Number(rawPages);
  if (!pdfPath || !Number.isInteger(maxPages) || maxPages < 1) {
    console.error('Uso: node fit-pages.mjs file.pdf N');
    process.exit(1);
  }
  const result = await imposeToPages(readFileSync(pdfPath), maxPages);
  if (result.mode === 'impose') {
    writeFileSync(pdfPath, result.bytes);
    console.log(result.from + ' pagine ridotte e accorpate in ' + result.to);
  } else {
    console.log(result.from + ' pagine, gia entro ' + maxPages);
  }
}
