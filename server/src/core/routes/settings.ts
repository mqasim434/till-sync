import fs from 'node:fs';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { settings } from '../db/index';
import { requireAdmin, requireAuth } from '../middleware/auth';
import { getBackupStatus, snapshotDatabase } from '../services/backupService';
import { getPrintDiagnostics, testPrintAll } from '../services/printService';
import { clearPrinterCache } from '../services/windowsPrinter';
import {
  clearBankQr,
  getBankQrPath,
  hasBankQr,
  saveBankQr,
} from '../services/receiptAssets';
import { buildPairingUrl } from '../services/discoveryService';
import { getLanIPv4 } from '../../util/lan';
import { Limits } from '../../validation/limits';

export const settingsPatchBody = z.object({
  restaurant_name: z.string().min(1).max(Limits.restaurantName).optional(),
  contact_phone: z.string().max(Limits.contactPhone).optional(),
  address: z.string().max(Limits.address).optional(),
  customer_printer: z.string().max(Limits.printerName).optional(),
  kitchen_printer: z.string().max(Limits.printerName).optional(),
  tax_bps: z.number().int().min(0).max(5000).optional(),
  currency: z.enum(['PKR', 'USD', 'EUR', 'GBP', 'AED', 'SAR', 'INR']).optional(),
  service_charge_mode: z.enum(['manual', 'fixed']).optional(),
  service_charge_bps: z.number().int().min(0).max(10000).optional(),
  kitchen_print_mode: z.enum(['always', 'when_no_kds', 'never']).optional(),
  kitchen_alert_minutes: z.number().int().min(1).max(120).optional(),
  hall_display_show_minutes: z.number().int().min(1).max(120).optional(),
  hall_display_message: z.string().max(200).optional(),
});

const bankQrBody = z.object({
  image_base64: z.string().min(32).max(4_000_000),
  mime: z.string().max(Limits.userName).optional(),
});

function settingsPayload() {
  const port = Number(process.env.PORT ?? 3000);
  const lanIp = getLanIPv4();
  const hostId = settings.getHostId();
  return {
    ...settings.get(),
    host_id: hostId,
    has_bank_qr: hasBankQr(),
    network: {
      lan_ip: lanIp,
      port,
      host_id: hostId,
      /** Structured pairing payload for QR (legacy ip:port still accepted by clients). */
      pairing: buildPairingUrl(hostId, port, lanIp),
    },
    backup: getBackupStatus(),
  };
}

function parseDataUrl(raw: string): { mime: string; buffer: Buffer } {
  const trimmed = raw.trim();
  const match = /^data:([^;]+);base64,(.+)$/i.exec(trimmed);
  if (match) {
    return { mime: match[1].toLowerCase(), buffer: Buffer.from(match[2], 'base64') };
  }
  return { mime: 'image/png', buffer: Buffer.from(trimmed, 'base64') };
}

export async function settingsRoutes(app: FastifyInstance): Promise<void> {
  app.get('/api/settings', async (request, reply) => {
    requireAuth(request);
    return reply.send(settingsPayload());
  });

  app.patch('/api/settings', async (request, reply) => {
    requireAdmin(request);
    const body = settingsPatchBody.parse(request.body);
    settings.set(body);
    return reply.send(settingsPayload());
  });

  app.get('/api/settings/bank-qr', async (request, reply) => {
    requireAuth(request);
    const file = getBankQrPath();
    if (!file) return reply.status(404).send({ error: 'No bank QR uploaded' });
    const buf = fs.readFileSync(file);
    const ext = file.toLowerCase();
    const type = ext.endsWith('.jpg') || ext.endsWith('.jpeg')
      ? 'image/jpeg'
      : ext.endsWith('.webp')
        ? 'image/webp'
        : 'image/png';
    return reply.type(type).send(buf);
  });

  app.post('/api/settings/bank-qr', async (request, reply) => {
    requireAdmin(request);
    const body = bankQrBody.parse(request.body);
    const parsed = parseDataUrl(body.image_base64);
    const mime = (body.mime ?? parsed.mime).toLowerCase();
    if (!mime.startsWith('image/')) {
      return reply.status(400).send({ error: 'Upload an image file (PNG or JPG)' });
    }
    if (parsed.buffer.length < 64 || parsed.buffer.length > 3_500_000) {
      return reply.status(400).send({ error: 'Image must be between 1KB and ~3MB' });
    }
    saveBankQr(parsed.buffer, mime);
    return reply.send(settingsPayload());
  });

  app.delete('/api/settings/bank-qr', async (request, reply) => {
    requireAdmin(request);
    clearBankQr();
    return reply.send(settingsPayload());
  });

  app.post('/api/settings/backup-now', async (request, reply) => {
    requireAdmin(request);
    const path = snapshotDatabase();
    return reply.send({ ok: true, path, backup: getBackupStatus() });
  });

  app.post('/api/settings/test-print', async (request, reply) => {
    requireAdmin(request);
    clearPrinterCache();
    const result = await testPrintAll();
    if (!result.customer && !result.kitchen) {
      return reply.status(500).send({
        error: result.error ?? 'Test print failed',
        ...result,
      });
    }
    if (result.error) {
      return reply.status(500).send({
        error: result.error,
        ...result,
      });
    }
    return reply.send(result);
  });

  app.get('/api/settings/printers', async (request, reply) => {
    requireAdmin(request);
    return reply.send(await getPrintDiagnostics());
  });
}
