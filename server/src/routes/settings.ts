import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { settings } from '../db/db';
import { requireAdmin, requireAuth } from '../middleware/auth';
import { getBackupStatus, snapshotDatabase } from '../services/backupService';
import { testPrintAll } from '../services/printService';
import { getLanIPv4 } from '../util/lan';

const patchBody = z.object({
  restaurant_name: z.string().min(1).max(80).optional(),
  customer_printer: z.string().max(200).optional(),
  kitchen_printer: z.string().max(200).optional(),
  tax_bps: z.number().int().min(0).max(5000).optional(),
  currency: z.enum(['PKR', 'USD', 'EUR', 'GBP', 'AED', 'SAR', 'INR']).optional(),
  service_charge_mode: z.enum(['manual', 'fixed']).optional(),
  service_charge_bps: z.number().int().min(0).max(10000).optional(),
});

export async function settingsRoutes(app: FastifyInstance): Promise<void> {
  const port = Number(process.env.PORT ?? 3000);

  app.get('/api/settings', async (request, reply) => {
    requireAuth(request);
    return reply.send({
      ...settings.get(),
      network: {
        lan_ip: getLanIPv4(),
        port,
        pairing: `${getLanIPv4()}:${port}`,
      },
      backup: getBackupStatus(),
    });
  });

  app.patch('/api/settings', async (request, reply) => {
    requireAdmin(request);
    const body = patchBody.parse(request.body);
    return reply.send({ ...settings.set(body) });
  });

  app.post('/api/settings/backup-now', async (request, reply) => {
    requireAdmin(request);
    const path = snapshotDatabase();
    return reply.send({ ok: true, path, backup: getBackupStatus() });
  });

  app.post('/api/settings/test-print', async (request, reply) => {
    requireAdmin(request);
    const result = await testPrintAll();
    return reply.send(result);
  });
}
