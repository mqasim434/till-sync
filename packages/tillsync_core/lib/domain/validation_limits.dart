/// Client-side caps that match host Zod schemas
/// (`server/src/validation/limits.ts` → `Limits`).
class ValidationLimits {
  /// Order table / address / phone / ref on the cart slip.
  static const tableNumber = 40;

  /// Order customer name / product description.
  static const orderNote = 400;
  static const variantName = 80;
  static const productName = 120;
  static const userName = 80;
  static const pinMin = 4;
  static const pinMax = 8;
  static const restaurantName = 80;
  static const contactPhone = 40;

  /// Settings “Address on receipt” (`Limits.address` on server).
  static const restaurantAddress = 240;
  static const printerName = 200;
  static const categoryName = 40;
  static const hallName = 60;
  static const diningTableName = 40;
  static const ingredientName = 80;
  static const inventoryNote = 200;
  static const staffName = 80;
  static const staffPhone = 40;
  static const staffEmail = 120;
  static const staffJobTitle = 80;
  static const staffNotes = 400;
  static const expenseTitle = 120;
  static const expenseDescription = 400;
  static const customerName = 80;
  static const customerPhone = 40;
  static const customerNotes = 400;

  /// Menu search is client-only; keep typed queries bounded.
  static const menuSearch = 80;
}
