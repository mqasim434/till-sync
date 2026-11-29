/**
 * Live edge-case harness against a running TillSync host.
 * Usage: node scripts/live_edge_cases.mjs [baseUrl]
 * Default: http://127.0.0.1:3100
 */
import { randomUUID } from 'node:crypto';

const BASE = (process.argv[2] || 'http://127.0.0.1:3100').replace(/\/$/, '');
const results = [];

function ok(name, detail = '') {
  results.push({ name, pass: true, detail });
  console.log(`  ✓ ${name}${detail ? ` — ${detail}` : ''}`);
}
function fail(name, detail) {
  results.push({ name, pass: false, detail: String(detail) });
  console.error(`  ✗ ${name} — ${detail}`);
}

async function req(method, path, { body, headers, expectStatus } = {}) {
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers: {
      'content-type': 'application/json',
      ...(headers || {}),
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  let data;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = text;
  }
  if (expectStatus != null && res.status !== expectStatus) {
    const err = new Error(`expected ${expectStatus} got ${res.status}: ${text}`);
    err.status = res.status;
    err.data = data;
    throw err;
  }
  return { status: res.status, data };
}

function auth(user) {
  return { 'x-user-id': user.user_id, 'x-user-role': user.role };
}

async function main() {
  console.log(`\nTillSync live edge cases → ${BASE}\n`);

  // --- health ---
  try {
    const { data } = await req('GET', '/api/health', { expectStatus: 200 });
    if (!data?.ok) throw new Error(JSON.stringify(data));
    ok('health', `api_version=${data.api_version}`);
    if (Number(data.api_version) < 5) {
      fail('health api_version', `want >=5 for stock/recipes, got ${data.api_version}`);
    } else {
      ok('health api_version >= 5');
    }
  } catch (e) {
    fail('health', e.message);
    console.error('\nHost not reachable. Aborting.\n');
    process.exit(1);
  }

  // --- auth ---
  let admin;
  try {
    const { data } = await req('POST', '/api/auth/login', {
      body: { name: 'Admin', pin: process.env.ADMIN_PIN || '1234' },
      expectStatus: 200,
    });
    admin = data;
    ok('login Admin', admin.role);
  } catch (e) {
    fail('login Admin', e.message);
    process.exit(1);
  }

  try {
    await req('POST', '/api/auth/login', {
      body: { name: 'Admin', pin: '0000' },
      expectStatus: 401,
    });
    ok('login rejects wrong PIN (401)');
  } catch (e) {
    fail('login rejects wrong PIN', e.message);
  }

  try {
    await req('POST', '/api/auth/login', {
      body: { name: 'Admin', pin: '12' },
      expectStatus: 400,
    });
    ok('login rejects short PIN (400)');
  } catch (e) {
    fail('login rejects short PIN', e.message);
  }

  // --- settings address limit (production bug) ---
  try {
    await req('PATCH', '/api/settings', {
      headers: auth(admin),
      body: { address: 'x'.repeat(240) },
      expectStatus: 200,
    });
    ok('settings address accepts 240 chars');
  } catch (e) {
    fail('settings address 240', e.message);
  }
  try {
    await req('PATCH', '/api/settings', {
      headers: auth(admin),
      body: { address: 'x'.repeat(241) },
      expectStatus: 400,
    });
    ok('settings address rejects 241 chars');
  } catch (e) {
    fail('settings address 241', e.message);
  }

  // --- catalog ---
  const productId = randomUUID();
  const variantId = randomUUID();
  try {
    await req('POST', '/api/products', {
      headers: auth(admin),
      body: {
        id: productId,
        name: `Edge Burger ${productId.slice(0, 8)}`,
        price_cents: 500,
        stock_qty: 20,
        track_qty: true,
        available: true,
        category: 'Test',
        variants: [{ id: variantId, name: 'Large', price_cents: 700 }],
      },
      expectStatus: 200,
    });
    ok('create tracked product with variant');
  } catch (e) {
    // some hosts return 201
    if (String(e.message).includes('got 201')) ok('create tracked product with variant', '201');
    else fail('create product', e.message);
  }

  // --- floor ---
  let hallId;
  let tableId;
  try {
    const hallName = `EdgeHall-${Date.now()}`;
    const { data } = await req('POST', '/api/halls', {
      headers: auth(admin),
      body: { name: hallName },
      expectStatus: 201,
    });
    hallId = data.hall.id;
    const { data: t } = await req('POST', '/api/tables', {
      headers: auth(admin),
      body: { hall_id: hallId, name: `E${String(Date.now()).slice(-4)}` },
      expectStatus: 201,
    });
    tableId = t.table.id;
    ok('create hall + table');
  } catch (e) {
    fail('create hall/table', e.message);
  }

  // --- inventory ---
  let ingredientId;
  try {
    const createdIng = await req('POST', '/api/ingredients', {
      headers: auth(admin),
      body: {
        id: randomUUID(),
        name: `Flour-${Date.now()}`,
        unit: 'g',
        stock_qty: 1000,
        low_stock_qty: 100,
      },
    });
    if (![200, 201].includes(createdIng.status)) {
      throw new Error(`status ${createdIng.status}: ${JSON.stringify(createdIng.data)}`);
    }
    const data = createdIng.data;
    ingredientId = data.ingredient?.id;
    if (!ingredientId) throw new Error(JSON.stringify(data));
    ok('create ingredient', `stock=${data.ingredient.stock_qty}`);

    const recv = await req('POST', `/api/ingredients/${ingredientId}/receive`, {
      headers: auth(admin),
      body: { delta: 500, note: 'live edge' },
      expectStatus: 200,
    });
    if (recv.data.ingredient.stock_qty !== 1500) {
      throw new Error(`expected 1500 got ${recv.data.ingredient.stock_qty}`);
    }
    ok('receive ingredient +500 → 1500');

    await req('PUT', `/api/products/${productId}/recipes`, {
      headers: auth(admin),
      body: {
        recipes: [
          {
            variant_id: null,
            lines: [{ ingredient_id: ingredientId, qty: 50 }],
          },
        ],
      },
      expectStatus: 200,
    });
    ok('attach product recipe');
  } catch (e) {
    fail('inventory/recipe', e.message);
  }

  // --- orders: place / double-book / idempotent / cancel restock ---
  const orderA = randomUUID();
  try {
    const { data } = await req('POST', '/api/sync/orders', {
      body: {
        id: orderA,
        placed_by_user_id: admin.user_id,
        order_type: 'dine_in',
        table_id: tableId,
        total_cents: 500,
        items: [
          {
            id: randomUUID(),
            product_id: productId,
            qty: 2,
            unit_price_cents: 500,
          },
        ],
      },
      expectStatus: 200,
    });
    if (data.status !== 'synced') throw new Error(JSON.stringify(data));
    ok('place dine-in order (synced)');

    // recipe should have deducted 100g
    if (ingredientId) {
      const { data: ings } = await req('GET', '/api/ingredients?all=1', {
        headers: auth(admin),
        expectStatus: 200,
      });
      const flour = ings.ingredients.find((i) => i.id === ingredientId);
      if (flour?.stock_qty !== 1400) {
        fail('recipe deduct on sale', `expected 1400 got ${flour?.stock_qty}`);
      } else {
        ok('recipe deduct on sale', '1000+500-100=1400');
      }
    }

    const again = await req('POST', '/api/sync/orders', {
      body: {
        id: orderA,
        placed_by_user_id: admin.user_id,
        order_type: 'dine_in',
        table_id: tableId,
        total_cents: 500,
        items: [
          {
            id: randomUUID(),
            product_id: productId,
            qty: 2,
            unit_price_cents: 500,
          },
        ],
      },
      expectStatus: 200,
    });
    if (again.data.status !== 'already_synced') {
      fail('idempotent re-submit', again.data.status);
    } else {
      ok('idempotent re-submit → already_synced');
    }

    {
      const res = await req('POST', '/api/sync/orders', {
        body: {
          id: randomUUID(),
          placed_by_user_id: admin.user_id,
          order_type: 'dine_in',
          table_id: tableId,
          total_cents: 500,
          items: [
            {
              id: randomUUID(),
              product_id: productId,
              qty: 1,
              unit_price_cents: 500,
            },
          ],
        },
      });
      const msg = JSON.stringify(res.data).toLowerCase();
      if (res.status >= 400 && msg.includes('occupied')) {
        ok('rejects second open order on same table', `HTTP ${res.status}`);
      } else {
        fail('double-book table', `HTTP ${res.status} ${msg}`);
      }
    }
  } catch (e) {
    fail('place dine-in', e.message);
  }

  // takeaway with over-long table/ref
  try {
    await req('POST', '/api/sync/orders', {
      body: {
        id: randomUUID(),
        placed_by_user_id: admin.user_id,
        order_type: 'takeaway',
        table_number: 'x'.repeat(41),
        total_cents: 500,
        items: [
          {
            id: randomUUID(),
            product_id: productId,
            qty: 1,
            unit_price_cents: 500,
          },
        ],
      },
      expectStatus: 400,
    });
    ok('rejects table_number > 40');
  } catch (e) {
    fail('table_number limit', e.message);
  }

  try {
    await req('POST', '/api/sync/orders', {
      body: {
        id: randomUUID(),
        placed_by_user_id: admin.user_id,
        order_type: 'takeaway',
        note: 'x'.repeat(401),
        total_cents: 500,
        items: [
          {
            id: randomUUID(),
            product_id: productId,
            qty: 1,
            unit_price_cents: 500,
          },
        ],
      },
      expectStatus: 400,
    });
    ok('rejects note > 400');
  } catch (e) {
    fail('note limit', e.message);
  }

  // pay flow: use a non-recipe product so ingredient math stays isolated
  const payProductId = randomUUID();
  try {
    await req('POST', '/api/products', {
      headers: auth(admin),
      body: {
        id: payProductId,
        name: `Pay Item ${payProductId.slice(0, 6)}`,
        price_cents: 700,
        stock_qty: 50,
        track_qty: true,
        available: true,
      },
      expectStatus: 200,
    });
  } catch (e) {
    fail('create pay-flow product', e.message);
  }

  const orderPay = randomUUID();
  try {
    await req('POST', '/api/sync/orders', {
      body: {
        id: orderPay,
        placed_by_user_id: admin.user_id,
        order_type: 'takeaway',
        total_cents: 700,
        items: [
          {
            id: randomUUID(),
            product_id: payProductId,
            qty: 1,
            unit_price_cents: 700,
          },
        ],
      },
      expectStatus: 200,
    });

    {
      const blocked = await req('PATCH', `/api/orders/${orderPay}/mark-paid`, {
        headers: auth(admin),
      });
      if (blocked.status === 400) ok('mark-paid blocked before bill print');
      else fail('mark-paid before print', `HTTP ${blocked.status} ${JSON.stringify(blocked.data)}`);
    }

    const billed = await req('PATCH', `/api/orders/${orderPay}/service-charge`, {
      headers: auth(admin),
      body: { service_charge_cents: 50 },
      expectStatus: 200,
    });
    ok('apply service charge / print bill', billed.data.printed ? 'printed' : 'charge kept');

    const paid = await req('PATCH', `/api/orders/${orderPay}/mark-paid`, {
      headers: auth(admin),
      expectStatus: 200,
    });
    const status = paid.data.order?.payment_status;
    if (status !== 'paid') fail('mark paid', JSON.stringify(paid.data));
    else ok('mark paid');
  } catch (e) {
    fail('pay flow', e.message);
  }

  // cancel restocks
  try {
    await req('PATCH', `/api/orders/${orderA}/cancel`, {
      headers: auth(admin),
      expectStatus: 200,
    });
    ok('cancel open dine-in order');
    if (ingredientId) {
      const { data: ings } = await req('GET', '/api/ingredients?all=1', {
        headers: auth(admin),
        expectStatus: 200,
      });
      const flour = ings.ingredients.find((i) => i.id === ingredientId);
      if (flour?.stock_qty !== 1500) {
        fail('cancel restocks recipe', `expected 1500 got ${flour?.stock_qty}`);
      } else {
        ok('cancel restocks recipe ingredients');
      }
    }
  } catch (e) {
    fail('cancel order', e.message);
  }

  // waiter cannot patch settings
  try {
    const waiterName = `Waiter${Date.now().toString().slice(-6)}`;
    const created = await req('POST', '/api/users', {
      headers: auth(admin),
      body: { name: waiterName, pin: '4321', role: 'waiter' },
      expectStatus: 201,
    });
    const waiterLogin = await req('POST', '/api/auth/login', {
      body: { name: waiterName, pin: '4321' },
      expectStatus: 200,
    });
    await req('PATCH', '/api/settings', {
      headers: auth(waiterLogin.data),
      body: { restaurant_name: 'Hacked' },
      expectStatus: 403,
    });
    ok('waiter forbidden from settings patch');
    void created;
  } catch (e) {
    fail('waiter RBAC', e.message);
  }

  // staff
  try {
    const emp = await req('POST', '/api/employees', {
      headers: auth(admin),
      body: {
        name: `Staff-${Date.now().toString().slice(-5)}`,
        joining_date: '2024-01-01',
        job_title: 'Cook',
      },
      expectStatus: 201,
    });
    ok('create employee', emp.data.employee?.name || emp.data.name);
  } catch (e) {
    fail('create employee', e.message);
  }

  const passed = results.filter((r) => r.pass).length;
  const failed = results.filter((r) => !r.pass).length;
  console.log(`\nDone: ${passed} passed, ${failed} failed (${results.length} checks)\n`);
  process.exit(failed ? 1 : 0);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
