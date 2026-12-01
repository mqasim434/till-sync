import { randomUUID } from 'node:crypto';
import type Database from 'better-sqlite3';
import type {
  AttendanceDay,
  AttendanceDayView,
  Employee,
  EmployeePublic,
  SalarySlip,
  SalarySlipView,
} from '../../types';
import { columnExists, db, getExisting } from '../../core/db/connection';

export function migrateStaffDb(_db: Database.Database): void {
  _db.exec(`
    CREATE TABLE IF NOT EXISTS employees (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      phone TEXT,
      email TEXT,
      job_title TEXT,
      joining_date TEXT NOT NULL,
      active INTEGER NOT NULL DEFAULT 1,
      notes TEXT,
      fingerprint_template TEXT,
      fingerprint_enrolled_at TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_employees_name ON employees(name);
    CREATE TABLE IF NOT EXISTS attendance_days (
      id TEXT PRIMARY KEY,
      employee_id TEXT NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
      day_key TEXT NOT NULL,
      check_in_at TEXT,
      check_out_at TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      UNIQUE(employee_id, day_key)
    );
    CREATE INDEX IF NOT EXISTS idx_attendance_days_day ON attendance_days(day_key);
    CREATE INDEX IF NOT EXISTS idx_attendance_days_employee ON attendance_days(employee_id);
    CREATE TABLE IF NOT EXISTS salary_slips (
      id TEXT PRIMARY KEY,
      employee_id TEXT NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
      from_date TEXT NOT NULL,
      to_date TEXT NOT NULL,
      hourly_rate_cents INTEGER NOT NULL,
      total_minutes INTEGER NOT NULL,
      days_worked INTEGER NOT NULL DEFAULT 0,
      gross_cents INTEGER NOT NULL,
      generated_at TEXT NOT NULL,
      generated_by_user_id TEXT
    );
    CREATE INDEX IF NOT EXISTS idx_salary_slips_employee ON salary_slips(employee_id);
  `);
  if (!columnExists('salary_slips', 'days_worked')) {
    _db.exec(`ALTER TABLE salary_slips ADD COLUMN days_worked INTEGER NOT NULL DEFAULT 0`);
  }
}

function toEmployeePublic(row: Employee): EmployeePublic {
  const { fingerprint_template: _t, ...rest } = row;
  return {
    ...rest,
    fingerprint_enrolled: Boolean(row.fingerprint_template && row.fingerprint_template.length > 0),
  };
}

function localDayKeyFromDate(d = new Date()): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function workedMinutes(checkIn: string | null, checkOut: string | null): number {
  if (!checkIn || !checkOut) return 0;
  const a = Date.parse(checkIn);
  const b = Date.parse(checkOut);
  if (!Number.isFinite(a) || !Number.isFinite(b) || b <= a) return 0;
  return Math.round((b - a) / 60000);
}

