import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { orders } from '../db/db';
import { requireAdmin, requireAuth } from '../middleware/auth';
import { HttpError } from '../middleware/errorHandler';
import { cancelOrder, submitOrder } from '../services/orderService';

const itemSchema = z.object({
  id: z.string().min(1),
  product_id: z.string().min(1),
  qty: z.number().int().positive(),
  unit_price_cents: z.number().int().nonnegative(),
  variant_name: z.string().max(80).nullable().optional(),
  product_name: z.string().max(120).nullable().optional(),
  order_id: z.string().min(1).optional(),
});

const submitBody = z.object({
  id: z.string().min(1),
  placed_by_user_id: z.string().min(1),
  table_number: z.string().max(40).nullable().optional(),
  note: z.string().max(400).nullable().optional(),
  total_cents: z.number().int().nonnegative(),
  service_charge_cents: z.number().int().nonnegative().optional(),
  created_at: z.string().optional(),
  source: z.enum(['tablet', 'online']).optional(),
  items: z.array(itemSchema).min(1),
});

function localDate(d = new Date()): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function rangeFromQuery(query: { date?: string; from?: string; to?: string }): { from: string; to: string } {
  if (query.from && query.to) {
    return { from: `${query.from}T00:00:00.000`, to: nextDay(`${query.to}T00:00:00.000`) };
  }
  const day = query.date ?? localDate();
  return { from: `${day}T00:00:00.000`, to: nextDay(`${day}T00:00:00.000`) };
}

function nextDay(iso: string): string {
  const d = new Date(iso);
  d.setDate(d.getDate() + 1);
  return d.toISOString();
}

export const orderRoutes: FastifyPluginAsync = async (app) => {
  app.post('/api/sync/orders', async (request, reply) => {
    const body = submitBody.parse(request.body);
    const result = submitOrder(body);
    return reply.send({ status: result.status, order: result.order });
  });

  app.get('/api/orders', async (request, reply) => {
    requireAuth(request);
    const query = z
      .object({
        date: z.string().optional(),
        from: z.string().optional(),
        to: z.string().optional(),
      })
      .parse(request.query);
    const range = rangeFromQuery(query);
    return reply.send({ orders: orders.listByDateRange(range.from, range.to) });
  });

  app.patch('/api/orders/:id/cancel', async (request, reply) => {
    const auth = requireAdmin(request);
    const { id } = request.params as { id: string };
    try {
      const order = cancelOrder(id, auth.userId);
      return reply.send({ order });
    } catch (err) {
      throw new HttpError(404, err instanceof Error ? err.message : 'Order not found');
    }
  });
};
