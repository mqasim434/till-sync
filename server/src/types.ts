export type UserRole = 'admin' | 'waiter' | 'kitchen';
export type OrderStatus = 'placed' | 'cancelled';
export type KitchenStatus = 'queued' | 'preparing' | 'ready' | 'served';
export type KitchenPrintMode = 'always' | 'when_no_kds' | 'never';
export type SyncStatus = 'synced' | 'already_synced';

export interface User {
  id: string;
  name: string;
  pin_hash: string;
  role: UserRole;
  active: number;
  /** JSON array of module ids, or null = role default (all licensed modules). */
  allowed_modules: string | null;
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
  /** Optional station for KDS filtering (grill, karahi, tandoor, …). */
  station?: string | null;
  created_at: string;
}

export interface ExpenseCategory {
  id: string;
  name: string;
  sort_order: number;
  created_at: string;
}

export interface Expense {
  id: string;
  title: string;
  description: string | null;
  category_id: string;
  amount_cents: number;
  image_url: string | null;
  spent_at: string;
  created_by_user_id: string | null;
  created_at: string;
  updated_at: string;
  deleted: number;
}

export interface ExpenseView extends Expense {
  category_name: string;
}

export interface PnlByCategory {
  category_id: string;
  name: string;
  amount_cents: number;
}

export interface PnlSummary {
  from: string;
  to: string;
  sales_cents: number;
  expenses_cents: number;
  net_cents: number;
  by_category: PnlByCategory[];
  expenses: ExpenseView[];
}

export interface Hall {
  id: string;
  name: string;
  sort_order: number;
  active: number;
  created_at: string;
}

export interface DiningTable {
  id: string;
  hall_id: string;
  name: string;
  sort_order: number;
  active: number;
  created_at: string;
}

export interface DiningTableView extends DiningTable {
  hall_name?: string;
  occupied: boolean;
  occupied_by_order_id?: string | null;
}

export interface FloorPlan {
  halls: Hall[];
  tables: DiningTableView[];
}

export interface ProductVariant {
  id: string;
  name: string;
  price_cents: number;
}

export type ServiceChargeMode = 'manual' | 'fixed';
export type OrderType = 'dine_in' | 'takeaway' | 'delivery';
export type PaymentStatus = 'unpaid' | 'paid';