export const employees = {
  list(activeOnly = false): EmployeePublic[] {
    const rows = (
      activeOnly
        ? db.prepare('SELECT * FROM employees WHERE active = 1 ORDER BY name').all()
        : db.prepare('SELECT * FROM employees ORDER BY name').all()
    ) as Employee[];
    return rows.map(toEmployeePublic);
  },

  getById(id: string): Employee | undefined {
    return getExisting<Employee>('employees', id);
  },

  getPublic(id: string): EmployeePublic | undefined {
    const row = employees.getById(id);
    return row ? toEmployeePublic(row) : undefined;
  },

  findByFingerprint(template: string): Employee | undefined {
    if (!template) return undefined;
    return db
      .prepare('SELECT * FROM employees WHERE fingerprint_template = ? AND active = 1')
      .get(template) as Employee | undefined;
  },

  create(input: {
    name: string;
    phone?: string | null;
    email?: string | null;
    job_title?: string | null;
    joining_date: string;
    notes?: string | null;
    active?: boolean;
  }): EmployeePublic {
    const now = new Date().toISOString();
    const row: Employee = {
      id: randomUUID(),
      name: input.name.trim(),
      phone: input.phone?.trim() || null,
      email: input.email?.trim() || null,
      job_title: input.job_title?.trim() || null,
      joining_date: input.joining_date,
      active: input.active === false ? 0 : 1,
      notes: input.notes?.trim() || null,
      fingerprint_template: null,
      fingerprint_enrolled_at: null,
      created_at: now,
      updated_at: now,
    };
    db.prepare(`
      INSERT INTO employees (
        id, name, phone, email, job_title, joining_date, active, notes,
        fingerprint_template, fingerprint_enrolled_at, created_at, updated_at
      ) VALUES (
        @id, @name, @phone, @email, @job_title, @joining_date, @active, @notes,
        @fingerprint_template, @fingerprint_enrolled_at, @created_at, @updated_at
      )
    `).run(row);
    return toEmployeePublic(row);
  },

  update(
    id: string,
    patch: Partial<{
      name: string;
      phone: string | null;
      email: string | null;
      job_title: string | null;
      joining_date: string;
      notes: string | null;
      active: boolean;
    }>,
  ): EmployeePublic {
    const existing = employees.getById(id);
    if (!existing) throw new Error('Employee not found');
    const next: Employee = {
      ...existing,
      name: patch.name?.trim() ?? existing.name,
      phone: patch.phone !== undefined ? patch.phone?.trim() || null : existing.phone,
      email: patch.email !== undefined ? patch.email?.trim() || null : existing.email,
      job_title: patch.job_title !== undefined ? patch.job_title?.trim() || null : existing.job_title,
      joining_date: patch.joining_date ?? existing.joining_date,
      notes: patch.notes !== undefined ? patch.notes?.trim() || null : existing.notes,
      active: patch.active === undefined ? existing.active : patch.active ? 1 : 0,
      updated_at: new Date().toISOString(),
    };
    db.prepare(`
      UPDATE employees SET
        name = @name, phone = @phone, email = @email, job_title = @job_title,
        joining_date = @joining_date, active = @active, notes = @notes, updated_at = @updated_at
      WHERE id = @id
    `).run(next);
    return toEmployeePublic(next);
  },

  enrollFingerprint(id: string, template: string): EmployeePublic {
    const existing = employees.getById(id);
    if (!existing) throw new Error('Employee not found');
    const trimmed = template.trim();
    if (!trimmed) throw new Error('Fingerprint template required');
    const clash = db
      .prepare('SELECT id FROM employees WHERE fingerprint_template = ? AND id != ?')
      .get(trimmed, id) as { id: string } | undefined;
    if (clash) throw new Error('This fingerprint is already enrolled to another staff member');
    const now = new Date().toISOString();
    db.prepare(`
      UPDATE employees SET fingerprint_template = ?, fingerprint_enrolled_at = ?, updated_at = ?
      WHERE id = ?
    `).run(trimmed, now, now, id);
    return employees.getPublic(id)!;
  },

  clearFingerprint(id: string): EmployeePublic {
    const existing = employees.getById(id);
    if (!existing) throw new Error('Employee not found');
    const now = new Date().toISOString();
    db.prepare(`
      UPDATE employees SET fingerprint_template = NULL, fingerprint_enrolled_at = NULL, updated_at = ?
      WHERE id = ?
    `).run(now, id);
    return employees.getPublic(id)!;
  },
};

