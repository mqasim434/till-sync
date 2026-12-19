import { businessDays, db, expenses } from '../db/db';
import type { AnalyticsSummary, DailyReport, PnlSummary } from '../types';

function localDate(d = new Date()): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

export function getDailyReport(date?: string): DailyReport {
  const day = date ?? businessDays.current().day_key;

  const totals = db
    .prepare(
      `SELECT
         COUNT(*) AS order_count,
         COALESCE(SUM(total_cents), 0) AS total_sale,
         COALESCE(SUM(
           CASE WHEN COALESCE(order_type, 'dine_in') = 'delivery'
             THEN COALESCE(service_charge_cents, 0) ELSE 0 END
         ), 0) AS delivery_charge,
         COALESCE(SUM(
           CASE WHEN COALESCE(order_type, 'dine_in') != 'delivery'
             THEN COALESCE(service_charge_cents, 0) ELSE 0 END
         ), 0) AS service_charge
       FROM orders
       WHERE status != 'cancelled'
         AND COALESCE(payment_status, 'unpaid') = 'paid'
         AND day_key = ?`,
    )
    .get(day) as {
    order_count: number;
    total_sale: number;
    delivery_charge: number;
    service_charge: number;
  };

  const products = db
    .prepare(
      `SELECT
         oi.product_id AS product_id,
         COALESCE(NULLIF(TRIM(p.name), ''), 'Unknown item') AS name,
         oi.variant_name AS variant_name,
         SUM(oi.qty) AS qty_sold,
         SUM(oi.qty * oi.unit_price_cents) AS revenue_cents
       FROM order_items oi
       JOIN orders o ON o.id = oi.order_id
       LEFT JOIN products p ON p.id = oi.product_id
       WHERE o.status != 'cancelled'
         AND COALESCE(o.payment_status, 'unpaid') = 'paid'
         AND o.day_key = ?
       GROUP BY oi.product_id, COALESCE(NULLIF(TRIM(p.name), ''), 'Unknown item'), oi.variant_name
       ORDER BY name COLLATE NOCASE DESC, variant_name COLLATE NOCASE DESC`,
    )
    .all(day) as Array<{
    product_id: string;
    name: string;
    variant_name: string | null;
    qty_sold: number;
    revenue_cents: number;
  }>;

  const mapped = products.map((r) => ({
    product_id: r.product_id,
    name: r.name,
    variant_name: r.variant_name ?? null,
    qty_sold: Number(r.qty_sold),
    revenue_cents: Number(r.revenue_cents),
  }));

  // Explicit Z→A on the label the UI shows (name + variant). Do not rely on SQL alone —
  // a stale host process can still return qty order until dist is restarted.
  mapped.sort((a, b) => {
    const labelA = `${a.name}${a.variant_name ? ` (${a.variant_name})` : ''}`.toLocaleLowerCase();
    const labelB = `${b.name}${b.variant_name ? ` (${b.variant_name})` : ''}`.toLocaleLowerCase();
    return labelB.localeCompare(labelA, undefined, { sensitivity: 'base' });
  });

  const itemsSubtotal = mapped.reduce((sum, r) => sum + r.revenue_cents, 0);

  return {
    date: day,
    order_count: Number(totals.order_count),
    total_sale_cents: Number(totals.total_sale),
    items_subtotal_cents: itemsSubtotal,
    service_charge_cents: Number(totals.service_charge),
    delivery_charge_cents: Number(totals.delivery_charge),
    products: mapped,
  };
}

