import { describe, expect, it } from 'vitest';
import { z } from 'zod';
import { Limits } from '../src/validation/limits';
import { loginBody } from '../src/core/routes/auth';
import { categoryNameBody } from '../src/core/routes/categories';
import { hallBody, tableBody } from '../src/modules/tables/routes';
import { ingredientBody, inventoryAdjustBody } from '../src/modules/inventory/routes';
import { orderSubmitBody, orderUpdateBody } from '../src/core/routes/orders';
import { productUpsertBody } from '../src/core/routes/products';
import { settingsPatchBody } from '../src/core/routes/settings';
import { employeeBody } from '../src/modules/staff/routes';
import { userCreateBody } from '../src/core/routes/users';

function assertAcceptsAtMax(schema: z.ZodTypeAny, value: unknown, label: string) {
  const result = schema.safeParse(value);
  expect(result.success, `${label} should accept max-length value`).toBe(true);
}

function assertRejectsOverMax(schema: z.ZodTypeAny, value: unknown, label: string) {
  const result = schema.safeParse(value);
  expect(result.success, `${label} should reject over-max value`).toBe(false);
}

function str(n: number): string {
  return 'x'.repeat(n);
}

describe('Limits constants (client parity)', () => {
  it('matches the documented client ValidationLimits values', () => {
    expect(Limits.tableNumber).toBe(40);
    expect(Limits.orderNote).toBe(400);
    expect(Limits.variantName).toBe(80);
    expect(Limits.productName).toBe(120);
    expect(Limits.userName).toBe(80);
    expect(Limits.pinMin).toBe(4);
    expect(Limits.pinMax).toBe(8);
    expect(Limits.restaurantName).toBe(80);
    expect(Limits.contactPhone).toBe(40);
    expect(Limits.address).toBe(240);
    expect(Limits.printerName).toBe(200);
    expect(Limits.categoryName).toBe(40);
    expect(Limits.hallName).toBe(60);
    expect(Limits.diningTableName).toBe(40);
    expect(Limits.ingredientName).toBe(80);
    expect(Limits.inventoryNote).toBe(200);
    expect(Limits.expenseTitle).toBe(120);
    expect(Limits.expenseDescription).toBe(400);
  });
});

describe('settings string fields', () => {
  it('accepts address at 240 chars and rejects 241 (production bug guard)', () => {
    assertAcceptsAtMax(
      settingsPatchBody,
      { address: str(Limits.address) },
      'settings.address',
    );
    assertRejectsOverMax(
      settingsPatchBody,
      { address: str(Limits.address + 1) },
      'settings.address',
    );
  });

  it('enforces restaurant_name and contact_phone caps', () => {
    assertAcceptsAtMax(
      settingsPatchBody,
      { restaurant_name: str(Limits.restaurantName) },
      'settings.restaurant_name',
    );
    assertRejectsOverMax(
      settingsPatchBody,
      { restaurant_name: str(Limits.restaurantName + 1) },
      'settings.restaurant_name',
    );
    assertAcceptsAtMax(
      settingsPatchBody,
      { contact_phone: str(Limits.contactPhone) },
      'settings.contact_phone',
    );
    assertRejectsOverMax(
      settingsPatchBody,
      { contact_phone: str(Limits.contactPhone + 1) },
      'settings.contact_phone',
    );
  });
});

describe('order string fields', () => {
  const baseItem = {
    id: 'line-1',
    product_id: 'prod-1',
    qty: 1,
    unit_price_cents: 100,
  };

  const baseOrder = {
    id: 'order-1',
    placed_by_user_id: 'user-1',
    total_cents: 100,
    items: [baseItem],
  };

  it('accepts table_number / note at max and rejects over (cart address / customer)', () => {
    assertAcceptsAtMax(
      orderSubmitBody,
      { ...baseOrder, table_number: str(Limits.tableNumber), note: str(Limits.orderNote) },
      'orderSubmit.table_number+note',
    );
    assertRejectsOverMax(
      orderSubmitBody,
      { ...baseOrder, table_number: str(Limits.tableNumber + 1) },
      'orderSubmit.table_number',
    );
    assertRejectsOverMax(
      orderSubmitBody,
      { ...baseOrder, note: str(Limits.orderNote + 1) },
      'orderSubmit.note',
    );
  });

  it('enforces the same caps on order update', () => {
    assertRejectsOverMax(
      orderUpdateBody,
      {
        total_cents: 100,
        items: [baseItem],
        table_number: str(Limits.tableNumber + 1),
      },
      'orderUpdate.table_number',
    );
    assertRejectsOverMax(
      orderUpdateBody,
      {
        total_cents: 100,
        items: [baseItem],
        note: str(Limits.orderNote + 1),
      },
      'orderUpdate.note',
    );
  });
});