export const attendance = {
  listByRange(fromDay: string, toDay: string, employeeId?: string): AttendanceDayView[] {
    const rows = (
      employeeId
        ? db
            .prepare(
              `SELECT a.*, e.name AS employee_name
               FROM attendance_days a
               JOIN employees e ON e.id = a.employee_id
               WHERE a.day_key >= ? AND a.day_key <= ? AND a.employee_id = ?
               ORDER BY a.day_key DESC, e.name ASC`,
            )
            .all(fromDay, toDay, employeeId)
        : db
            .prepare(
              `SELECT a.*, e.name AS employee_name
               FROM attendance_days a
               JOIN employees e ON e.id = a.employee_id
               WHERE a.day_key >= ? AND a.day_key <= ?
               ORDER BY a.day_key DESC, e.name ASC`,
            )
            .all(fromDay, toDay)
    ) as Array<AttendanceDay & { employee_name: string }>;
    return rows.map((row) => ({
      ...row,
      worked_minutes: workedMinutes(row.check_in_at, row.check_out_at),
    }));
  },

  getTodayForEmployee(employeeId: string, dayKey = localDayKeyFromDate()): AttendanceDay | undefined {
    return db
      .prepare('SELECT * FROM attendance_days WHERE employee_id = ? AND day_key = ?')
      .get(employeeId, dayKey) as AttendanceDay | undefined;
  },

  punchByTemplate(template: string): AttendanceDayView {
    const employee = employees.findByFingerprint(template.trim());
    if (!employee) throw new Error('Fingerprint not recognized');
    return attendance.punchEmployee(employee.id);
  },

  punchEmployee(employeeId: string): AttendanceDayView {
    const employee = employees.getById(employeeId);
    if (!employee || !employee.active) throw new Error('Employee not found or inactive');
    const now = new Date();
    const dayKey = localDayKeyFromDate(now);
    const iso = now.toISOString();
    const existing = attendance.getTodayForEmployee(employeeId, dayKey);
    if (!existing) {
      const row: AttendanceDay = {
        id: randomUUID(),
        employee_id: employeeId,
        day_key: dayKey,
        check_in_at: iso,
        check_out_at: null,
        created_at: iso,
        updated_at: iso,
      };
      db.prepare(`
        INSERT INTO attendance_days (
          id, employee_id, day_key, check_in_at, check_out_at, created_at, updated_at
        ) VALUES (
          @id, @employee_id, @day_key, @check_in_at, @check_out_at, @created_at, @updated_at
        )
      `).run(row);
      return {
        ...row,
        employee_name: employee.name,
        worked_minutes: 0,
      };
    }
    if (!existing.check_out_at) {
      db.prepare(`
        UPDATE attendance_days SET check_out_at = ?, updated_at = ? WHERE id = ?
      `).run(iso, iso, existing.id);
      const updated = { ...existing, check_out_at: iso, updated_at: iso };
      return {
        ...updated,
        employee_name: employee.name,
        worked_minutes: workedMinutes(updated.check_in_at, updated.check_out_at),
      };
    }
    throw new Error(`${employee.name} already completed check-in and check-out for today`);
  },

  summaryForEmployee(employeeId: string, fromDay: string, toDay: string): {
    total_minutes: number;
    days_worked: number;
    days: AttendanceDayView[];
  } {
    const days = attendance.listByRange(fromDay, toDay, employeeId);
    const complete = days.filter((d) => d.worked_minutes > 0);
    return {
      total_minutes: complete.reduce((sum, d) => sum + d.worked_minutes, 0),
      days_worked: complete.length,
      days,
    };
  },
};

export const salarySlips = {
  list(employeeId?: string): SalarySlipView[] {
    const rows = (
      employeeId
        ? db
            .prepare(
              `SELECT s.*, e.name AS employee_name, e.phone AS employee_phone, e.job_title AS employee_job_title
               FROM salary_slips s JOIN employees e ON e.id = s.employee_id
               WHERE s.employee_id = ?
               ORDER BY s.generated_at DESC`,
            )
            .all(employeeId)
        : db
            .prepare(
              `SELECT s.*, e.name AS employee_name, e.phone AS employee_phone, e.job_title AS employee_job_title
               FROM salary_slips s JOIN employees e ON e.id = s.employee_id
               ORDER BY s.generated_at DESC`,
            )
            .all()
    ) as SalarySlipView[];
    return rows;
  },

  generate(input: {
    employee_id: string;
    from_date: string;
    to_date: string;
    hourly_rate_cents: number;
    generated_by_user_id?: string | null;
  }): SalarySlipView {
    const employee = employees.getById(input.employee_id);
    if (!employee) throw new Error('Employee not found');
    if (input.hourly_rate_cents < 0) throw new Error('Hourly rate must be zero or more');
    const summary = attendance.summaryForEmployee(input.employee_id, input.from_date, input.to_date);
    const gross = Math.round((summary.total_minutes / 60) * input.hourly_rate_cents);
    const row: SalarySlip = {
      id: randomUUID(),
      employee_id: input.employee_id,
      from_date: input.from_date,
      to_date: input.to_date,
      hourly_rate_cents: input.hourly_rate_cents,
      total_minutes: summary.total_minutes,
      days_worked: summary.days_worked,
      gross_cents: gross,
      generated_at: new Date().toISOString(),
      generated_by_user_id: input.generated_by_user_id ?? null,
    };
    db.prepare(`
      INSERT INTO salary_slips (
        id, employee_id, from_date, to_date, hourly_rate_cents, total_minutes, days_worked, gross_cents,
        generated_at, generated_by_user_id
      ) VALUES (
        @id, @employee_id, @from_date, @to_date, @hourly_rate_cents, @total_minutes, @days_worked, @gross_cents,
        @generated_at, @generated_by_user_id
      )
    `).run(row);
    return {
      ...row,
      employee_name: employee.name,
      employee_phone: employee.phone,
      employee_job_title: employee.job_title,
    };
  },
};
