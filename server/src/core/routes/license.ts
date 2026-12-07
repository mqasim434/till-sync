import type { FastifyPluginAsync } from 'fastify';
import { devices } from '../db';
import {
  activateLicense,
  getLicenseSummary,
  getModulesCatalog,
} from '../license/licenseService';
import { requireAdmin } from '../middleware/auth';
import { HttpError } from '../middleware/errorHandler';
import { revokeDisplayForDevice } from '../../modules/hall_display/service';

export const licenseRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/license', async (_request, reply) => {
    return reply.send(getLicenseSummary(devices.countActive()));
  });

  app.post('/api/license', async (request, reply) => {
    requireAdmin(request);
    const body = request.body;
    const raw =
      body && typeof body === 'object' && 'license' in (body as object)
        ? (body as { license: unknown }).license
        : body;
    const result = activateLicense(raw);
    if (!result.ok) {
      throw new HttpError(400, result.error);
    }
    return reply.send({
      ok: true,
      state: result.state,
      modules: result.modules,
      restart_required: result.restart_required,
      license: getLicenseSummary(devices.countActive()),
    });
  });

  app.get('/api/modules', async (_request, reply) => {
    return reply.send({ modules: getModulesCatalog() });
  });

  app.get('/api/devices', async (request, reply) => {
    requireAdmin(request);
    return reply.send({
      devices: devices.list().map((d) => ({
        device_id: d.device_id,
        app: d.app,
        name: d.name,
        user_id: d.user_id,
        first_seen: d.first_seen,
        last_seen: d.last_seen,
        revoked: d.revoked === 1,
      })),
    });
  });

  app.post('/api/devices/:id/revoke', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const ok = devices.revoke(id);
    if (!ok) throw new HttpError(404, 'Device not found');
    revokeDisplayForDevice(id);
    return reply.send({ ok: true });
  });
};
