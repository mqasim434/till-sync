import { CharacterSet, PrinterTypes, ThermalPrinter } from 'node-thermal-printer';
import { products, settings } from '../db/index';
import { isModuleEnabled } from '../modules';
import type { OrderWithItems } from '../../types';
import { hasRecentKitchenDevice } from '../../modules/kitchen/service';
import {
  getBankQrPrintBuffer,
  hasBankQr,
  wrapLine,
} from './receiptAssets';
import {
  clearPrinterCache,
  createWindowsThermalDriver,
  listWindowsPrinters,
  resolveThermalPrinterName,
} from './windowsPrinter';

/** When kitchen module is off, always print (today's behaviour). */
export function shouldPrintKitchenTicket(): boolean {
  if (!isModuleEnabled('kitchen')) return true;
  const mode = settings.get().kitchen_print_mode;
  if (mode === 'always') return true;
  if (mode === 'never') return false;
  return !hasRecentKitchenDevice();
}

/** 80mm paper ≈ 48 characters with Font A. */
const RECEIPT_WIDTH = 48;

/** Receipt header brand — venue name from settings, product fallback TillSync. */
function receiptBrand(): string {
  const name = settings.get().restaurant_name?.trim();
  return name && name.length > 0 ? name : 'TillSync';
}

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

function orderTypeLabel(order: OrderWithItems): string {
  switch (order.order_type) {
    case 'takeaway':
      return 'TAKEAWAY';
    case 'delivery':
      return 'DELIVERY';
    default:
      return 'DINE IN';
  }
}

async function createPrinter(preferredName?: string | null): Promise<ThermalPrinter> {
  const options: ConstructorParameters<typeof ThermalPrinter>[0] = {
    type: PrinterTypes.EPSON,
    interface: 'printer:auto',
    width: RECEIPT_WIDTH,
    characterSet: CharacterSet.PC437_USA,
    removeSpecialCharacters: false,
    lineCharacter: '-',
    options: { timeout: 60000 },
  };

  if (process.platform === 'win32') {
    const name = await resolveThermalPrinterName(preferredName);
    console.info('[print] using printer:', name);
    options.interface = `printer:${name}`;
    options.driver = createWindowsThermalDriver(name);
  }

  return new ThermalPrinter(options);
}

async function assertConnected(printer: ThermalPrinter): Promise<void> {
  try {
    const connected = await printer.isPrinterConnected();
    if (!connected) {
      throw new Error('Printer reports as not connected');
    }
  } catch (err) {
    // node-thermal-printer throws `false` when missing; our driver now implements getPrinter.
    if (err === false) {
      throw new Error('Printer not available (isPrinterConnected returned false)');
    }
    throw err;
  }
}

