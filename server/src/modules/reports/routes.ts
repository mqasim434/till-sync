import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { requireAdmin } from '../../core/middleware/auth';
import { getAnalyticsSummary } from '../../core/services/analyticsService';

function localDate(d = new Date()): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function shiftDays(isoDate: string, delta: number): string {
  const d = new Date(`${isoDate}T00:00:00`);
  d.setDate(d.getDate() + delta);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

/** Sales/analytics summary — licensed via the reports module. Daily report is core. */
export const reportsRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/analytics/summary', async (request, reply) => {
    requireAdmin(request);
    const query = z
      .object({
        from: z.string().optional(),
        to: z.string().optional(),
      })
      .parse(request.query);
    const to = query.to ?? localDate();
    const from = query.from ?? shiftDays(to, -6);
    return reply.send(getAnalyticsSummary(from, to));
  });
};
