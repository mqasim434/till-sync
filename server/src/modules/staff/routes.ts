import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { attendance, employees, salarySlips } from '../../core/db/index';
import { requireAdmin, requireAuth } from '../../core/middleware/auth';
import { HttpError } from '../../core/middleware/errorHandler';
import { Limits } from '../../validation/limits';

export const employeeBody = z.object({
  name: z.string().min(1).max(Limits.staffName),
  phone: z.string().max(Limits.staffPhone).optional().nullable(),
  email: z.string().max(Limits.staffEmail).optional().nullable(),
  job_title: z.string().max(Limits.staffJobTitle).optional().nullable(),
  joining_date: z.string().min(8),
  notes: z.string().max(Limits.staffNotes).optional().nullable(),
  active: z.boolean().optional(),
});

export const staffRoutes: FastifyPluginAsync = async (app) => {
  app.get('/api/employees', async (request, reply) => {
    requireAdmin(request);
    const query = z.object({ active_only: z.string().optional() }).parse(request.query);
    return reply.send({ employees: employees.list(query.active_only === '1') });
  });

  app.post('/api/employees', async (request, reply) => {
    requireAdmin(request);
    const body = employeeBody.parse(request.body);
    const employee = employees.create(body);
    return reply.status(201).send({ employee });
  });

  app.patch('/api/employees/:id', async (request, reply) => {
    requireAdmin(request);
    const { id } = z.object({ id: z.string() }).parse(request.params);
    const body = employeeBody.partial().parse(request.body ?? {});
    try {
      const employee = employees.update(id, body);
      return reply.send({ employee });
    } catch (err) {
      throw new HttpError(404, err instanceof Error ? err.message : 'Employee not found');
    }
  });

  app.post('/api/employees/:id/fingerprint', async (request, reply) => {
    requireAdmin(request);
    const { id } = z.object({ id: z.string() }).parse(request.params);
    const body = z.object({ template: z.string().min(8) }).parse(request.body);
    try {
      const employee = employees.enrollFingerprint(id, body.template);
      return reply.send({ employee });
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Could not enroll fingerprint';
      throw new HttpError(message.includes('already') ? 409 : 400, message);
    }
  });

  app.delete('/api/employees/:id/fingerprint', async (request, reply) => {
    requireAdmin(request);
    const { id } = z.object({ id: z.string() }).parse(request.params);
    try {
      const employee = employees.clearFingerprint(id);
      return reply.send({ employee });
    } catch (err) {
      throw new HttpError(404, err instanceof Error ? err.message : 'Employee not found');
    }
  });

  app.get('/api/attendance', async (request, reply) => {
    requireAdmin(request);
    const query = z
      .object({
        from: z.string().min(8),
        to: z.string().min(8),
        employee_id: z.string().optional(),
      })
      .parse(request.query);
    return reply.send({
      attendance: attendance.listByRange(query.from, query.to, query.employee_id),
    });
  });

  app.get('/api/attendance/summary/:employeeId', async (request, reply) => {
    requireAdmin(request);
    const { employeeId } = z.object({ employeeId: z.string() }).parse(request.params);
    const query = z.object({ from: z.string().min(8), to: z.string().min(8) }).parse(request.query);
    if (!employees.getById(employeeId)) throw new HttpError(404, 'Employee not found');
    return reply.send(attendance.summaryForEmployee(employeeId, query.from, query.to));
  });

  app.post('/api/attendance/punch', async (request, reply) => {
    requireAuth(request);
    const body = z
      .object({
        template: z.string().min(8).optional(),
        employee_id: z.string().optional(),
      })
      .parse(request.body ?? {});
    try {
      const record =
        body.template && body.template.length > 0
          ? attendance.punchByTemplate(body.template)
          : body.employee_id
            ? attendance.punchEmployee(body.employee_id)
            : (() => {
                throw new Error('Fingerprint template or employee_id required');
              })();
      return reply.send({ attendance: record });
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Punch failed';
      throw new HttpError(400, message);
    }
  });

  app.get('/api/salary-slips', async (request, reply) => {
    requireAdmin(request);
    const query = z.object({ employee_id: z.string().optional() }).parse(request.query);
    return reply.send({ slips: salarySlips.list(query.employee_id) });
  });

  app.post('/api/salary-slips', async (request, reply) => {
    const auth = requireAdmin(request);
    const body = z
      .object({
        employee_id: z.string().min(1),
        from_date: z.string().min(8),
        to_date: z.string().min(8),
        hourly_rate_cents: z.number().int().nonnegative(),
      })
      .parse(request.body);
    try {
      const slip = salarySlips.generate({
        ...body,
        generated_by_user_id: auth.userId,
      });
      return reply.status(201).send({ slip });
    } catch (err) {
      throw new HttpError(400, err instanceof Error ? err.message : 'Could not generate salary slip');
    }
  });
};
