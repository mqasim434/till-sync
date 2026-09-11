import Bonjour from 'bonjour-service';

let bonjour: InstanceType<typeof Bonjour> | null = null;
let published: { stop: (cb?: () => void) => void } | null = null;

export function startDiscovery(port: number, locationName: string): void {
  bonjour = new Bonjour();
  published = bonjour.publish({
    name: 'tillsync-host',
    type: 'http',
    port,
    txt: {
      location: locationName,
      path: '/api',
    },
  });
}

export function stopDiscovery(): Promise<void> {
  return new Promise((resolve) => {
    const finish = () => {
      if (bonjour) {
        bonjour.destroy();
        bonjour = null;
      }
      published = null;
      resolve();
    };

    if (published) {
      published.stop(() => finish());
    } else {
      finish();
    }
  });
}
