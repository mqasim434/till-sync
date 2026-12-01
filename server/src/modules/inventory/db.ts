import { randomUUID } from 'node:crypto';
import type Database from 'better-sqlite3';
import type {
  Ingredient,
  IngredientMovement,
  IngredientUnit,
  Recipe,
  RecipeLine,
  RecipeLineView,
  RecipeView,
} from '../../types';
import { db, getExisting } from '../../core/db/connection';

export function migrateInventoryDb(_db: Database.Database): void {
  _db.exec(`
    CREATE TABLE IF NOT EXISTS ingredients (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL UNIQUE,
      unit TEXT NOT NULL,
      stock_qty REAL NOT NULL DEFAULT 0,
      low_stock_qty REAL NOT NULL DEFAULT 0,
      active INTEGER NOT NULL DEFAULT 1,
      updated_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS recipes (
      id TEXT PRIMARY KEY,
      product_id TEXT NOT NULL,
      variant_id TEXT,
      updated_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS recipe_lines (
      id TEXT PRIMARY KEY,
      recipe_id TEXT NOT NULL REFERENCES recipes(id) ON DELETE CASCADE,
      ingredient_id TEXT NOT NULL REFERENCES ingredients(id),
      qty REAL NOT NULL
    );
    CREATE TABLE IF NOT EXISTS ingredient_movements (
      id TEXT PRIMARY KEY,
      ingredient_id TEXT NOT NULL,
      delta REAL NOT NULL,
      reason TEXT NOT NULL,
      order_id TEXT,
      note TEXT,
      created_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_recipes_product_id ON recipes(product_id);
    CREATE INDEX IF NOT EXISTS idx_recipe_lines_recipe_id ON recipe_lines(recipe_id);
    CREATE INDEX IF NOT EXISTS idx_ingredient_movements_ingredient_id ON ingredient_movements(ingredient_id);
  `);
}

function parseVariants(raw: string | null | undefined): Array<{ id: string; name: string; price_cents: number }> {
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw) as unknown;
    if (!Array.isArray(parsed)) return [];
    return parsed
      .filter((v): v is { id: string; name: string; price_cents: number } =>
        !!v && typeof v === 'object' && typeof (v as { id?: unknown }).id === 'string',
      )
      .map((v) => ({
        id: String(v.id),
        name: String((v as { name?: unknown }).name ?? ''),
        price_cents: Number((v as { price_cents?: unknown }).price_cents ?? 0),
      }));
  } catch {
    return [];
  }
}

export const ingredients = {
  list(includeInactive = false): Ingredient[] {
    if (includeInactive) {
      return db.prepare('SELECT * FROM ingredients ORDER BY name COLLATE NOCASE').all() as Ingredient[];
    }
    return db
      .prepare('SELECT * FROM ingredients WHERE active = 1 ORDER BY name COLLATE NOCASE')
      .all() as Ingredient[];
  },

  getById(id: string): Ingredient | undefined {
    return getExisting<Ingredient>('ingredients', id);
  },

  getByName(name: string): Ingredient | undefined {
    return db
      .prepare('SELECT * FROM ingredients WHERE lower(name) = lower(?)')
      .get(name.trim()) as Ingredient | undefined;
  },

  upsert(input: {
    id?: string;
    name: string;
    unit: IngredientUnit;
    stock_qty?: number;
    low_stock_qty?: number;
    active?: number;
  }): Ingredient {
    const now = new Date().toISOString();
    const id = input.id?.trim() || randomUUID();
    const existing = ingredients.getById(id);
    const row = {
      id,
      name: input.name.trim(),
      unit: input.unit,
      stock_qty: input.stock_qty ?? existing?.stock_qty ?? 0,
      low_stock_qty: input.low_stock_qty ?? existing?.low_stock_qty ?? 0,
      active: input.active === 0 ? 0 : 1,
      updated_at: now,
    };
    if (existing) {
      db.prepare(`
        UPDATE ingredients
        SET name = @name, unit = @unit, stock_qty = @stock_qty, low_stock_qty = @low_stock_qty,
            active = @active, updated_at = @updated_at
        WHERE id = @id
      `).run(row);
    } else {
      db.prepare(`
        INSERT INTO ingredients (id, name, unit, stock_qty, low_stock_qty, active, updated_at)
        VALUES (@id, @name, @unit, @stock_qty, @low_stock_qty, @active, @updated_at)
      `).run(row);
    }
    return ingredients.getById(id)!;
  },

  applyDelta(id: string, delta: number): Ingredient | undefined {
    const now = new Date().toISOString();
    // Never allow ingredient stock below zero (oversell clamps at 0).
    db.prepare(`
      UPDATE ingredients SET stock_qty = MAX(0, stock_qty + @delta), updated_at = @now WHERE id = @id
    `).run({ id, delta, now });
    return ingredients.getById(id);
  },

  setQty(id: string, stockQty: number): Ingredient | undefined {
    const now = new Date().toISOString();
    db.prepare(`
      UPDATE ingredients SET stock_qty = @stock_qty, updated_at = @now WHERE id = @id
    `).run({ id, stock_qty: stockQty, now });
    return ingredients.getById(id);
  },
};