export function getAnalyticsSummary(from?: string, to?: string): AnalyticsSummary {
  const fromDay = from ?? localDate();
  const toDay = to ?? localDate();

  const totals = db
    .prepare(
      `SELECT
         COALESCE(SUM(total_cents), 0) AS revenue,
         COUNT(*) AS order_count
       FROM orders
       WHERE status != 'cancelled'
         AND COALESCE(payment_status, 'unpaid') = 'paid'
         AND day_key >= ?
         AND day_key <= ?`,
    )
    .get(fromDay, toDay) as { revenue: number; order_count: number };

  const top = db
    .prepare(
      `SELECT p.id AS product_id, p.name AS name,
              SUM(oi.qty) AS qty_sold,
              SUM(oi.qty * oi.unit_price_cents) AS revenue_cents
       FROM order_items oi
       JOIN orders o ON o.id = oi.order_id
       JOIN products p ON p.id = oi.product_id
       WHERE o.status != 'cancelled'
         AND COALESCE(o.payment_status, 'unpaid') = 'paid'
         AND o.day_key >= ?
         AND o.day_key <= ?
       GROUP BY p.id
       ORDER BY qty_sold DESC
       LIMIT 10`,
    )
    .all(fromDay, toDay) as AnalyticsSummary['top_products'];

  const byDay = db
    .prepare(
      `SELECT day_key AS day,
              SUM(total_cents) AS revenue_cents,
              COUNT(*) AS order_count
       FROM orders
       WHERE status != 'cancelled'
         AND COALESCE(payment_status, 'unpaid') = 'paid'
         AND day_key >= ?
         AND day_key <= ?
       GROUP BY day_key
       ORDER BY day_key ASC`,
    )
    .all(fromDay, toDay) as AnalyticsSummary['revenue_by_day'];

  return {
    from: fromDay,
    to: toDay,
    total_revenue_cents: Number(totals.revenue),
    order_count: Number(totals.order_count),
    top_products: top.map((r) => ({
      ...r,
      qty_sold: Number(r.qty_sold),
      revenue_cents: Number(r.revenue_cents),
    })),
    revenue_by_day: byDay.map((r) => ({
      ...r,
      revenue_cents: Number(r.revenue_cents),
      order_count: Number(r.order_count),
    })),
  };
}

/** Paid / non-cancelled sales vs expenses for a date range (day_key / spent_at date). */
export function getPnlSummary(from?: string, to?: string): PnlSummary {
  const businessToday = businessDays.current().day_key;
  const fromDay = (from ?? businessToday).slice(0, 10);
  const toDay = (to ?? businessToday).slice(0, 10);

  const salesRow = db
    .prepare(
      `SELECT COALESCE(SUM(total_cents), 0) AS sales_cents
       FROM orders
       WHERE status != 'cancelled'
         AND COALESCE(payment_status, 'unpaid') = 'paid'
         AND day_key >= ?
         AND day_key <= ?`,
    )
    .get(fromDay, toDay) as { sales_cents: number };

  const expenseList = expenses.list({ from: fromDay, to: toDay });
  const expensesCents = expenseList.reduce((sum, e) => sum + e.amount_cents, 0);

  const byCategoryRaw = db
    .prepare(
      `SELECT e.category_id AS category_id,
              c.name AS name,
              COALESCE(SUM(e.amount_cents), 0) AS amount_cents
       FROM expenses e
       JOIN expense_categories c ON c.id = e.category_id
       WHERE e.deleted = 0
         AND substr(e.spent_at, 1, 10) >= ?
         AND substr(e.spent_at, 1, 10) <= ?
       GROUP BY e.category_id, c.name
       ORDER BY amount_cents DESC, c.name COLLATE NOCASE`,
    )
    .all(fromDay, toDay) as Array<{
    category_id: string;
    name: string;
    amount_cents: number;
  }>;

  const salesCents = Number(salesRow.sales_cents);
  return {
    from: fromDay,
    to: toDay,
    sales_cents: salesCents,
    expenses_cents: expensesCents,
    net_cents: salesCents - expensesCents,
    by_category: byCategoryRaw.map((r) => ({
      category_id: r.category_id,
      name: r.name,
      amount_cents: Number(r.amount_cents),
    })),
    expenses: expenseList,
  };
}
