import Fastify from 'fastify';
import cors from '@fastify/cors';
import { registerRoutes } from './routes';
import { registerErrorHandler } from './middleware/errorHandler';
import { startWebSocketServer } from './ws/wsServer';
import { startDiscovery, stopDiscovery } from './services/discoveryService';
import { startBackupService } from './services/backupService';
import { getDbPath, seedAdminIfEmpty, settings } from './db/db';

const PORT = Number(process.env.PORT ?? 3000);
const HOST = process.env.HOST ?? '0.0.0.0';

async function main(): Promise<void> {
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

  app.log.info({ db: getDbPath() }, 'database ready (WAL)');

  const generatedPin = seedAdminIfEmpty();
  if (generatedPin) {
    app.log.warn(`Sign in as "Admin" with PIN ${generatedPin}`);
  }

  await registerRoutes(app);
  app.log.info('REST routes registered');

  startWebSocketServer(app);
  app.log.info('websocket server attached at /ws');

  await app.listen({ port: PORT, host: HOST });

  const locationName = settings.get().restaurant_name;
  startDiscovery(PORT, locationName);
  app.log.info({ port: PORT, location: locationName }, 'mDNS advertised as tillsync-host');

  startBackupService();
  app.log.info('backup service started (every 15 minutes, keep 48)');

  const shutdown = async (signal: string) => {
    app.log.info({ signal }, 'shutting down');
    await stopDiscovery();
    await app.close();
    process.exit(0);
  };

  process.on('SIGINT', () => void shutdown('SIGINT'));
  process.on('SIGTERM', () => void shutdown('SIGTERM'));
}

main().catch((err) => {
  console.error('failed to start tillsync host', err);
  process.exit(1);
});
