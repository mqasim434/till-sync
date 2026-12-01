import 'models/models.dart';

/// Stock UI shows kg / L for mass/volume; DB stores g / ml.
/// Pieces are 1:1.
double ingredientDisplayFromBase(double baseQty, IngredientUnit unit) {
  if (unit == IngredientUnit.pcs) return baseQty;
  return baseQty / 1000;
}

double ingredientBaseFromDisplay(double displayQty, IngredientUnit unit) {
  if (unit == IngredientUnit.pcs) return displayQty;
  return displayQty * 1000;
}

/// Parse a stock dialog field (kg / L / pcs) into base units (g / ml / pcs).
double parseIngredientDisplayToBase(String raw, IngredientUnit unit) {
  final v = double.tryParse(raw.trim()) ?? 0;
  return ingredientBaseFromDisplay(v, unit);
}

/// Format base qty for an editable stock field (no unit suffix).
String formatIngredientFieldValue(double baseQty, IngredientUnit unit) {
  final display = ingredientDisplayFromBase(baseQty, unit);
  if (display == display.roundToDouble()) return '${display.round()}';
  return display.toStringAsFixed(unit == IngredientUnit.pcs ? 1 : 3);
}
