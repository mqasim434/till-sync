import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { callLogs, CustomerPhoneTakenError, customers, phoneKey } from '../db/customers';
import { HttpError } from '../middleware/errorHandler';
import { requireAdmin } from '../middleware/auth';
import { Limits } from '../../validation/limits';

const phone = z
  .string()
  .trim()
  .max(Limits.customerPhone)
  .refine((v) => phoneKey(v) !== null, 'Enter a phone number');

export const customerSaveBody = z.object({
  id: z.string().uuid().optional(),
  name: z.string().trim().min(1).max(Limits.customerName),
  phone,
  notes: z.string().trim().max(Limits.customerNotes).nullable().optional(),
});

const timestamp = z.string().datetime({ offset: true });

export const callLogBody = z.object({
  id: z.string().uuid(),
  phone: z.string().trim().max(Limits.customerPhone).nullable().optional(),
  outcome: z.enum(['answered', 'missed', 'declined']),
  started_at: timestamp,
  answered_at: timestamp.nullable().optional(),
  ended_at: timestamp,
});

/** Customer list and phone call history. Counter (admin) only: it holds private numbers. */
export const customerRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/customers', async (request, reply) => {
    requireAdmin(request);
    const query = z.object({ q: z.string().max(80).optional() }).parse(request.query);
    return reply.send({ customers: customers.list(query.q) });
  });

  app.get('/api/customers/lookup', async (request, reply) => {
    requireAdmin(request);
    const query = z.object({ phone: z.string().max(Limits.customerPhone) }).parse(request.query);
    return reply.send({ customer: customers.findByPhone(query.phone) ?? null });
  });

  app.post('/api/customers', async (request, reply) => {
    requireAdmin(request);
    const body = customerSaveBody.parse(request.body);
    try {
      return reply.send({ customer: customers.save(body) });
    } catch (e) {
      if (e instanceof CustomerPhoneTakenError) throw new HttpError(409, e.message);
      throw e;
    }
  });

  app.delete('/api/customers/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    if (!customers.remove(id)) throw new HttpError(404, 'Customer not found');
    return reply.send({ ok: true, customer_id: id });
  });

  app.get('/api/calls', async (request, reply) => {
    requireAdmin(request);
    const query = z
      .object({ limit: z.coerce.number().int().min(1).max(500).default(200) })
      .parse(request.query);
    return reply.send({ calls: callLogs.list(query.limit) });
  });

  app.post('/api/calls', async (request, reply) => {
    const auth = requireAdmin(request);
    const body = callLogBody.parse(request.body);
    callLogs.insert({ ...body, handled_by_user_id: auth.userId });
    return reply.status(201).send({ ok: true });
  });
};
