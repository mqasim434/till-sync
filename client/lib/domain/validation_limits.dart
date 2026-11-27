/// Client-side caps that match host Zod schemas (server/src/routes/*).
class ValidationLimits {
  static const tableNumber = 40; // address / phone / ref
  static const orderNote = 400; // customer name
  static const variantName = 80;
  static const productName = 120;
  static const userName = 80;
  static const pinMin = 4;
  static const pinMax = 8;
  static const restaurantName = 80;
  static const contactPhone = 40;
  static const restaurantAddress = 240;
  static const printerName = 200;
  static const categoryName = 40;
  static const hallName = 60;
  static const diningTableName = 40;
}