async function printCustomerReceipt(order: OrderWithItems): Promise<boolean> {
  const cfg = settings.get();
  const currency = cfg.currency;
  const taxBps = cfg.tax_bps;
  const subtotal = order.items.reduce((sum, i) => sum + i.qty * i.unit_price_cents, 0);
  const tax = Math.round((subtotal * taxBps) / 10_000);
  const service = order.service_charge_cents ?? 0;
  const when = new Date(order.created_at);

  try {
    const printer = await createPrinter(cfg.customer_printer || cfg.kitchen_printer || null);
    await assertConnected(printer);

    // ----- Header (ESC/POS Font A — thermal printers cannot use custom TTF fonts) -----
    printer.setTypeFontA();
    printer.alignCenter();
    printer.bold(true);
    printer.setTextDoubleHeight();
    printer.setTextDoubleWidth();
    printer.println(receiptBrand().toUpperCase());
    printer.setTextNormal();
    printer.bold(false);
    printer.newLine();
    printer.bold(true);
    printer.println('CUSTOMER RECEIPT');
    printer.bold(false);
    printer.drawLine('=');

    if (cfg.address.trim()) {
      for (const line of wrapLine(cfg.address, RECEIPT_WIDTH)) {
        printer.println(line);
      }
    }
    if (cfg.contact_phone.trim()) {
      printer.println(`Tel: ${cfg.contact_phone.trim()}`);
    }
    printer.drawLine('=');

    // ----- Order meta (bold only — double-height stretches ODR-xx) -----
    printer.alignLeft();
    printer.bold(true);
    printer.println(`ORDER  ${order.display_id}`);
    printer.bold(false);
    printer.println(`Type     ${orderTypeLabel(order)}`);
    if (order.source === 'online') {
      printer.println('Source   ONLINE / PHONE');
      if (order.table_number) printer.println(`Phone    ${order.table_number}`);
    } else if (order.table_number) {
      printer.println(`Table    ${order.table_number}`);
    } else {
      printer.println('Table    Walk-in / counter');
    }
    if (order.note) {
      for (const line of wrapLine(`Note     ${order.note}`, RECEIPT_WIDTH)) {
        printer.println(line);
      }
    }
    printer.println(`Date     ${when.toLocaleDateString()}`);
    printer.println(`Time     ${when.toLocaleTimeString()}`);
    printer.drawLine('=');

    // ----- Items -----
    printer.bold(true);
    printer.println('ITEMS');
    printer.bold(false);
    printer.drawLine('-');
    for (const item of order.items) {
      const label = `${item.product_name ?? itemName(item.product_id)}${item.variant_name ? ` (${item.variant_name})` : ''}`;
      printer.bold(true);
      printer.println(`${item.qty} x ${label}`);
      printer.bold(false);
      printer.leftRight(
        `  @ ${money(item.unit_price_cents, currency)}`,
        money(item.qty * item.unit_price_cents, currency),
      );
    }
    printer.drawLine('=');

    // ----- Totals -----
    printer.leftRight('Subtotal', money(subtotal, currency));
    if (taxBps > 0) printer.leftRight(`Tax (${(taxBps / 100).toFixed(0)}%)`, money(tax, currency));
    if (service > 0) {
      printer.leftRight(
        order.order_type === 'delivery' ? 'Delivery' : 'Service',
        money(service, currency),
      );
    }
    printer.drawLine('-');
    printer.alignLeft();
    printer.bold(true);
    printer.leftRight('TOTAL', money(order.total_cents, currency));
    printer.bold(false);
    printer.drawLine('=');

    // ----- Pay QR -----
    const bankQrPng = getBankQrPrintBuffer();
    if (bankQrPng) {
      printer.alignCenter();
      printer.bold(true);
      printer.println('SCAN TO PAY');
      printer.bold(false);
      printer.println('Bank / JazzCash / Easypaisa');
      printer.newLine();
      try {
        await printer.printImageBuffer(bankQrPng);
      } catch (err) {
        console.warn('[print] bank QR failed:', err);
      }
      printer.newLine();
      printer.drawLine('=');
    }

    // ----- Footer -----
    printer.alignCenter();
    printer.bold(true);
    printer.println('Thank you for dining with us!');
    printer.bold(false);
    printer.println(receiptBrand());
    printer.println('TillSync');
    printer.newLine();
    printer.println(order.display_id);
    printer.newLine();
    printer.newLine();
    printer.cut();
    await printer.execute();
    return true;
  } catch (err) {
    console.warn('[print] customer receipt error:', err);
    throw err instanceof Error ? err : new Error(String(err));
  }
}

async function printKitchenTicket(order: OrderWithItems): Promise<boolean> {
  try {
    const cfg = settings.get();
    const printer = await createPrinter(cfg.kitchen_printer || cfg.customer_printer || null);
    await assertConnected(printer);

    printer.alignCenter();
    printer.setTypeFontA();
    printer.bold(true);
    printer.println('KITCHEN TICKET');
    printer.bold(false);
    printer.drawLine('=');
    printer.alignLeft();
    printer.bold(true);
    printer.println(`Order  ${order.display_id}`);
    printer.bold(false);
    printer.println(orderTypeLabel(order));
    printer.println(
      order.source === 'online'
        ? 'ONLINE / PHONE'
        : order.table_number
          ? `TABLE  ${order.table_number}`
          : 'COUNTER / WALK-IN',
    );
    printer.println(new Date(order.created_at).toLocaleString());
    printer.drawLine('=');
    for (const item of order.items) {
      printer.bold(true);
      printer.println(
        `${item.qty}  ${item.product_name ?? itemName(item.product_id)}${item.variant_name ? ` (${item.variant_name})` : ''}`,
      );
      printer.bold(false);
    }
    if (order.note) {
      printer.drawLine();
      printer.println(`NOTE: ${order.note}`);
    }
    printer.drawLine('=');
    printer.newLine();
    printer.cut();
    await printer.execute();
    return true;
  } catch (err) {
    console.warn('[print] kitchen ticket error:', err);
    throw err instanceof Error ? err : new Error(String(err));
  }
}

