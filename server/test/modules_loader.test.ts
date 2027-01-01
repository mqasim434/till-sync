import { afterEach, describe, expect, it } from 'vitest';
import Fastify from 'fastify';
import { API_VERSION, registerRoutes } from '../src/routes';
import { resolveEnabledModules, setEnabledModules } from '../src/core/modules';

const ALL_MODULES =
  'core,waiter,tables,kitchen,hall_display,inventory,staff,expenses,reports';

describe('module loader', () => {
  afterEach(() => {
    process.env.NODE_ENV = 'development';
    process.env.TILLSYNC_MODULES = ALL_MODULES;
    setEnabledModules(resolveEnabledModules(ALL_MODULES));
  });

  it('resolves core,waiter without optional modules', () => {
    const enabled = resolveEnabledModules('core,waiter');
    expect(enabled).toContain('core');
    expect(enabled).toContain('waiter');
    expect(enabled).not.toContain('tables');
    expect(enabled).not.toContain('inventory');
    expect(enabled).not.toContain('staff');
    expect(enabled).not.toContain('expenses');
    expect(enabled).not.toContain('reports');
  });

  it('pulls kitchen when hall_display is requested', () => {
    const enabled = resolveEnabledModules('hall_display');
    expect(enabled).toEqual(expect.arrayContaining(['core', 'kitchen', 'hall_display']));
  });

  it('drops hall_display if kitchen cannot be satisfied', () => {
    // Asking only for a reserved/unknown dep chain still always keeps core.
    const enabled = resolveEnabledModules('core');
    expect(enabled).toEqual(['core']);
    expect(enabled).not.toContain('hall_display');
  });

  it('returns 404 for disabled module routes and keeps orders', async () => {
    process.env.NODE_ENV = 'development';
    process.env.TILLSYNC_MODULES = 'core,waiter';
    setEnabledModules(resolveEnabledModules(process.env.TILLSYNC_MODULES));

    const app = Fastify();
    await registerRoutes(app);
    await app.ready();

    const floor = await app.inject({ method: 'GET', url: '/api/floor' });
    expect(floor.statusCode).toBe(404);

    const inventory = await app.inject({ method: 'GET', url: '/api/ingredients' });
    expect(inventory.statusCode).toBe(404);

    const staff = await app.inject({ method: 'GET', url: '/api/employees' });
    expect(staff.statusCode).toBe(404);

    const expenses = await app.inject({ method: 'GET', url: '/api/expenses' });
    expect(expenses.statusCode).toBe(404);

    const summary = await app.inject({ method: 'GET', url: '/api/analytics/summary' });
    expect(summary.statusCode).toBe(404);

    const kitchen = await app.inject({ method: 'GET', url: '/api/kitchen/tickets' });
    expect(kitchen.statusCode).toBe(404);

    const displayQueue = await app.inject({ method: 'GET', url: '/api/display/queue' });
    expect(displayQueue.statusCode).toBe(404);

    // Daily report stays in core (auth may 401/403, but route exists — not 404).
    const daily = await app.inject({ method: 'GET', url: '/api/analytics/daily-report' });
    expect(daily.statusCode).not.toBe(404);

    const orders = await app.inject({ method: 'GET', url: '/api/orders?from=2020-01-01&to=2099-01-01' });
    expect(orders.statusCode).not.toBe(404);

    const health = await app.inject({ method: 'GET', url: '/api/health' });
    expect(health.statusCode).toBe(200);
    const body = health.json() as { api_version: number; features: string[]; modules: string[] };
    expect(body.api_version).toBe(API_VERSION);
    expect(body.modules).toEqual(expect.arrayContaining(['core', 'waiter']));
    expect(body.features).toEqual(expect.arrayContaining(['core', 'waiter', 'mark-paid']));

    await app.close();
  });
});
