import { randomUUID } from 'node:crypto';
import type Database from 'better-sqlite3';
import type { Expense, ExpenseCategory, ExpenseView } from '../../types';
import { db, getExisting } from '../../core/db/connection';

function seedExpenseCategories(): void {
  const count = db.prepare('SELECT COUNT(*) AS c FROM expense_categories').get() as { c: number };
  if (count.c > 0) return;
  const now = new Date().toISOString();
  const defaults = ['Rent', 'Utilities', 'Supplies', 'Wages', 'Other'];
  const insert = db.prepare(
    `INSERT INTO expense_categories (id, name, sort_order, created_at) VALUES (?, ?, ?, ?)`,
  );
  defaults.forEach((name, i) => {
    insert.run(randomUUID(), name, i, now);
  });
}

export function migrateExpensesDb(_db: Database.Database): void {
  _db.exec(`
    CREATE TABLE IF NOT EXISTS expense_categories (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL UNIQUE,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS expenses (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      description TEXT,
      category_id TEXT NOT NULL REFERENCES expense_categories(id),
      amount_cents INTEGER NOT NULL,
      image_url TEXT,
      spent_at TEXT NOT NULL,
      created_by_user_id TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      deleted INTEGER NOT NULL DEFAULT 0
    );
    CREATE INDEX IF NOT EXISTS idx_expenses_spent_at ON expenses(spent_at);
    CREATE INDEX IF NOT EXISTS idx_expenses_category_id ON expenses(category_id);
  `);
  // seed uses module db handle
  const prev = db;
  void prev;
  seedExpenseCategories();
}

export const expenseCategories = {
  list(): ExpenseCategory[] {
    return db
      .prepare('SELECT * FROM expense_categories ORDER BY sort_order, name COLLATE NOCASE')
      .all() as ExpenseCategory[];
  },

  getById(id: string): ExpenseCategory | undefined {
    return getExisting<ExpenseCategory>('expense_categories', id);
  },

  getByName(name: string): ExpenseCategory | undefined {
    return db
      .prepare('SELECT * FROM expense_categories WHERE lower(name) = lower(?)')
      .get(name) as ExpenseCategory | undefined;
  },

  insert(name: string): ExpenseCategory {
    const max = db
      .prepare('SELECT COALESCE(MAX(sort_order), -1) as m FROM expense_categories')
      .get() as { m: number };
    const row: ExpenseCategory = {
      id: randomUUID(),
      name,
      sort_order: max.m + 1,
      created_at: new Date().toISOString(),
    };
    db.prepare(
      `INSERT INTO expense_categories (id, name, sort_order, created_at)
       VALUES (@id, @name, @sort_order, @created_at)`,
    ).run(row);
    return row;
  },

  update(id: string, name: string): ExpenseCategory | undefined {
    const existing = expenseCategories.getById(id);
    if (!existing) return undefined;
    db.prepare('UPDATE expense_categories SET name = ? WHERE id = ?').run(name, id);
    return expenseCategories.getById(id);
  },

  remove(id: string): boolean {
    const existing = expenseCategories.getById(id);
    if (!existing) return false;
    const used = db
      .prepare('SELECT COUNT(*) AS c FROM expenses WHERE category_id = ? AND deleted = 0')
      .get(id) as { c: number };
    if (used.c > 0) {
      throw new Error('Category is in use by expenses');
    }
    db.prepare('DELETE FROM expense_categories WHERE id = ?').run(id);
    return true;
  },
};

export const expenses = {
  list(opts?: { from?: string; to?: string }): ExpenseView[] {
    const from = opts?.from;
    const to = opts?.to;
    let sql = `
      SELECT e.*, c.name AS category_name
      FROM expenses e
      JOIN expense_categories c ON c.id = e.category_id
      WHERE e.deleted = 0`;
    const params: string[] = [];
    if (from) {
      sql += ` AND substr(e.spent_at, 1, 10) >= ?`;
      params.push(from.slice(0, 10));
    }
    if (to) {
      sql += ` AND substr(e.spent_at, 1, 10) <= ?`;
      params.push(to.slice(0, 10));
    }
    sql += ` ORDER BY e.spent_at DESC, e.created_at DESC`;
    return db.prepare(sql).all(...params) as ExpenseView[];
  },

  getById(id: string): ExpenseView | undefined {
    return db
      .prepare(
        `SELECT e.*, c.name AS category_name
         FROM expenses e
         JOIN expense_categories c ON c.id = e.category_id
         WHERE e.id = ?`,
      )
      .get(id) as ExpenseView | undefined;
  },

  upsert(input: {
    id?: string;
    title: string;
    description?: string | null;
    category_id: string;
    amount_cents: number;
    image_url?: string | null;
    spent_at: string;
    created_by_user_id?: string | null;
  }): ExpenseView {
    const now = new Date().toISOString();
    const id = input.id ?? randomUUID();
    const existing = getExisting<Expense>('expenses', id);
    const row: Expense = {
      id,
      title: input.title,
      description: input.description ?? null,
      category_id: input.category_id,
      amount_cents: input.amount_cents,
      image_url: input.image_url ?? null,
      spent_at: input.spent_at,
      created_by_user_id: existing?.created_by_user_id ?? input.created_by_user_id ?? null,
      created_at: existing?.created_at ?? now,
      updated_at: now,
      deleted: 0,
    };
    if (existing) {
      db.prepare(`
        UPDATE expenses SET
          title = @title,
          description = @description,
          category_id = @category_id,
          amount_cents = @amount_cents,
          image_url = @image_url,
          spent_at = @spent_at,
          updated_at = @updated_at,
          deleted = 0
        WHERE id = @id
      `).run(row);
    } else {
      db.prepare(`
        INSERT INTO expenses (
          id, title, description, category_id, amount_cents, image_url, spent_at,
          created_by_user_id, created_at, updated_at, deleted
        ) VALUES (
          @id, @title, @description, @category_id, @amount_cents, @image_url, @spent_at,
          @created_by_user_id, @created_at, @updated_at, @deleted
        )
      `).run(row);
    }
    return expenses.getById(id)!;
  },

  softDelete(id: string): boolean {
    const existing = getExisting<Expense>('expenses', id);
    if (!existing || existing.deleted === 1) return false;
    db.prepare(
      `UPDATE expenses SET deleted = 1, updated_at = ? WHERE id = ?`,
    ).run(new Date().toISOString(), id);
    return true;
  },
};
