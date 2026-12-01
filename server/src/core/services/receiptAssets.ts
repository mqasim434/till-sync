import fs from 'node:fs';
import path from 'node:path';
import { PNG } from 'pngjs';

const rootDir = path.resolve(__dirname, '../../..');
const dataDir = path.resolve(rootDir, 'data');
const receiptDir = path.join(dataDir, 'receipt');

export const RECEIPT_LOGO_CANDIDATES = [
  path.join(rootDir, 'assets', 'logo-transparent.png'),
  path.join(rootDir, 'assets', 'logo.png'),
  path.join(rootDir, 'assets', 'logo.jpg'),
  path.join(rootDir, 'assets', 'logo.jpeg'),
];

export const BANK_QR_BASENAME = 'bank-qr';

export function ensureReceiptDirs(): void {
  fs.mkdirSync(receiptDir, { recursive: true });
  fs.mkdirSync(path.join(rootDir, 'assets'), { recursive: true });
}

export function getReceiptLogoPath(): string | null {
  for (const candidate of RECEIPT_LOGO_CANDIDATES) {
    if (fs.existsSync(candidate)) return candidate;
  }
  return null;
}

/**
 * Load receipt logo and scale to `scale` (1 = 100%). Returns PNG buffer for printImageBuffer.
 */
export function getReceiptLogoBuffer(scale = 0.6): Buffer | null {
  const logoPath = getReceiptLogoPath();
  if (!logoPath || !logoPath.toLowerCase().endsWith('.png')) return null;
  try {
    const raw = fs.readFileSync(logoPath);
    const src = PNG.sync.read(raw);
    const width = Math.max(1, Math.round(src.width * scale));
    const height = Math.max(1, Math.round(src.height * scale));
    if (width === src.width && height === src.height) {
      return raw;
    }
    const dst = new PNG({ width, height });
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const sx = Math.min(src.width - 1, Math.floor((x / width) * src.width));
        const sy = Math.min(src.height - 1, Math.floor((y / height) * src.height));
        const si = (src.width * sy + sx) << 2;
        const di = (width * y + x) << 2;
        dst.data[di] = src.data[si];
        dst.data[di + 1] = src.data[si + 1];
        dst.data[di + 2] = src.data[si + 2];
        dst.data[di + 3] = src.data[si + 3];
      }
    }
    return PNG.sync.write(dst);
  } catch (err) {
    console.warn('[print] logo resize failed:', err);
    return null;
  }
}

export function getBankQrPath(): string | null {
  ensureReceiptDirs();
  for (const ext of ['.png', '.jpg', '.jpeg', '.webp']) {
    const file = path.join(receiptDir, `${BANK_QR_BASENAME}${ext}`);
    if (fs.existsSync(file)) return file;
  }
  return null;
}

/**
 * Thermal printers need a PNG raster. Scale to ~200px so it scans easily
 * without dominating the 80mm receipt (full width ≈ 384–576 dots).
 */
export function getBankQrPrintBuffer(maxWidth = 200): Buffer | null {
  const file = getBankQrPath();
  if (!file) return null;
  if (!file.toLowerCase().endsWith('.png')) {
    console.warn(
      '[print] bank QR is not PNG (thermal print needs PNG). Re-upload the QR from Settings.',
    );
    return null;
  }
  try {
    const raw = fs.readFileSync(file);
    const src = PNG.sync.read(raw);
    if (src.width === maxWidth) return raw;
    const scale = maxWidth / src.width;
    const width = Math.max(1, Math.round(src.width * scale));
    const height = Math.max(1, Math.round(src.height * scale));
    const dst = new PNG({ width, height });
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const sx = Math.min(src.width - 1, Math.floor((x / width) * src.width));
        const sy = Math.min(src.height - 1, Math.floor((y / height) * src.height));
        const si = (src.width * sy + sx) << 2;
        const di = (width * y + x) << 2;
        dst.data[di] = src.data[si];
        dst.data[di + 1] = src.data[si + 1];
        dst.data[di + 2] = src.data[si + 2];
        dst.data[di + 3] = src.data[si + 3];
      }
    }
    return PNG.sync.write(dst);
  } catch (err) {
    console.warn('[print] bank QR load failed:', err);
    return null;
  }
}

export function hasBankQr(): boolean {
  return getBankQrPath() != null;
}

export function clearBankQr(): void {
  ensureReceiptDirs();
  for (const ext of ['.png', '.jpg', '.jpeg', '.webp']) {
    const file = path.join(receiptDir, `${BANK_QR_BASENAME}${ext}`);
    if (fs.existsSync(file)) fs.unlinkSync(file);
  }
}

/** Always store as PNG — node-thermal-printer rasterizes PNG only. */
export function saveBankQr(buffer: Buffer, _mime: string): string {
  ensureReceiptDirs();
  clearBankQr();
  const dest = path.join(receiptDir, `${BANK_QR_BASENAME}.png`);
  // If client already sent PNG, write as-is. Otherwise still write bytes under .png
  // (client converts JPG/WEBP → PNG before upload).
  fs.writeFileSync(dest, buffer);
  return dest;
}

/** Word-wrap for 80mm (48-char) printers. */
export function wrapLine(text: string, width = 48): string[] {
  const cleaned = text.replace(/\s+/g, ' ').trim();
  if (!cleaned) return [];
  if (cleaned.length <= width) return [cleaned];
  const words = cleaned.split(' ');
  const lines: string[] = [];
  let current = '';
  for (const word of words) {
    if (!current) {
      if (word.length <= width) current = word;
      else {
        for (let i = 0; i < word.length; i += width) lines.push(word.slice(i, i + width));
      }
      continue;
    }
    if (`${current} ${word}`.length <= width) {
      current = `${current} ${word}`;
    } else {
      lines.push(current);
      current = word.length <= width ? word : '';
      if (word.length > width) {
        for (let i = 0; i < word.length; i += width) {
          const chunk = word.slice(i, i + width);
          if (i + width >= word.length) current = chunk;
          else lines.push(chunk);
        }
      }
    }
  }
  if (current) lines.push(current);
  return lines;
}
