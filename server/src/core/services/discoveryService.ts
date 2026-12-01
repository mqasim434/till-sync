import dgram from 'node:dgram';
import Bonjour from 'bonjour-service';
import { getLanIPv4 } from '../../util/lan';

/** Fixed UDP port for LAN "who is the TillSync host?" discovery. */
export const DISCOVER_UDP_PORT = 41234;
export const DISCOVER_MAGIC = 'TILLSYNC_DISCOVER';

let bonjour: InstanceType<typeof Bonjour> | null = null;
let published: { stop: (cb?: () => void) => void } | null = null;
let udp: dgram.Socket | null = null;

export function buildPairingUrl(hostId: string, port: number, lanIp = getLanIPv4()): string {
  return `tillsync://pair?host_id=${encodeURIComponent(hostId)}&ip=${encodeURIComponent(lanIp)}&port=${port}`;
}

export function startDiscovery(opts: {
  httpPort: number;
  locationName: string;
  hostId: string;
  apiVersion: number;
}): void {
  const { httpPort, locationName, hostId, apiVersion } = opts;

  try {
    bonjour = new Bonjour();
    published = bonjour.publish({
      name: 'tillsync-host',
      type: 'http',
      port: httpPort,
      txt: {
        location: locationName,
        path: '/api',
        host_id: hostId,
        port: String(httpPort),
      },
    });
  } catch (err) {
    console.warn('[discovery] mDNS publish failed:', err);
  }

  try {
    udp = dgram.createSocket({ type: 'udp4', reuseAddr: true });
    udp.on('error', (err) => {
      console.warn('[discovery] UDP socket error:', err.message);
    });
    udp.on('message', (msg, rinfo) => {
      if (msg.toString('utf8').trim() !== DISCOVER_MAGIC) return;
      const payload = Buffer.from(
        JSON.stringify({
          service: 'tillsync-host',
          host_id: hostId,
          port: httpPort,
          lan_ip: getLanIPv4(),
          api_version: apiVersion,
        }),
        'utf8',
      );
      try {
        udp?.send(payload, rinfo.port, rinfo.address);
      } catch (err) {
        console.warn('[discovery] UDP reply failed:', err);
      }
    });
    udp.bind(DISCOVER_UDP_PORT, () => {
      try {
        udp?.setBroadcast(true);
      } catch (_) {
        /* ignore */
      }
      console.info(`[discovery] UDP discover listening on ${DISCOVER_UDP_PORT}`);
    });
  } catch (err) {
    console.warn('[discovery] UDP bind failed:', err);
  }
}

export function stopDiscovery(): Promise<void> {
  return new Promise((resolve) => {
    const finish = () => {
      if (bonjour) {
        try {
          bonjour.destroy();
        } catch (_) {
          /* ignore */
        }
        bonjour = null;
      }
      published = null;
      if (udp) {
        try {
          udp.close();
        } catch (_) {
          /* ignore */
        }
        udp = null;
      }
      resolve();
    };

    if (published) {
      published.stop(() => finish());
    } else {
      finish();
    }
  });
}