/** Text preview used by tests / logging — mirrors customer receipt without images. */
export function formatCustomerReceipt(order: OrderWithItems): string[] {
  const cfg = settings.get();
  const taxBps = cfg.tax_bps;
  const currency = cfg.currency;
  const subtotal = order.items.reduce((sum, i) => sum + i.qty * i.unit_price_cents, 0);
  const tax = Math.round((subtotal * taxBps) / 10_000);
  const lines = [
    receiptBrand().toUpperCase(),
    ...wrapLine(cfg.address, RECEIPT_WIDTH),
    cfg.contact_phone ? `Tel: ${cfg.contact_phone}` : '',
    '-'.repeat(RECEIPT_WIDTH),
    `Order  ${order.display_id}`,
    orderTypeLabel(order),
  ].filter(Boolean);

  if (order.source === 'online') {
    lines.push('ONLINE / PHONE');
    if (order.table_number) lines.push(`Phone  ${order.table_number}`);
  } else if (order.table_number) {
    lines.push(`Table  ${order.table_number}`);
  } else {
    lines.push('Walk-in / counter');
  }
  if (order.note) lines.push(...wrapLine(`Customer  ${order.note}`, RECEIPT_WIDTH));
  lines.push(new Date(order.created_at).toLocaleString(), '-'.repeat(RECEIPT_WIDTH));
  for (const item of order.items) {
    const label = `${item.product_name ?? itemName(item.product_id)}${item.variant_name ? ` (${item.variant_name})` : ''}`;
    lines.push(`${item.qty} x ${label}`);
    lines.push(`    ${money(item.unit_price_cents, currency)}   ${money(item.qty * item.unit_price_cents, currency)}`);
  }
  lines.push('-'.repeat(RECEIPT_WIDTH));
  lines.push(`Subtotal       ${money(subtotal, currency)}`);
  if (taxBps > 0) lines.push(`Tax            ${money(tax, currency)}`);
  const service = order.service_charge_cents ?? 0;
  if (service > 0) {
    lines.push(
      order.order_type === 'delivery'
        ? `Delivery       ${money(service, currency)}`
        : `Service        ${money(service, currency)}`,
    );
  }
  lines.push(`TOTAL          ${money(order.total_cents, currency)}`);
  lines.push('-'.repeat(RECEIPT_WIDTH));
  if (hasBankQr()) lines.push('SCAN TO PAY (QR on print)');
  lines.push('Thank you for dining with us!');
  return lines;
}

export function formatKitchenTicket(order: OrderWithItems): string[] {
  const lines = [
    'KITCHEN TICKET',
    '='.repeat(RECEIPT_WIDTH),
    `Order  ${order.display_id}`,
    orderTypeLabel(order),
    order.source === 'online' ? 'ONLINE / PHONE' : order.table_number ? `TABLE  ${order.table_number}` : 'COUNTER / WALK-IN',
    new Date(order.created_at).toLocaleString(),
    '='.repeat(RECEIPT_WIDTH),
  ];
  for (const item of order.items) {
    lines.push(
      `${item.qty}  ${item.product_name ?? itemName(item.product_id)}${item.variant_name ? ` (${item.variant_name})` : ''}`,
    );
  }
  if (order.note) {
    lines.push('-'.repeat(RECEIPT_WIDTH));
    lines.push(`NOTE: ${order.note}`);
  }
  lines.push('='.repeat(RECEIPT_WIDTH));
  return lines;
}

