import type { FastifyRequest } from 'fastify';
import { devices, type DeviceApp } from '../db/devices';
import { getCurrentLicense } from '../license/licenseService';
import { HttpError } from './errorHandler';

const APPS = new Set<DeviceApp>(['counter', 'waiter', 'kitchen', 'display']);

function header(request: FastifyRequest, name: string): string | undefined {
  const value = request.headers[name];
  return typeof value === 'string' && value.length > 0 ? value : undefined;
}

declare module 'fastify' {
  interface FastifyRequest {
    deviceId?: string;
    deviceApp?: DeviceApp;
  }
}

/** Paths that must work before a device is enrolled (health / license upload). */
export function isDeviceExemptPath(url: string): boolean {
  const pathOnly = url.split('?')[0] ?? url;
  return (
    pathOnly === '/' ||
    pathOnly === '/api/health' ||
    pathOnly === '/api/license' ||
    pathOnly === '/api/modules'
  );
}

/**
 * Register / touch device from X-Device-Id + X-App.
 * Missing headers are ignored for exempt paths and for legacy clients on other routes
 * until apps are updated; when present, DEVICE_LIMIT / REVOKED are enforced.
 */
export async function attachDevice(request: FastifyRequest): Promise<void> {
  const url = request.url ?? '';
  if (isDeviceExemptPath(url)) return;

  const deviceId = header(request, 'x-device-id')?.trim();
  const appRaw = header(request, 'x-app')?.trim() as DeviceApp | undefined;
  if (!deviceId || !appRaw) return;
  if (!APPS.has(appRaw)) {
    throw new HttpError(400, 'Invalid X-App header');
  }

  request.deviceId = deviceId;
  request.deviceApp = appRaw;

  const maxDevices = getCurrentLicense()?.max_devices ?? 1;
  const result = devices.touch({
    deviceId,
    app: appRaw,
    userId: request.auth?.userId ?? null,
    maxDevices,
  });
  if (!result.ok) {
    if (result.code === 'DEVICE_LIMIT') {
      throw new HttpError(403, 'Device limit reached for this license', 'DEVICE_LIMIT');
    }
    throw new HttpError(403, 'This device has been revoked', 'DEVICE_REVOKED');
  }
}
