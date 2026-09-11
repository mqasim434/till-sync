export type UserRole = 'admin' | 'waiter';
export type OrderStatus = 'placed' | 'cancelled';
export type SyncStatus = 'synced' | 'already_synced';

export interface User {
  id: string;
  name: string;
  pin_hash: string;
  role: UserRole;
  active: number;
  created_at: string;
  updated_at: string;
}

export type PublicUser = Omit<User, 'pin_hash'>;

export interface Product {
  id: string;
  name: string;
  sku: string | null;
  price_cents: number;
  stock_qty: number;
  category: string | null;
  description: string | null;
  image_url: string | null;
  available: number;
  track_qty: number;
  variants: string | null;
  deleted?: number;
  updated_at: string;
}

export interface Category {
  id: string;
  name: string;
  sort_order: number;
  created_at: string;
}

export interface ProductVariant {
  id: string;
  name: string;
  price_cents: number;
}

export type ServiceChargeMode = 'manual' | 'fixed';

export interface Order {
  id: string;
  placed_by_user_id: string;
  table_number: string | null;
  status: OrderStatus;
  total_cents: number;
  service_charge_cents?: number;
  note: string | null;
  created_at: string;
  cancelled_at: string | null;
  cancelled_by_user_id: string | null;
  printed_at: string | null;
  synced_at: string | null;
  source: 'tablet' | 'online';
  day_key?: string | null;
  display_no?: number | null;
}

export interface OrderItem {
  id: string;
  order_id: string;
  product_id: string;
  qty: number;
  unit_price_cents: number;
  variant_name?: string | null;
}

export interface OrderItemView extends OrderItem {
  product_name?: string;
}

export interface OrderWithItems extends Order {
  items: OrderItemView[];
  placed_by_name?: string;
  display_id: string;
}

export interface StockMovement {
  id: string;
  product_id: string;
  delta: number;
  reason: string;
  order_id: string | null;
  created_at: string;
}

export interface SubmitOrderPayload {
  id: string;
  placed_by_user_id: string;
  table_number?: string | null;
  note?: string | null;
  total_cents: number;
  service_charge_cents?: number;
  created_at?: string;
  source?: 'tablet' | 'online';
  items: Array<{
    id: string;
    product_id: string;
    qty: number;
    unit_price_cents: number;
    variant_name?: string | null;
  }>;
}

export interface AnalyticsSummary {
  from: string;
  to: string;
  total_revenue_cents: number;
  order_count: number;
  top_products: Array<{ product_id: string; name: string; qty_sold: number; revenue_cents: number }>;
  revenue_by_day: Array<{ day: string; revenue_cents: number; order_count: number }>;
}

export interface HostSettings {
  restaurant_name: string;
  customer_printer: string;
  kitchen_printer: string;
  tax_bps: number;
  currency: string;
  service_charge_mode: ServiceChargeMode;
  service_charge_bps: number;
}

export type WsIncoming =
  | { type: 'sync.push'; entity_type: 'order'; payload: SubmitOrderPayload }
  | { type: 'heartbeat.ping'; user_id?: string };

export type WsOutgoing =
  | { type: 'sync.ack'; id: string; status: SyncStatus | 'error'; error?: string; order?: OrderWithItems }
  | { type: 'heartbeat.pong' }
  | { type: 'order.created'; order: OrderWithItems }
  | { type: 'order.cancelled'; order_id: string; order: OrderWithItems }
  | { type: 'catalog.updated'; product: Product }
  | { type: 'catalog.deleted'; product_id: string }
  | { type: 'categories.updated'; categories: Category[] }
  | { type: 'stock.updated'; product_id: string; new_qty: number }
  | { type: 'users.updated'; users: User[] };
