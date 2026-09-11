import { db } from '../db/db';
import type { AnalyticsSummary } from '../types';

function startOfDay(isoDate: string): string {
  return `${isoDate}T00:00:00.000`;
}

function endExclusive(isoDate: string): string {
  const d = new Date(`${isoDate}T00:00:00`);
  d.setDate(d.getDate() + 1);
  return d.toISOString();
}

function localDate(d = new Date()): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

export function getAnalyticsSummary(from?: string, to?: string): AnalyticsSummary {
  const fromDay = from ?? localDate();
  const toDay = to ?? localDate();
  const fromIso = startOfDay(fromDay);
  const toIso = endExclusive(toDay);

  const totals = db
    .prepare(
      `SELECT
         COALESCE(SUM(total_cents), 0) AS revenue,
         COUNT(*) AS order_count
       FROM orders
       WHERE status != 'cancelled'
         AND created_at >= ?
         AND created_at < ?`,
    )
    .get(fromIso, toIso) as { revenue: number; order_count: number };

  const top = db
    .prepare(
      `SELECT p.id AS product_id, p.name AS name,
              SUM(oi.qty) AS qty_sold,
              SUM(oi.qty * oi.unit_price_cents) AS revenue_cents
       FROM order_items oi
       JOIN orders o ON o.id = oi.order_id
       JOIN products p ON p.id = oi.product_id
       WHERE o.status != 'cancelled'
         AND o.created_at >= ?
         AND o.created_at < ?
       GROUP BY p.id
       ORDER BY qty_sold DESC
       LIMIT 10`,
    )
    .all(fromIso, toIso) as AnalyticsSummary['top_products'];

  const byDay = db
    .prepare(
      `SELECT substr(created_at, 1, 10) AS day,
              SUM(total_cents) AS revenue_cents,
              COUNT(*) AS order_count
       FROM orders
       WHERE status != 'cancelled'
         AND created_at >= ?
         AND created_at < ?
       GROUP BY day
       ORDER BY day ASC`,
    )
    .all(fromIso, toIso) as AnalyticsSummary['revenue_by_day'];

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
