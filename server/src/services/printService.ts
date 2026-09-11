import { CharacterSet, PrinterTypes, ThermalPrinter } from 'node-thermal-printer';
import { products, settings } from '../db/db';
import type { OrderWithItems } from '../types';

function money(cents: number, currency = 'PKR'): string {
  const amount = (cents / 100).toFixed(2);
  switch (currency) {
    case 'USD':
      return `$${amount}`;
    case 'EUR':
      return `€${amount}`;
    case 'GBP':
      return `£${amount}`;
    case 'INR':
      return `₹${amount}`;
    case 'AED':
      return `AED ${amount}`;
    case 'SAR':
      return `SAR ${amount}`;
    default:
      return `Rs ${amount}`;
  }
}

function itemName(productId: string): string {
  return products.getById(productId)?.name ?? 'Item';
}

export function formatCustomerReceipt(order: OrderWithItems): string[] {
  const cfg = settings.get();
  const brand = cfg.restaurant_name;
  const taxBps = cfg.tax_bps;
  const currency = cfg.currency;
  const subtotal = order.items.reduce((sum, i) => sum + i.qty * i.unit_price_cents, 0);
  const tax = Math.round((subtotal * taxBps) / 10_000);
  const lines = [
    brand.toUpperCase(),
    'TillSync',
    '--------------------------------',
    `Order  ${order.display_id}`,
    order.source === 'online'
      ? 'ONLINE / PHONE'
      : order.table_number
        ? `Table  ${order.table_number}`
        : 'Walk-in / counter',
  ];
  if (order.source === 'online' && order.table_number) lines.push(`Phone  ${order.table_number}`);
  if (order.note) lines.push(`Customer  ${order.note}`);
  lines.push(new Date(order.created_at).toLocaleString(), '--------------------------------');
  for (const item of order.items) {
    const label = `${item.product_name ?? itemName(item.product_id)}${item.variant_name ? ` (${item.variant_name})` : ''}`;
    lines.push(`${item.qty} x ${label}`);
    lines.push(`    ${money(item.unit_price_cents, currency)}   ${money(item.qty * item.unit_price_cents, currency)}`);
  }
  lines.push('--------------------------------');
  lines.push(`Subtotal       ${money(subtotal, currency)}`);
  if (taxBps > 0) lines.push(`Tax            ${money(tax, currency)}`);
  const service = order.service_charge_cents ?? 0;
  if (service > 0) lines.push(`Service        ${money(service, currency)}`);
  lines.push(`TOTAL          ${money(order.total_cents, currency)}`);
  lines.push('--------------------------------');
  lines.push('Thank you');
  return lines;
}

export function formatKitchenTicket(order: OrderWithItems): string[] {
  const lines = [
    'KITCHEN TICKET',
    '================================',
    `Order  ${order.display_id}`,
    order.source === 'online' ? 'ONLINE / PHONE' : order.table_number ? `TABLE  ${order.table_number}` : 'COUNTER / WALK-IN',
    new Date(order.created_at).toLocaleString(),
    '================================',
  ];
  for (const item of order.items) {
    lines.push(
      `${item.qty}  ${item.product_name ?? itemName(item.product_id)}${item.variant_name ? ` (${item.variant_name})` : ''}`,
    );
  }
  if (order.note) {
    lines.push('--------------------------------');
    lines.push(`NOTE: ${order.note}`);
  }
  lines.push('================================');
  return lines;
}

async function printToInterface(interfacePath: string, lines: string[], _kitchen: boolean): Promise<boolean> {
  const printer = new ThermalPrinter({
    type: PrinterTypes.EPSON,
    interface: interfacePath,
    characterSet: CharacterSet.PC852_LATIN2,
    removeSpecialCharacters: false,
    lineCharacter: '-',
    options: { timeout: 4000 },
  });

  try {
    const connected = await printer.isPrinterConnected();
    if (!connected) return false;

    printer.alignCenter();
    printer.bold(true);
    printer.println(lines[0] ?? '');
    printer.bold(false);
    printer.alignLeft();
    for (const line of lines.slice(1)) {
      printer.println(line);
    }
    printer.newLine();
    printer.cut();
    await printer.execute();
    return true;
  } catch {
    return false;
  }
}

export async function printOrderReceipts(order: OrderWithItems): Promise<boolean> {
  const cfg = settings.get();
  const customer = cfg.customer_printer.trim();
  const kitchen = cfg.kitchen_printer.trim();
  const fallback = customer || kitchen;

  if (!fallback) {
    console.warn('[print] no printer configured — skipping auto-print for', order.id);
    return false;
  }

  const customerLines = formatCustomerReceipt(order);
  const kitchenLines = formatKitchenTicket(order);

  let ok = true;
  if (customer) {
    const printed = await printToInterface(customer, customerLines, false);
    if (!printed) {
      console.warn('[print] customer receipt failed for', order.id);
      ok = false;
    }
  } else {
    const printed = await printToInterface(fallback, customerLines, false);
    if (!printed) ok = false;
  }

  if (kitchen && kitchen !== customer) {
    const printed = await printToInterface(kitchen, kitchenLines, true);
    if (!printed) {
      console.warn('[print] kitchen ticket failed for', order.id);
      ok = false;
    }
  } else {
    const printed = await printToInterface(fallback, kitchenLines, true);
    if (!printed) ok = false;
  }

  return ok;
}

export async function testPrintAll(): Promise<{ customer: boolean; kitchen: boolean }> {
  const sample: OrderWithItems = {
    id: '00000000-0000-0000-0000-000000000001',
    placed_by_user_id: 'test',
    table_number: '12',
    status: 'placed',
    total_cents: 0,
    note: 'Test print',
    created_at: new Date().toISOString(),
    cancelled_at: null,
    cancelled_by_user_id: null,
    printed_at: null,
    synced_at: null,
    source: 'tablet',
    display_no: 1,
    day_key: new Date().toISOString().slice(0, 10),
    display_id: 'ODR-01',
    items: [],
  };
  const cfg = settings.get();
  const customerPath = cfg.customer_printer || cfg.kitchen_printer;
  const kitchenPath = cfg.kitchen_printer || cfg.customer_printer;
  const customer = customerPath
    ? await printToInterface(customerPath, formatCustomerReceipt(sample), false)
    : false;
  const kitchen = kitchenPath
    ? await printToInterface(kitchenPath, formatKitchenTicket(sample), true)
    : false;
  return { customer, kitchen };
}
