import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { businessDays, orders } from '../db/db';
import { requireAdmin, requireAuth } from '../middleware/auth';
import { HttpError } from '../middleware/errorHandler';
import {
  cancelOrder,
  applyOrderServiceCharge,
  markOrderPaid,
  submitOrder,
  updateOrder,
} from '../services/orderService';
import { Limits } from '../validation/limits';
import { broadcast } from '../ws/broadcast';

const itemSchema = z.object({
  id: z.string().min(1),
  product_id: z.string().min(1),
  qty: z.number().int().positive(),
  unit_price_cents: z.number().int().nonnegative(),
  variant_name: z.string().max(Limits.variantName).nullable().optional(),
  product_name: z.string().max(Limits.productName).nullable().optional(),
  order_id: z.string().min(1).optional(),
});

export const orderSubmitBody = z.object({
  id: z.string().min(1),
  placed_by_user_id: z.string().min(1),
  table_number: z.string().max(Limits.tableNumber).nullable().optional(),
  table_id: z.string().min(1).nullable().optional(),
  note: z.string().max(Limits.orderNote).nullable().optional(),
  total_cents: z.number().int().nonnegative(),
  service_charge_cents: z.number().int().nonnegative().optional(),
  created_at: z.string().optional(),
  source: z.enum(['tablet', 'online']).optional(),
  order_type: z.enum(['dine_in', 'takeaway', 'delivery']).optional(),
  items: z.array(itemSchema).min(1),
});

export const orderUpdateBody = z.object({
  table_number: z.string().max(Limits.tableNumber).nullable().optional(),
  table_id: z.string().min(1).nullable().optional(),
  note: z.string().max(Limits.orderNote).nullable().optional(),
  total_cents: z.number().int().nonnegative(),
  order_type: z.enum(['dine_in', 'takeaway', 'delivery']).optional(),
  items: z.array(itemSchema).min(1),
});

export const orderRoutes: FastifyPluginAsync = async (app) => {
  app.post('/api/sync/orders', async (request, reply) => {
    const body = orderSubmitBody.parse(request.body);
    try {
      const result = submitOrder(body);
      return reply.send({ status: result.status, order: result.order });
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      const clientError =
        /occupied|not available|Invalid order|missing product|FOREIGN KEY/i.test(message);
      throw new HttpError(clientError ? 400 : 500, message);
    }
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
    // day_key is the business day. With no date, return the open shift (may span midnight).
    if (query.from && query.to) {
      return reply.send({ orders: orders.listByDayKeyRange(query.from, query.to) });
    }
    if (query.date) {
      return reply.send({ orders: orders.listByDayKey(query.date) });
    }
    return reply.send({
      orders: orders.listCurrentBusinessDay(),
      business_day: businessDays.state(),
    });
  });

  app.get('/api/business-day', async (request, reply) => {
    requireAuth(request);
    return reply.send(businessDays.state());
  });

  app.post('/api/business-day/end', async (request, reply) => {
    requireAdmin(request);
    const state = businessDays.endCurrent();
    broadcast({ type: 'business_day.updated', business_day: state });
    return reply.send(state);
  });

  app.patch('/api/orders/:id/cancel', async (request, reply) => {
    const auth = requireAdmin(request);
    const { id } = request.params as { id: string };
    try {
      const order = cancelOrder(id, auth.userId);
      return reply.send({ order });
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Order not found';
      const notFound = /not found/i.test(message);
      throw new HttpError(notFound ? 404 : 400, message);
    }
  });

  app.put('/api/orders/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const body = orderUpdateBody.parse(request.body);
    try {
      const order = updateOrder(id, body);
      return reply.send({ order });
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Could not update order';
      const notFound = /not found/i.test(message);
      throw new HttpError(notFound ? 404 : 400, message);
    }
  });

  app.patch('/api/orders/:id/service-charge', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const body = z
      .object({
        service_charge_cents: z.number().int().nonnegative(),
      })
      .parse(request.body);
    try {
      const result = await applyOrderServiceCharge(id, body.service_charge_cents);
      return reply.send({
        order: result.order,
        printed: result.printed,
        print_error: result.print_error ?? null,
      });
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Could not print bill';
      const notFound = /not found/i.test(message);
      const clientError = /cancelled|service charge/i.test(message);
      throw new HttpError(notFound ? 404 : clientError ? 400 : 500, message);
    }
  });

  app.patch('/api/orders/:id/mark-paid', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    try {
      const order = markOrderPaid(id);
      return reply.send({ order });
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Order not found';
      const notFound = /not found/i.test(message);
      throw new HttpError(notFound ? 404 : 400, message);
    }
  });
};
