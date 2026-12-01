import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { expenseCategories, expenses } from '../../core/db/index';
import { HttpError } from '../../core/middleware/errorHandler';
import { requireAdmin } from '../../core/middleware/auth';
import { getPnlSummary } from '../../core/services/analyticsService';
import { Limits } from '../../validation/limits';

const dayOrDateTime = z
  .string()
  .refine(
    (v) => /^\d{4}-\d{2}-\d{2}([T ].*)?$/.test(v),
    'Expected ISO date or datetime',
  );

export const expenseCategoryNameBody = z.object({
  name: z.string().trim().min(1).max(Limits.categoryName),
});

export const expenseUpsertBody = z.object({
  id: z.string().uuid().optional(),
  title: z.string().trim().min(1).max(Limits.expenseTitle),
  description: z.string().trim().max(Limits.expenseDescription).nullable().optional(),
  category_id: z.string().uuid(),
  amount_cents: z.number().int().nonnegative(),
  /** Data-URL or short URL; allow ~800KB encoded images. */
  image_url: z.string().max(1_200_000).nullable().optional(),
  spent_at: z.string().min(1).max(40),
});

function localDate(d = new Date()): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

export const expenseRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/expense-categories', async (request, reply) => {
    requireAdmin(request);
    return reply.send({ categories: expenseCategories.list() });
  });

  app.post('/api/expense-categories', async (request, reply) => {
    requireAdmin(request);
    const body = expenseCategoryNameBody.parse(request.body);
    if (expenseCategories.getByName(body.name)) {
      throw new HttpError(409, 'A category with that name already exists');
    }
    const created = expenseCategories.insert(body.name);
    return reply.status(201).send({ category: created });
  });

  app.patch('/api/expense-categories/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    const body = expenseCategoryNameBody.parse(request.body);
    const clash = expenseCategories.getByName(body.name);
    if (clash && clash.id !== id) {
      throw new HttpError(409, 'A category with that name already exists');
    }
    const updated = expenseCategories.update(id, body.name);
    if (!updated) {
      throw new HttpError(404, 'Category not found');
    }
    return reply.send({ category: updated });
  });

  app.delete('/api/expense-categories/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    try {
      if (!expenseCategories.remove(id)) {
        throw new HttpError(404, 'Category not found');
      }
    } catch (e) {
      if (e instanceof HttpError) throw e;
      throw new HttpError(409, e instanceof Error ? e.message : 'Cannot delete category');
    }
    return reply.send({ ok: true, category_id: id });
  });

  app.get('/api/expenses', async (request, reply) => {
    requireAdmin(request);
    const query = z
      .object({
        from: dayOrDateTime.optional(),
        to: dayOrDateTime.optional(),
      })
      .parse(request.query);
    return reply.send({
      expenses: expenses.list({ from: query.from, to: query.to }),
    });
  });

  app.post('/api/expenses', async (request, reply) => {
    const auth = requireAdmin(request);
    const body = expenseUpsertBody.parse(request.body);
    if (!expenseCategories.getById(body.category_id)) {
      throw new HttpError(400, 'Unknown expense category');
    }
    const saved = expenses.upsert({
      id: body.id,
      title: body.title,
      description: body.description ?? null,
      category_id: body.category_id,
      amount_cents: body.amount_cents,
      image_url: body.image_url ?? null,
      spent_at: body.spent_at,
      created_by_user_id: auth.userId,
    });
    return reply.send({ expense: saved });
  });

  app.delete('/api/expenses/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = request.params as { id: string };
    if (!expenses.softDelete(id)) {
      throw new HttpError(404, 'Expense not found');
    }
    return reply.send({ ok: true, expense_id: id });
  });

  app.get('/api/analytics/pnl', async (request, reply) => {
    requireAdmin(request);
    const query = z
      .object({
        from: dayOrDateTime.optional(),
        to: dayOrDateTime.optional(),
      })
      .parse(request.query);
    const to = (query.to ?? localDate()).slice(0, 10);
    const from = (query.from ?? to).slice(0, 10);
    return reply.send(getPnlSummary(from, to));
  });
};
