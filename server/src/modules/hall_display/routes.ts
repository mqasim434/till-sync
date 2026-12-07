import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { requireAdmin } from '../../core/middleware/auth';
import { HttpError } from '../../core/middleware/errorHandler';
import {
  createDisplayPairingCode,
  getDisplayQueue,
  pairDisplay,
  requireDisplayToken,
} from './service';

const pairBody = z.object({
  code: z.string().min(4).max(12),
  device_id: z.string().min(8).max(128),
  name: z.string().max(80).optional(),
});

function displayTokenFromRequest(request: {
  headers: Record<string, unknown>;
}): string | undefined {
  const header = request.headers['x-display-token'];
  if (typeof header === 'string') return header;
  if (Array.isArray(header) && typeof header[0] === 'string') return header[0];
  return undefined;
}

export const hallDisplayRoutes: FastifyPluginAsync = async (app) => {
  /** Admin: mint a one-time 6-digit / QR pairing code for a hall display. */
  app.post('/api/display/pairing-codes', async (request, reply) => {
    requireAdmin(request);
    const created = createDisplayPairingCode();
    return reply.send(created);
  });

  /** TV: exchange pairing code for a long-lived display token. */
  app.post('/api/display/pair', async (request, reply) => {
    const body = pairBody.parse(request.body);
    const result = pairDisplay({
      code: body.code,
      deviceId: body.device_id,
      name: body.name,
    });
    if (!result.ok) {
      throw new HttpError(result.status, result.error);
    }
    return reply.send({
      token: result.token,
      device_id: result.device_id,
    });
  });

  /** Privacy-safe queue for the hall display. */
  app.get('/api/display/queue', async (request, reply) => {
    const auth = requireDisplayToken(displayTokenFromRequest(request));
    if (!auth.ok) {
      throw new HttpError(401, auth.error);
    }
    return reply.send(getDisplayQueue());
  });
};
