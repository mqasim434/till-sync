import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { requireAdmin } from '../middleware/auth';
import { getDailyReport } from '../services/analyticsService';

/** Daily report stays in core (always available). Summary/analytics live in the reports module. */
export const dailyReportRoutes: FastifyPluginAsync = async (app) => {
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