export const ingredientMovements = {
  insertIdempotent(movement: IngredientMovement): { row: IngredientMovement; inserted: boolean } {
    const existing = getExisting<IngredientMovement>('ingredient_movements', movement.id);
    if (existing) return { row: existing, inserted: false };
    db.prepare(`
      INSERT INTO ingredient_movements (id, ingredient_id, delta, reason, order_id, note, created_at)
      VALUES (@id, @ingredient_id, @delta, @reason, @order_id, @note, @created_at)
    `).run({
      ...movement,
      order_id: movement.order_id ?? null,
      note: movement.note ?? null,
    });
    return { row: getExisting<IngredientMovement>('ingredient_movements', movement.id)!, inserted: true };
  },

  listRecent(limit = 50): IngredientMovement[] {
    return db
      .prepare('SELECT * FROM ingredient_movements ORDER BY created_at DESC LIMIT ?')
      .all(limit) as IngredientMovement[];
  },
};

function hydrateRecipe(recipe: Recipe): RecipeView {
  const lines = db
    .prepare(
      `SELECT rl.*, i.name AS ingredient_name, i.unit AS ingredient_unit
       FROM recipe_lines rl
       LEFT JOIN ingredients i ON i.id = rl.ingredient_id
       WHERE rl.recipe_id = ?
       ORDER BY i.name COLLATE NOCASE`,
    )
    .all(recipe.id) as RecipeLineView[];
  return { ...recipe, lines };
}

export const recipes = {
  listByProduct(productId: string): RecipeView[] {
    const rows = db
      .prepare('SELECT * FROM recipes WHERE product_id = ? ORDER BY variant_id IS NOT NULL, variant_id')
      .all(productId) as Recipe[];
    return rows.map(hydrateRecipe);
  },

  listAll(): RecipeView[] {
    const rows = db.prepare('SELECT * FROM recipes ORDER BY product_id, variant_id').all() as Recipe[];
    return rows.map(hydrateRecipe);
  },

  getById(id: string): RecipeView | undefined {
    const row = getExisting<Recipe>('recipes', id);
    return row ? hydrateRecipe(row) : undefined;
  },

  /**
   * Resolve recipe for a sold line: prefer variant match by name→id, else product fallback (null variant).
   */
  resolveForSale(productId: string, variantName?: string | null): RecipeView | undefined {
    const all = recipes.listByProduct(productId);
    if (all.length === 0) return undefined;
    const product = getExisting<{ variants: string | null }>('products', productId);
    const variants = parseVariants(product?.variants);
    if (variantName && variantName.trim()) {
      const match = variants.find((v) => v.name === variantName.trim());
      if (match) {
        const byVariant = all.find((r) => r.variant_id === match.id);
        if (byVariant && byVariant.lines.length > 0) return byVariant;
      }
    }
    const fallback = all.find((r) => r.variant_id == null || r.variant_id === '');
    if (fallback && fallback.lines.length > 0) return fallback;
    return undefined;
  },

  /** Replace all recipes for a product with the given set. */
  replaceForProduct(
    productId: string,
    defs: Array<{
      variant_id?: string | null;
      lines: Array<{ ingredient_id: string; qty: number }>;
    }>,
  ): RecipeView[] {
    db.prepare('DELETE FROM recipe_lines WHERE recipe_id IN (SELECT id FROM recipes WHERE product_id = ?)').run(
      productId,
    );
    db.prepare('DELETE FROM recipes WHERE product_id = ?').run(productId);
    const now = new Date().toISOString();
    for (const def of defs) {
      const lines = def.lines.filter((l) => l.qty > 0 && l.ingredient_id);
      if (lines.length === 0) continue;
      const recipeId = randomUUID();
      db.prepare(`
        INSERT INTO recipes (id, product_id, variant_id, updated_at)
        VALUES (@id, @product_id, @variant_id, @updated_at)
      `).run({
        id: recipeId,
        product_id: productId,
        variant_id: def.variant_id?.trim() || null,
        updated_at: now,
      });
      for (const line of lines) {
        db.prepare(`
          INSERT INTO recipe_lines (id, recipe_id, ingredient_id, qty)
          VALUES (@id, @recipe_id, @ingredient_id, @qty)
        `).run({
          id: randomUUID(),
          recipe_id: recipeId,
          ingredient_id: line.ingredient_id,
          qty: line.qty,
        });
      }
    }
    return recipes.listByProduct(productId);
  },
};
