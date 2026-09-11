import type { FastifyInstance } from 'fastify';
import { WebSocketServer, WebSocket } from 'ws';
import { submitOrder } from '../services/orderService';
import type { SubmitOrderPayload, WsOutgoing } from '../types';
import { onBroadcast } from './broadcast';

const HEARTBEAT_TIMEOUT_MS = 30_000;

interface ClientState {
  socket: WebSocket;
  userId: string | null;
  lastPingAt: number;
}

export function startWebSocketServer(app: FastifyInstance): WebSocketServer {
  const wss = new WebSocketServer({ server: app.server, path: '/ws' });
  const clients = new Map<WebSocket, ClientState>();

  onBroadcast((event) => {
    const payload = JSON.stringify(event);
    for (const [socket] of clients) {
      if (socket.readyState === WebSocket.OPEN) {
        socket.send(payload);
      }
    }
  });

  wss.on('connection', (socket, req) => {
    const url = new URL(req.url ?? '/', 'http://localhost');
    const userId = url.searchParams.get('user_id');
    const state: ClientState = {
      socket,
      userId,
      lastPingAt: Date.now(),
    };
    clients.set(socket, state);
    app.log.info({ userId }, 'websocket client connected');

    socket.on('message', (raw) => {
      let message: unknown;
      try {
        message = JSON.parse(raw.toString());
      } catch {
        send(socket, { type: 'sync.ack', id: '', status: 'error', error: 'Invalid JSON' });
        return;
      }

      handleMessage(app, state, message).catch((err: unknown) => {
        app.log.error({ err }, 'websocket message handler failed');
      });
    });

    socket.on('close', () => {
      clients.delete(socket);
      app.log.info({ userId: state.userId }, 'websocket client disconnected');
    });

    socket.on('error', (err) => {
      app.log.warn({ err, userId: state.userId }, 'websocket error');
    });
  });

  const reap = setInterval(() => {
    const cutoff = Date.now() - HEARTBEAT_TIMEOUT_MS;
    for (const [socket, state] of clients) {
      if (state.lastPingAt < cutoff) {
        app.log.info({ userId: state.userId }, 'dropping stale websocket client');
        socket.terminate();
        clients.delete(socket);
      }
    }
  }, 5_000);
  reap.unref();

  wss.on('close', () => clearInterval(reap));
  return wss;
}

function send(socket: WebSocket, event: WsOutgoing): void {
  if (socket.readyState === WebSocket.OPEN) {
    socket.send(JSON.stringify(event));
  }
}

async function handleMessage(
  app: FastifyInstance,
  state: ClientState,
  message: unknown,
): Promise<void> {
  if (!message || typeof message !== 'object' || !('type' in message)) return;
  const typed = message as { type: string; [k: string]: unknown };

  if (typed.type === 'heartbeat.ping') {
    state.lastPingAt = Date.now();
    if (typeof typed.user_id === 'string') {
      state.userId = typed.user_id;
    }
    send(state.socket, { type: 'heartbeat.pong' });
    return;
  }

  if (typed.type === 'sync.push') {
    const entityType = typed.entity_type;
    const payload = typed.payload as Record<string, unknown> | undefined;
    const id = typeof payload?.id === 'string' ? payload.id : '';

    try {
      if (entityType === 'order') {
        const result = submitOrder(payload as unknown as SubmitOrderPayload);
        send(state.socket, { type: 'sync.ack', id, status: result.status, order: result.order });
        return;
      }
      send(state.socket, {
        type: 'sync.ack',
        id,
        status: 'error',
        error: `Unknown entity_type: ${String(entityType)}`,
      });
    } catch (err) {
      app.log.error({ err, entityType, id }, 'sync.push failed');
      send(state.socket, {
        type: 'sync.ack',
        id,
        status: 'error',
        error: err instanceof Error ? err.message : 'Sync failed',
      });
    }
  }
}
