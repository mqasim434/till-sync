import Fastify from 'fastify';
import cors from '@fastify/cors';
import { registerRoutes } from './routes';
import { registerErrorHandler } from './core/middleware/errorHandler';
import { startWebSocketServer } from './core/ws/wsServer';
import { startDiscovery, stopDiscovery } from './core/services/discoveryService';
import { startBackupService } from './core/services/backupService';
import { getDbPath, seedAdminIfEmpty, settings } from './core/db';
import { API_VERSION } from './routes';

const PORT = Number(process.env.PORT ?? 3000);
const HOST = process.env.HOST ?? '0.0.0.0';

/** Keep the process alive on unexpected async failures so tablets stay connected. */
function installProcessGuards(): void {
  process.on('unhandledRejection', (reason) => {
    console.error('[host] unhandledRejection (kept alive):', reason);
  });
  process.on('uncaughtException', (err) => {
    console.error('[host] uncaughtException (kept alive):', err);
  });
}

async function main(): Promise<void> {
  installProcessGuards();

  const app = Fastify({
    bodyLimit: 5 * 1024 * 1024,
    logger: {
      level: process.env.LOG_LEVEL ?? 'info',
      transport:
        process.env.NODE_ENV === 'production'
          ? undefined
          : { target: 'pino-pretty', options: { colorize: true, translateTime: 'SYS:standard' } },
    },
  });

  registerErrorHandler(app);
  await app.register(cors, { origin: true });

  // Dio and other clients often send Content-Type: application/json on DELETE/PATCH
  // with an empty body. Fastify's default parser rejects that with 400.
  app.removeContentTypeParser('application/json');
  app.addContentTypeParser('application/json', { parseAs: 'string' }, (request, body, done) => {
    try {
      const text = typeof body === 'string' ? body : '';
      if (!text || text.trim() === '') {
        done(null, {});
        return;
      }
      done(null, JSON.parse(text));
    } catch (err) {
      done(err as Error, undefined);
    }
  });

  app.setNotFoundHandler((_request, reply) => {
    return reply.status(404).send({ error: 'Not found' });
  });

  app.log.info({ db: getDbPath() }, 'database ready (WAL)');

  const generatedPin = seedAdminIfEmpty();
  if (generatedPin) {
    app.log.warn(
      `First-run Admin account created. Sign in as "Admin" with PIN ${generatedPin} and change it in Users.`,
    );
  }

  await registerRoutes(app);
  app.log.info('REST routes registered');

  startWebSocketServer(app);
  app.log.info('websocket server attached at /ws');

  try {
    await app.listen({ port: PORT, host: HOST });
  } catch (err) {
    const code = (err as { code?: string }).code;
    if (code === 'EADDRINUSE') {
      app.log.warn({ port: PORT }, 'port already in use — another TillSync host is likely running');
      // Exit 0 so the desktop launcher treats this as "host available" after health check.
      process.exit(0);
    }
    throw err;
  }

  const locationName = settings.get().restaurant_name;
  const hostId = settings.ensureHostId();
  try {
    startDiscovery({
      httpPort: PORT,
      locationName,
      hostId,
      apiVersion: API_VERSION,
    });
    app.log.info(
      { port: PORT, location: locationName, hostId, apiVersion: API_VERSION },
      'discovery started (mDNS + UDP)',
    );
  } catch (err) {
    app.log.error({ err }, 'discovery advertise failed — HTTP/WS still running');
  }

  try {
    startBackupService();
    app.log.info('backup service started (every 15 minutes, keep 48)');
  } catch (err) {
    app.log.error({ err }, 'backup service failed to start — continuing without backups');
  }

  const shutdown = async (signal: string) => {
    app.log.info({ signal }, 'shutting down');
    try {
      await stopDiscovery();
    } catch (err) {
      app.log.warn({ err }, 'stopDiscovery failed');
    }
    try {
      await app.close();
    } catch (err) {
      app.log.warn({ err }, 'fastify close failed');
    }
    process.exit(0);
  };

  process.on('SIGINT', () => void shutdown('SIGINT'));
  process.on('SIGTERM', () => void shutdown('SIGTERM'));
}

main().catch((err) => {
  console.error('failed to start tillsync host', err);
  process.exit(1);
});
