import type { WsOutgoing } from '../../types';

type Listener = (event: WsOutgoing) => void;

const listeners = new Set<Listener>();

export function onBroadcast(listener: Listener): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

export function broadcast(event: WsOutgoing): void {
  for (const listener of listeners) {
    listener(event);
  }
}
