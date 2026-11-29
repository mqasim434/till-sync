import os from 'node:os';

/** Virtual / tunnel adapters that must not be advertised for waiter pairing. */
const VIRTUAL_IFACE =
  /vethernet|hyper-?v|wsl|docker|vbox|vmware|virtualbox|virbr|veth|br-|tun|tap|bluetooth|loopback|pseudo|isatap|teredo|microsoft wi-fi direct|hosted network/i;

const PREFERRED_IFACE = /wi-?fi|wlan|ethernet|en0|eth0|local area connection(?!\s*\*)/i;

function isIPv4(info: os.NetworkInterfaceInfo): boolean {
  return info.family === 'IPv4' || (info.family as unknown) === 4;
}

function isPrivateLan(ip: string): boolean {
  if (ip.startsWith('10.')) return true;
  if (ip.startsWith('192.168.')) return true;
  const m = /^172\.(\d+)\./.exec(ip);
  if (m) {
    const n = Number(m[1]);
    return n >= 16 && n <= 31;
  }
  return false;
}

function score(name: string, address: string): number {
  let s = 0;
  if (PREFERRED_IFACE.test(name)) s += 100;
  if (isPrivateLan(address)) s += 40;
  // Prefer typical /24 home/shop LANs over Hyper-V/WSL wide prefixes.
  if (address.startsWith('192.168.')) s += 10;
  // Slightly prefer Wi-Fi name matches over generic Ethernet when both exist.
  if (/wi-?fi|wlan/i.test(name)) s += 5;
  return s;
}

/**
 * Best LAN IPv4 for QR / discovery pairing.
 * Skips WSL, Hyper-V, Docker, VMware and other virtual adapters.
 */
export function getLanIPv4(): string {
  const ifaces = os.networkInterfaces();
  const candidates: { name: string; address: string; score: number }[] = [];

  for (const [name, list] of Object.entries(ifaces)) {
    if (!list || VIRTUAL_IFACE.test(name)) continue;
    for (const info of list) {
      if (!isIPv4(info) || info.internal) continue;
      if (info.address.startsWith('169.254.')) continue; // link-local
      candidates.push({ name, address: info.address, score: score(name, info.address) });
    }
  }

  candidates.sort((a, b) => b.score - a.score);
  if (candidates.length > 0) return candidates[0]!.address;

  // Last resort: any non-internal IPv4, including virtual (better than 127.0.0.1 for some setups).
  for (const list of Object.values(ifaces)) {
    if (!list) continue;
    for (const info of list) {
      if (isIPv4(info) && !info.internal && !info.address.startsWith('169.254.')) {
        return info.address;
      }
    }
  }
  return '127.0.0.1';
}
