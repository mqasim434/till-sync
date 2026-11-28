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

/// Whether the product can appear / be sold on POS.
bool productIsInStock({
  required Product product,
  required List<Recipe> recipes,
  required List<Ingredient> ingredients,
  ProductVariant? variant,
}) {
  final forProduct = recipes.where((r) => r.productId == product.id && r.lines.isNotEmpty).toList();
  if (forProduct.isNotEmpty) {
    if (variant != null) {
      final recipe = resolveRecipe(product: product, recipes: recipes, variantId: variant.id);
      if (recipe == null) return true; // no recipe for this size → allow
      return recipeCanMake(recipe: recipe, ingredients: ingredients);
    }
    // Show on menu if any size (or default) can be made.
    if (product.variants.isEmpty) {
      final recipe = resolveRecipe(product: product, recipes: recipes);
      return recipe == null || recipeCanMake(recipe: recipe, ingredients: ingredients);
    }
    for (final v in product.variants) {
      final recipe = resolveRecipe(product: product, recipes: recipes, variantId: v.id);
      if (recipe == null) return true;
      if (recipeCanMake(recipe: recipe, ingredients: ingredients)) return true;
    }
    final fallback = resolveRecipe(product: product, recipes: recipes);
    return fallback != null && recipeCanMake(recipe: fallback, ingredients: ingredients);
  }

  if (!product.trackQty) return true;
  return product.stockQty > 0;
}
