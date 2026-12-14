import crypto from 'crypto';
import { prisma } from '@/lib/prisma';

export type AuditCategory =
  | 'AUTH'
  | 'USER'
  | 'ERDKK'
  | 'LAHAN'
  | 'STOK_KIOS'
  | 'KAS_POKTAN'
  | 'LTT_UBINAN'
  | 'OPT'
  | 'GAPOKTAN'
  | 'SISTEM';

export interface AuditLogInput {
  actor: string;
  actorRole?: string;
  action: string;
  category: AuditCategory;
  targetId?: string;
  targetLabel?: string;
  detail: string;
  severity?: 'INFO' | 'WARNING' | 'CRITICAL';
  href?: string;
  metadata?: Record<string, unknown>;
}

export interface AuditLogRecord {
  id: string;
  actor: string;
  actorRole: string;
  action: string;
  category: string;
  targetId: string;
  targetLabel: string;
  detail: string;
  severity: string;
  href: string;
  metadata: Record<string, unknown>;
  createdAt: string;
}

let auditTableEnsured = false;

export async function ensureAuditTable(): Promise<void> {
  if (auditTableEnsured) return;
  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS audit_logs (
      id TEXT PRIMARY KEY,
      actor TEXT NOT NULL,
      actor_role TEXT DEFAULT '',
      action TEXT NOT NULL,
      category TEXT NOT NULL DEFAULT 'SISTEM',
      target_id TEXT DEFAULT '',
      target_label TEXT DEFAULT '',
      detail TEXT DEFAULT '',
      severity TEXT NOT NULL DEFAULT 'INFO',
      href TEXT DEFAULT '/audit-log',
      metadata_json TEXT DEFAULT '{}',
      created_at TIMESTAMPTZ DEFAULT NOW()
    )
  `);
  await prisma.$executeRawUnsafe(
    `CREATE INDEX IF NOT EXISTS idx_audit_logs_created_at ON audit_logs (created_at DESC)`
  );
  await prisma.$executeRawUnsafe(
    `CREATE INDEX IF NOT EXISTS idx_audit_logs_category ON audit_logs (category)`
  );
  auditTableEnsured = true;
}

/**
 * Rekam aktivitas penting ke tabel permanen audit_logs di Neon PostgreSQL.
 * Non-blocking: kegagalan tulis log tidak membatalkan transaksi utama.
 */
export async function recordAuditLog(input: AuditLogInput): Promise<void> {
  try {
    await ensureAuditTable();
    const id = `aud_${Date.now().toString(36)}_${crypto.randomBytes(4).toString('hex')}`;
    await prisma.$executeRawUnsafe(
      `INSERT INTO audit_logs (id, actor, actor_role, action, category, target_id, target_label, detail, severity, href, metadata_json)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
      id,
      (input.actor || 'Sistem BPP').trim(),
      (input.actorRole || '').trim(),
      input.action.trim(),
      input.category,
      input.targetId || '',
      input.targetLabel || '',
      input.detail || '',
      input.severity || 'INFO',
      input.href || '/audit-log',
      JSON.stringify(input.metadata || {})
    );
  } catch (err) {
    console.warn('[audit_logs] gagal merekam log:', err);
  }
}

export async function queryAuditLogs(options?: {
  category?: string;
  severity?: string;
  search?: string;
  limit?: number;
}): Promise<{ logs: AuditLogRecord[]; summary: Record<string, number>; total: number }> {
  await ensureAuditTable();
  const where: string[] = [];
  const params: unknown[] = [];
  const add = (sql: string, v: unknown) => {
    params.push(v);
    where.push(sql.replace('?', `$${params.length}`));
  };

  if (options?.category && options.category !== 'SEMUA') {
    add('category = ?', options.category.toUpperCase());
  }
  if (options?.severity && options.severity !== 'SEMUA') {
    add('severity = ?', options.severity.toUpperCase());
  }
  if (options?.search && options.search.trim()) {
    const pattern = `%${options.search.trim().toLowerCase()}%`;
    params.push(pattern);
    const p = `$${params.length}`;
    where.push(`(LOWER(actor) LIKE ${p} OR LOWER(action) LIKE ${p} OR LOWER(detail) LIKE ${p} OR LOWER(target_label) LIKE ${p})`);
  }

  const limit = Math.min(Math.max(options?.limit || 100, 1), 500);
  const whereSql = where.length ? `WHERE ${where.join(' AND ')}` : '';

  const [rows, countsRows] = await Promise.all([
    prisma.$queryRawUnsafe(
      `SELECT * FROM audit_logs ${whereSql} ORDER BY created_at DESC LIMIT ${limit}`,
      ...params
    ) as Promise<any[]>,
    prisma.$queryRawUnsafe(
      `SELECT category, COUNT(*)::int AS cnt FROM audit_logs GROUP BY category`
    ) as Promise<Array<{ category: string; cnt: number }>>,
  ]);

  const summary: Record<string, number> = {};
  let total = 0;
  for (const r of countsRows) {
    summary[r.category] = Number(r.cnt || 0);
    total += Number(r.cnt || 0);
  }

  const logs: AuditLogRecord[] = rows.map((r) => {
    let meta: Record<string, unknown> = {};
    try {
      meta = r.metadata_json ? JSON.parse(r.metadata_json) : {};
    } catch {
      meta = {};
    }
    return {
      id: r.id,
      actor: r.actor,
      actorRole: r.actor_role || '',
      action: r.action,
      category: r.category,
      targetId: r.target_id || '',
      targetLabel: r.target_label || '',
      detail: r.detail || '',
      severity: r.severity || 'INFO',
      href: r.href || '/audit-log',
      metadata: meta,
      createdAt: r.created_at ? new Date(r.created_at).toISOString() : new Date().toISOString(),
    };
  });

  return { logs, summary, total };
}
