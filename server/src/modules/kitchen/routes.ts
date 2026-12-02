import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { db } from '../../core/db/connection';
import { requireKitchenAccess } from '../../core/middleware/auth';
import { HttpError } from '../../core/middleware/errorHandler';
import { broadcast } from '../../core/ws/broadcast';
import type { KitchenStatus } from '../../types';
import { isKitchenStatus } from './db';
import { listKitchenTickets, setKitchenStatus } from './service';

const patchBody = z.object({
  status: z.enum(['queued', 'preparing', 'ready', 'served']),
});

function emitKitchen(ticket: {
  id: string;
  kitchen_status: KitchenStatus;
  display_no?: number | null;
}) {
  broadcast({
    type: 'order.kitchen',
    order_id: ticket.id,
    kitchen_status: ticket.kitchen_status,
    display_no: ticket.display_no ?? null,
    at: new Date().toISOString(),
  });
}

function listStations(): string[] {
  const rows = db
    .prepare(
      `SELECT DISTINCT station AS s FROM categories
       WHERE station IS NOT NULL AND trim(station) != ''
       ORDER BY station COLLATE NOCASE`,
    )
    .all() as Array<{ s: string }>;
  return rows.map((r) => r.s);
}

export const kitchenRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/kitchen/tickets', async (request, reply) => {
    requireKitchenAccess(request);
    const q = request.query as { station?: string };
    const tickets = listKitchenTickets(q.station);
    return reply.send({ tickets });
  });

  app.get('/api/kitchen/stations', async (request, reply) => {
    requireKitchenAccess(request);
    return reply.send({ stations: listStations() });
  });

  app.patch('/api/kitchen/tickets/:orderId', async (request, reply) => {
    const auth = requireKitchenAccess(request);
    const { orderId } = request.params as { orderId: string };
    const body = patchBody.parse(request.body);
    if (!isKitchenStatus(body.status)) {
      throw new HttpError(400, 'Invalid kitchen status');
    }
    const ticket = setKitchenStatus(orderId, body.status, auth.userId);
    if (!ticket) {
      throw new HttpError(
        400,
        'Order not found or status change not allowed (one step forward or back only)',
      );
    }
    emitKitchen(ticket);
    broadcast({ type: 'order.updated', order: ticket });
    return reply.send({ ticket });
  });
};
