import { beforeEach, describe, expect, it } from 'vitest';
import { randomUUID } from 'node:crypto';
import { processSyncPush } from '../src/core/services/syncPush';
import {
  line,
  resetTransactionalData,
  seedTrackedProduct,
  seedUser,
} from './helpers/fixtures';

describe('processSyncPush', () => {
  beforeEach(() => {
    resetTransactionalData();
  });

  it('acks synced for a new order push', () => {
    const user = seedUser();
    const product = seedTrackedProduct();
    const orderId = randomUUID();

    const ack = processSyncPush({
      entity_type: 'order',
      payload: {
        id: orderId,
        placed_by_user_id: user.id,
        order_type: 'takeaway',
        total_cents: 500,
        items: [line({ productId: product.id })],
      },
    });

    expect(ack.type).toBe('sync.ack');
    expect(ack.id).toBe(orderId);
    expect(ack.status).toBe('synced');
    expect(ack.order?.id).toBe(orderId);
  });

  it('acks already_synced on duplicate push (idempotent)', () => {
    const user = seedUser();
    const product = seedTrackedProduct();
    const orderId = randomUUID();
    const payload = {
      id: orderId,
      placed_by_user_id: user.id,
      order_type: 'takeaway' as const,
      total_cents: 500,
      items: [line({ productId: product.id, id: 'same-line' })],
    };

    expect(processSyncPush({ entity_type: 'order', payload }).status).toBe('synced');
    const second = processSyncPush({ entity_type: 'order', payload });
    expect(second.status).toBe('already_synced');
    expect(second.id).toBe(orderId);
  });

  it('acks error for unknown entity_type', () => {
    const ack = processSyncPush({
      entity_type: 'widget',
      payload: { id: 'x' },
    });
    expect(ack.status).toBe('error');
    expect(ack.error).toMatch(/unknown entity_type/i);
  });

  it('acks error when order payload is invalid', () => {
    const ack = processSyncPush({
      entity_type: 'order',
      payload: { id: 'bad', placed_by_user_id: 'u', total_cents: 0, items: [] },
    });
    expect(ack.status).toBe('error');
    expect(ack.error).toBeTruthy();
  });
});