describe('catalog / floor / users / inventory / staff string fields', () => {
  it('product name, description, variant, category', () => {
    assertAcceptsAtMax(
      productUpsertBody,
      {
        name: str(Limits.productName),
        price_cents: 0,
        stock_qty: 0,
        description: str(Limits.orderNote),
        category: str(Limits.categoryName),
        variants: [{ id: 'v1', name: str(Limits.variantName), price_cents: 0 }],
      },
      'productUpsert',
    );
    assertRejectsOverMax(
      productUpsertBody,
      { name: str(Limits.productName + 1), price_cents: 0, stock_qty: 0 },
      'productUpsert.name',
    );
    assertRejectsOverMax(
      categoryNameBody,
      { name: str(Limits.categoryName + 1) },
      'category.name',
    );
  });

  it('hall and dining table names', () => {
    assertAcceptsAtMax(hallBody, { name: str(Limits.hallName) }, 'hall.name');
    assertRejectsOverMax(hallBody, { name: str(Limits.hallName + 1) }, 'hall.name');
    assertAcceptsAtMax(
      tableBody,
      { hall_id: 'h1', name: str(Limits.diningTableName) },
      'table.name',
    );
    assertRejectsOverMax(
      tableBody,
      { hall_id: 'h1', name: str(Limits.diningTableName + 1) },
      'table.name',
    );
  });

  it('user / login PIN and name', () => {
    assertAcceptsAtMax(
      userCreateBody,
      { name: str(Limits.userName), pin: str(Limits.pinMax) },
      'userCreate',
    );
    assertRejectsOverMax(
      userCreateBody,
      { name: str(Limits.userName + 1), pin: '1234' },
      'userCreate.name',
    );
    assertRejectsOverMax(
      userCreateBody,
      { name: 'Ada', pin: str(Limits.pinMax + 1) },
      'userCreate.pin',
    );
    assertRejectsOverMax(loginBody, { name: 'Ada', pin: '123' }, 'login.pin.min');
    assertRejectsOverMax(
      loginBody,
      { name: str(Limits.userName + 1), pin: '1234' },
      'login.name',
    );
  });

  it('ingredient name and inventory note', () => {
    assertAcceptsAtMax(
      ingredientBody,
      { name: str(Limits.ingredientName), unit: 'g' },
      'ingredient.name',
    );
    assertRejectsOverMax(
      ingredientBody,
      { name: str(Limits.ingredientName + 1), unit: 'g' },
      'ingredient.name',
    );
    assertAcceptsAtMax(
      inventoryAdjustBody,
      { delta: 1, note: str(Limits.inventoryNote) },
      'inventory.note',
    );
    assertRejectsOverMax(
      inventoryAdjustBody,
      { delta: 1, note: str(Limits.inventoryNote + 1) },
      'inventory.note',
    );
  });

  it('staff employee string fields', () => {
    assertAcceptsAtMax(
      employeeBody,
      {
        name: str(Limits.staffName),
        phone: str(Limits.staffPhone),
        email: str(Limits.staffEmail),
        job_title: str(Limits.staffJobTitle),
        joining_date: '2020-01-01',
        notes: str(Limits.staffNotes),
      },
      'employee',
    );
    assertRejectsOverMax(
      employeeBody,
      { name: str(Limits.staffName + 1), joining_date: '2020-01-01' },
      'employee.name',
    );
  });
});
