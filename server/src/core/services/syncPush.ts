import type { OrderWithItems, SubmitOrderPayload, SyncStatus } from '../../types';
import { isTrialExpired } from '../license/licenseService';
import { submitOrder } from './orderService';

export type SyncPushAck = {
  type: 'sync.ack';
  id: string;
  status: SyncStatus | 'error';
  error?: string;
  order?: OrderWithItems;
};

/**
 * Handle a WebSocket `sync.push` (same rules as REST `/api/sync/orders`).
 * Kept pure of sockets so unit tests can cover ack / idempotency / errors.
 */
export function processSyncPush(input: {
  entity_type: unknown;
  payload: unknown;
}): SyncPushAck {
  const payload = input.payload as Record<string, unknown> | null | undefined;
  const id = typeof payload?.id === 'string' ? payload.id : '';

  try {
    if (input.entity_type === 'order') {
      if (isTrialExpired()) {
        return {
          type: 'sync.ack',
          id,
          status: 'error',
          error: 'TRIAL_EXPIRED',
        };
      }
      const result = submitOrder(payload as unknown as SubmitOrderPayload);
      return {
        type: 'sync.ack',
        id,
        status: result.status,
        order: result.order,
      };
    }
    return {
      type: 'sync.ack',
      id,
      status: 'error',
      error: `Unknown entity_type: ${String(input.entity_type)}`,
    };
  } catch (err) {
    return {
      type: 'sync.ack',
      id,
      status: 'error',
      error: err instanceof Error ? err.message : 'Sync failed',
    };
  }
}
