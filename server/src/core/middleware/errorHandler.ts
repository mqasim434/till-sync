import type { FastifyInstance, FastifyReply, FastifyRequest } from 'fastify';
import { ZodError } from 'zod';

export class HttpError extends Error {
  constructor(
    public statusCode: number,
    message: string,
    public code?: string,
  ) {
    super(message);
    this.name = 'HttpError';
  }
}

export function registerErrorHandler(app: FastifyInstance): void {
  app.setErrorHandler((err: Error, request: FastifyRequest, reply: FastifyReply) => {
    if (err instanceof ZodError) {
      const message = err.issues.map((i) => `${i.path.join('.')}: ${i.message}`).join('; ');
      request.log.warn({ err }, 'validation failed');
      return reply.status(400).send({ error: message });
    }

    if (err instanceof HttpError) {
      request.log.warn({ err }, err.message);
      const body: { error: string; code?: string } = { error: err.message };
      if (err.code) body.code = err.code;
      return reply.status(err.statusCode).send(body);
    }

    const statusCode = (err as { statusCode?: number }).statusCode ?? 500;
    request.log.error({ err }, 'unhandled error');
    return reply.status(statusCode).send({
      error: statusCode >= 500 ? 'Internal server error' : err.message,
    });
  });
}
