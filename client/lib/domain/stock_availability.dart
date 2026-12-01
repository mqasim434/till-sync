import 'models/models.dart';

Recipe? resolveRecipe({
  required Product product,
  required List<Recipe> recipes,
  String? variantName,
  String? variantId,
}) {
  final forProduct = recipes.where((r) => r.productId == product.id).toList();
  if (forProduct.isEmpty) return null;

  String? resolvedVariantId = variantId;
  if (resolvedVariantId == null && variantName != null && variantName.trim().isNotEmpty) {
    for (final v in product.variants) {
      if (v.name == variantName.trim()) {
        resolvedVariantId = v.id;
        break;
      }
    }
  }

  if (resolvedVariantId != null) {
    for (final r in forProduct) {
      if (r.variantId == resolvedVariantId && r.lines.isNotEmpty) return r;
    }
  }
  for (final r in forProduct) {
    if ((r.variantId == null || r.variantId!.isEmpty) && r.lines.isNotEmpty) return r;
  }
  return null;
}

bool productHasRecipe({
  required String productId,
  required List<Recipe> recipes,
}) {
  return recipes.any((r) => r.productId == productId && r.lines.isNotEmpty);
}

bool recipeCanMake({
  required Recipe recipe,
  required List<Ingredient> ingredients,
  int qty = 1,
}) {
  if (recipe.lines.isEmpty) return true;
  final byId = {for (final i in ingredients) i.id: i};
  for (final line in recipe.lines) {
    final ing = byId[line.ingredientId];
    if (ing == null || !ing.active) return false;
    if (ing.stockQty < line.qty * qty) return false;
  }
  return true;
}

/// How many servings the recipe can make from current ingredient stock.
int estimatedServings({
  required Recipe recipe,
  required List<Ingredient> ingredients,
}) {
  if (recipe.lines.isEmpty) return 0;
  final byId = {for (final i in ingredients) i.id: i};
  var minCount = 1 << 30;
  for (final line in recipe.lines) {
    if (line.qty <= 0) continue;
    final ing = byId[line.ingredientId];
    if (ing == null || !ing.active) return 0;
    final can = (ing.stockQty / line.qty).floor();
    if (can < minCount) minCount = can;
  }
  if (minCount == 1 << 30) return 0;
  return minCount < 0 ? 0 : minCount;
}

/// Best estimate across default / any variant recipe for a product.
int? estimatedServingsForProduct({
  required Product product,
  required List<Recipe> recipes,
  required List<Ingredient> ingredients,
  ProductVariant? variant,
}) {
  if (!productHasRecipe(productId: product.id, recipes: recipes)) return null;
  if (variant != null) {
    final recipe = resolveRecipe(product: product, recipes: recipes, variantId: variant.id);
    if (recipe == null) return null;
    return estimatedServings(recipe: recipe, ingredients: ingredients);
  }
  if (product.variants.isEmpty) {
    final recipe = resolveRecipe(product: product, recipes: recipes);
    if (recipe == null) return null;
    return estimatedServings(recipe: recipe, ingredients: ingredients);
  }
  var best = 0;
  var any = false;
  for (final v in product.variants) {
    final recipe = resolveRecipe(product: product, recipes: recipes, variantId: v.id);
    if (recipe == null) continue;
    any = true;
    final n = estimatedServings(recipe: recipe, ingredients: ingredients);
    if (n > best) best = n;
  }
  final fallback = resolveRecipe(product: product, recipes: recipes);
  if (fallback != null) {
    any = true;
    final n = estimatedServings(recipe: fallback, ingredients: ingredients);
    if (n > best) best = n;
  }
  return any ? best : null;
}

/// Whether the product has enough stock for [qty] without a soft override.
/// Track-off products always return true.
bool productHasEnoughStock({
  required Product product,
  required List<Recipe> recipes,
  required List<Ingredient> ingredients,
  ProductVariant? variant,
  String? variantName,
  int qty = 1,
}) {
  if (!product.trackQty) return true;
  final forProduct = recipes.where((r) => r.productId == product.id && r.lines.isNotEmpty).toList();
  if (forProduct.isNotEmpty) {
    final recipe = resolveRecipe(
      product: product,
      recipes: recipes,
      variantId: variant?.id,
      variantName: variantName ?? variant?.name,
    );
    if (recipe == null) return true;
    return recipeCanMake(recipe: recipe, ingredients: ingredients, qty: qty);
  }
  return product.stockQty >= qty;
}

/// Names of cart lines that need a stock override for the given qty.
List<String> cartStockShortfalls({
  required List<({Product product, ProductVariant? variant, int qty})> lines,
  required List<Recipe> recipes,
  required List<Ingredient> ingredients,
}) {
  final short = <String>[];
  for (final line in lines) {
    if (!line.product.trackQty) continue;
    final ok = productHasEnoughStock(
      product: line.product,
      recipes: recipes,
      ingredients: ingredients,
      variant: line.variant,
      qty: line.qty,
    );
    if (!ok) {
      final label = line.variant == null
          ? line.product.name
          : '${line.product.name} (${line.variant!.name})';
      short.add(label);
    }
  }
  return short;
}

/// Whether the product can appear / be sold on POS without soft override.
/// Prefer [productHasEnoughStock] for cart checks; menu may still show out-of-stock items.
bool productIsInStock({
  required Product product,
  required List<Recipe> recipes,
  required List<Ingredient> ingredients,
  ProductVariant? variant,
}) {
  return productHasEnoughStock(
    product: product,
    recipes: recipes,
    ingredients: ingredients,
    variant: variant,
    qty: 1,
  );
}