export async function printOrderReceipts(
  order: OrderWithItems,
  options: { customer?: boolean; kitchen?: boolean } = { customer: true, kitchen: true },
): Promise<{ customer: boolean; kitchen: boolean; error?: string }> {
  if (process.env.TILLSYNC_SKIP_PRINT === '1') {
    return { customer: true, kitchen: true };
  }
  const wantCustomer = options.customer !== false;
  const wantKitchen = options.kitchen !== false;

  let customerOk = !wantCustomer;
  let kitchenOk = !wantKitchen;
  let error: string | undefined;

  if (wantCustomer) {
    try {
      customerOk = await printCustomerReceipt(order);
    } catch (err) {
      customerOk = false;
      error = err instanceof Error ? err.message : String(err);
      console.warn('[print] customer receipt failed for', order.id, error);
    }
  }

  if (wantKitchen && shouldPrintKitchenTicket()) {
    try {
      kitchenOk = await printKitchenTicket(order);
    } catch (err) {
      kitchenOk = false;
      const msg = err instanceof Error ? err.message : String(err);
      error = error ? `${error}; ${msg}` : msg;
      console.warn('[print] kitchen ticket failed for', order.id, msg);
    }
  } else if (wantKitchen) {
    kitchenOk = true;
  }

  return { customer: customerOk, kitchen: kitchenOk, error };
}

/** Booth finalize: customer receipt only (kitchen already printed on place/edit). */
export async function printCustomerBill(order: OrderWithItems): Promise<boolean> {
  if (process.env.TILLSYNC_SKIP_PRINT === '1') return true;

  const result = await printOrderReceipts(order, { customer: true, kitchen: false });
  if (!result.customer) {
    throw new Error(result.error ?? 'Customer bill print failed');
  }
  return true;
}

export async function testPrintAll(): Promise<{
  customer: boolean;
  kitchen: boolean;
  printer?: string;
  error?: string;
}> {
  clearPrinterCache();
  const cfg = settings.get();
  let printerName: string | undefined;
  try {
    printerName = await resolveThermalPrinterName(cfg.customer_printer || cfg.kitchen_printer || null);
  } catch (err) {
    return {
      customer: false,
      kitchen: false,
      error: err instanceof Error ? err.message : String(err),
    };
  }

  const sample: OrderWithItems = {
    id: '00000000-0000-0000-0000-000000000001',
    placed_by_user_id: 'test',
    table_number: '12',
    status: 'placed',
    total_cents: 150000,
    service_charge_cents: 0,
    note: 'Test print',
    created_at: new Date().toISOString(),
    cancelled_at: null,
    cancelled_by_user_id: null,
    printed_at: null,
    synced_at: null,
    source: 'tablet',
    order_type: 'dine_in',
    payment_status: 'unpaid',
    paid_at: null,
    display_no: 1,
    day_key: new Date().toISOString().slice(0, 10),
    display_id: 'ODR-01',
    items: [
      {
        id: 'i1',
        order_id: '00000000-0000-0000-0000-000000000001',
        product_id: 'p1',
        qty: 1,
        unit_price_cents: 150000,
        product_name: 'Sample Item',
        variant_name: null,
      },
    ],
  };
  const result = await printOrderReceipts(sample, { customer: true, kitchen: true });
  return { ...result, printer: printerName };
}

export async function getPrintDiagnostics(): Promise<{
  printers: Array<{ name: string; isDefault: boolean }>;
  selected: string | null;
  configured_customer: string;
  configured_kitchen: string;
}> {
  clearPrinterCache();
  const cfg = settings.get();
  const printers = await listWindowsPrinters();
  let selected: string | null = null;
  try {
    selected = await resolveThermalPrinterName(cfg.customer_printer || cfg.kitchen_printer || null);
  } catch {
    selected = null;
  }
  return {
    printers,
    selected,
    configured_customer: cfg.customer_printer,
    configured_kitchen: cfg.kitchen_printer,
  };
}