export interface Order {
  id: string;
  placed_by_user_id: string;
  table_number: string | null;
  table_id?: string | null;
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
  order_type?: OrderType;
  payment_status?: PaymentStatus;
  paid_at?: string | null;
  day_key?: string | null;
  display_no?: number | null;
  kitchen_status?: KitchenStatus;
  kitchen_started_at?: string | null;
  kitchen_ready_at?: string | null;
  kitchen_served_at?: string | null;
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

/** Base units: grams, millilitres, or pieces. */
export type IngredientUnit = 'g' | 'ml' | 'pcs';

export interface Ingredient {
  id: string;
  name: string;
  unit: IngredientUnit;
  stock_qty: number;
  low_stock_qty: number;
  active: number;
  updated_at: string;
}

export interface Recipe {
  id: string;
  product_id: string;
  /** Null = applies when no variant / fallback recipe for the product. */
  variant_id: string | null;
  updated_at: string;
}

export interface RecipeLine {
  id: string;
  recipe_id: string;
  ingredient_id: string;
  /** Amount of ingredient consumed per 1 sold unit of the product/variant. */
  qty: number;
}

export interface RecipeLineView extends RecipeLine {
  ingredient_name?: string;
  ingredient_unit?: IngredientUnit;
}

export interface RecipeView extends Recipe {
  lines: RecipeLineView[];
}

export interface IngredientMovement {
  id: string;
  ingredient_id: string;
  delta: number;
  reason: string;
  order_id: string | null;
  note: string | null;
  created_at: string;
}

export interface SubmitOrderPayload {
  id: string;
  placed_by_user_id: string;
  table_number?: string | null;
  table_id?: string | null;
  note?: string | null;
  total_cents: number;
  service_charge_cents?: number;
  created_at?: string;
  source?: 'tablet' | 'online';
  order_type?: OrderType;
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

export interface DailyReport {
  date: string;
  order_count: number;
  total_sale_cents: number;
  items_subtotal_cents: number;
  service_charge_cents: number;
  delivery_charge_cents: number;
  products: Array<{
    product_id: string;
    name: string;
    variant_name: string | null;
    qty_sold: number;
    revenue_cents: number;
  }>;
}

export interface HostSettings {
  restaurant_name: string;
  contact_phone: string;
  address: string;
  customer_printer: string;
  kitchen_printer: string;
  tax_bps: number;
  currency: string;
  service_charge_mode: ServiceChargeMode;
  service_charge_bps: number;
  /** When kitchen module is on: always print, only if no KDS recently, or never. */
  kitchen_print_mode: KitchenPrintMode;
  /** Minutes before a kitchen ticket header turns red. */
  kitchen_alert_minutes: number;
  /** How long a ready order stays on the hall display (minutes). */
  hall_display_show_minutes: number;
  /** Footer message on the hall display. */
  hall_display_message: string;
  has_bank_qr?: boolean;
}

export interface Employee {
  id: string;
  name: string;
  phone: string | null;
  email: string | null;
  job_title: string | null;
  joining_date: string;
  active: number;
  notes: string | null;
  fingerprint_template: string | null;
  fingerprint_enrolled_at: string | null;
  created_at: string;
  updated_at: string;
}

export type EmployeePublic = Omit<Employee, 'fingerprint_template'> & {
  fingerprint_enrolled: boolean;
};

export interface AttendanceDay {
  id: string;
  employee_id: string;
  day_key: string;
  check_in_at: string | null;
  check_out_at: string | null;
  created_at: string;
  updated_at: string;
}

export interface AttendanceDayView extends AttendanceDay {
  employee_name: string;
  worked_minutes: number;
}

export interface SalarySlip {
  id: string;
  employee_id: string;
  from_date: string;
  to_date: string;
  hourly_rate_cents: number;
  total_minutes: number;
  days_worked: number;
  gross_cents: number;
  generated_at: string;
  generated_by_user_id: string | null;
}

export interface SalarySlipView extends SalarySlip {
  employee_name: string;
  employee_phone: string | null;
  employee_job_title: string | null;
}

export type WsIncoming =
  | { type: 'sync.push'; entity_type: 'order'; payload: SubmitOrderPayload }
  | { type: 'heartbeat.ping'; user_id?: string };

export type WsOutgoing =
  | { type: 'sync.ack'; id: string; status: SyncStatus | 'error'; error?: string; order?: OrderWithItems }
  | { type: 'heartbeat.pong' }
  | { type: 'order.created'; order: OrderWithItems }
  | { type: 'order.updated'; order: OrderWithItems }
  | {
      type: 'order.kitchen';
      order_id: string;
      kitchen_status: KitchenStatus;
      display_no: number | null;
      at: string;
    }
  | { type: 'order.cancelled'; order_id: string; order: OrderWithItems }
  | { type: 'catalog.updated'; product: Product }
  | { type: 'catalog.deleted'; product_id: string }
  | { type: 'categories.updated'; categories: Category[] }
  | { type: 'floor.updated'; floor: FloorPlan }
  | { type: 'stock.updated'; product_id: string; new_qty: number }
  | { type: 'ingredients.updated'; ingredients: Ingredient[] }
  | { type: 'ingredient.stock.updated'; ingredient_id: string; new_qty: number }
  | { type: 'recipes.updated'; product_id: string; recipes: RecipeView[] }
  | {
      type: 'users.updated';
      users: Array<Omit<User, 'allowed_modules'> & { allowed_modules: string[] | null }>;
    };

export interface Customer {
  id: string;
  name: string;
  phone: string;
  /** Normalised digits used to match callers. */
  phone_key: string;
  notes: string | null;
  created_at: string;
  updated_at: string;
}

export type CallOutcome = 'answered' | 'missed' | 'declined';

export interface CallLogView {
  id: string;
  /** Null when the caller withheld their number. */
  phone: string | null;
  outcome: CallOutcome;
  started_at: string;
  answered_at: string | null;
  ended_at: string;
  customer_id: string | null;
  customer_name: string | null;
}
