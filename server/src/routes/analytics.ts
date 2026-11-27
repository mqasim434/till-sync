import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { requireAdmin } from '../middleware/auth';
import { getAnalyticsSummary, getDailyReport } from '../services/analyticsService';

function localDate(d = new Date()): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

export const analyticsRoutes: FastifyPluginAsync = async (app) => {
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

  app.get('/api/analytics/daily-report', async (request, reply) => {
    requireAdmin(request);
    const query = z
      .object({
        date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
      })
      .parse(request.query);
    return reply.send(getDailyReport(query.date));
  });
};

function shiftDays(isoDate: string, delta: number): string {
  const d = new Date(`${isoDate}T00:00:00`);
  d.setDate(d.getDate() + delta);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}
