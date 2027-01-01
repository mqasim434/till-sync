/**
 * Single source of truth for string field caps.
 * Keep in sync with client `ValidationLimits` (client/lib/domain/validation_limits.dart).
 */
export const Limits = {
  /** Order table / address / phone / ref on the cart slip. */
  tableNumber: 40,
  /** Order customer name / product description. */
  orderNote: 400,
  variantName: 80,
  productName: 120,
  userName: 80,
  pinMin: 4,
  pinMax: 8,
  restaurantName: 80,
  contactPhone: 40,
  /** Settings “Address on receipt”. */
  address: 240,
  printerName: 200,
  categoryName: 40,
  hallName: 60,
  diningTableName: 40,
  /** Data-URL (base64) product images; keep large enough for multi‑MB photos. */
  imageUrl: 15_000_000,
  ingredientName: 80,
  inventoryNote: 200,
  staffName: 80,
  staffPhone: 40,
  staffEmail: 120,
  staffJobTitle: 80,
  staffNotes: 400,
  expenseTitle: 120,
  expenseDescription: 400,
  customerName: 80,
  customerPhone: 40,
  customerNotes: 400,
} as const;

export type LimitKey = keyof typeof Limits;
