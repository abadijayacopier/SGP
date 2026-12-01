import { prisma } from '@/lib/prisma';

export const ALL_PERMISSION_KEYS = [
  'peta_gis',
  'daftar_petani',
  'kartu_tani',
  'kuota_tebus',
  'pengajuan_erdkk',
  'verifikasi_ppl',
  'pengesahan_dinas',
  'jadwal_tanam',
  'notifikasi',
  'manajemen_user',
  'gapoktan_lihat',
  'gapoktan_kelola',
  'puap_transaksi',
  'laporan_opt',
  'tindak_lanjut_opt',
] as const;

export type PermissionKey = (typeof ALL_PERMISSION_KEYS)[number];

const VALID_PERMISSION_SET = new Set<string>(ALL_PERMISSION_KEYS);

export function getDefaultPermissionsForRole(role: string): string[] {
  const r = String(role || '').toUpperCase();
  if (r.includes('ADMIN') || r.includes('DINAS')) {
    return [...ALL_PERMISSION_KEYS];
  }
  if (r.includes('PPL') || r.includes('SURVEYOR')) {
    return [
      'peta_gis',
      'daftar_petani',
      'kartu_tani',
      'kuota_tebus',
      'pengajuan_erdkk',
      'verifikasi_ppl',
      'jadwal_tanam',
      'notifikasi',
      'gapoktan_lihat',
      'laporan_opt',
      'tindak_lanjut_opt',
    ];
  }
  if (r.includes('GAPOKTAN')) {
    return [
      'daftar_petani',
      'kartu_tani',
      'jadwal_tanam',
      'notifikasi',
      'gapoktan_lihat',
      'gapoktan_kelola',
      'puap_transaksi',
      'laporan_opt',
    ];
  }
  if (r.includes('POKTAN')) {
    return [
      'peta_gis',
      'daftar_petani',
      'kartu_tani',
      'kuota_tebus',
      'pengajuan_erdkk',
      'jadwal_tanam',
      'notifikasi',
      'gapoktan_lihat',
      'laporan_opt',
    ];
  }
  if (r.includes('KIOS')) {
    return ['daftar_petani', 'kartu_tani', 'kuota_tebus', 'notifikasi'];
  }
  // PETANI
  return ['peta_gis', 'kartu_tani', 'kuota_tebus', 'pengajuan_erdkk', 'jadwal_tanam', 'notifikasi', 'laporan_opt'];
}

let permissionsTableEnsured = false;

export async function ensureUserPermissionsTable(): Promise<void> {
  if (permissionsTableEnsured) return;
  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS user_permissions (
      user_id TEXT PRIMARY KEY,
      permissions_json TEXT NOT NULL,
      updated_at TIMESTAMPTZ DEFAULT NOW()
    )
  `);
  permissionsTableEnsured = true;
}

export function sanitizePermissions(raw: unknown, username?: string | null): string[] {
  const arr = Array.isArray(raw) ? raw : [];
  const unique = Array.from(
    new Set(
      arr
        .map((item) => String(item || '').trim())
        .filter((key) => VALID_PERMISSION_SET.has(key))
    )
  );
  // Pastikan akun administrator utama tidak pernah kehilangan akses manajemen user
  if (username === 'admin' && !unique.includes('manajemen_user')) {
    unique.push('manajemen_user');
  }
  return unique;
}

export async function getUserPermissionsMap(): Promise<Record<string, string[]>> {
  try {
    await ensureUserPermissionsTable();
    const rows = (await prisma.$queryRawUnsafe(
      `SELECT user_id, permissions_json FROM user_permissions`
    )) as Array<{ user_id: string; permissions_json: string }>;

    const result: Record<string, string[]> = {};
    for (const row of rows) {
      try {
        const parsed = JSON.parse(row.permissions_json);
        if (Array.isArray(parsed)) {
          result[row.user_id] = parsed
            .map((k) => String(k || '').trim())
            .filter((k) => VALID_PERMISSION_SET.has(k));
        }
      } catch {
        // abaikan JSON rusak
      }
    }
    return result;
  } catch {
    return {};
  }
}

export async function getEffectivePermissions(
  userId: string,
  role: string,
  username?: string | null
): Promise<{ permissions: string[]; isCustom: boolean }> {
  try {
    await ensureUserPermissionsTable();
    const rows = (await prisma.$queryRawUnsafe(
      `SELECT permissions_json FROM user_permissions WHERE user_id = $1 LIMIT 1`,
      userId
    )) as Array<{ permissions_json: string }>;

    if (rows.length > 0) {
      const parsed = JSON.parse(rows[0].permissions_json);
      if (Array.isArray(parsed)) {
        return {
          permissions: sanitizePermissions(parsed, username),
          isCustom: true,
        };
      }
    }
  } catch {
    // fallback ke default role jika tabel gagal dibaca
  }
  return {
    permissions: getDefaultPermissionsForRole(role),
    isCustom: false,
  };
}

export async function saveUserPermissions(
  userId: string,
  permissions: unknown,
  username?: string | null
): Promise<string[]> {
  await ensureUserPermissionsTable();
  const clean = sanitizePermissions(permissions, username);
  const jsonStr = JSON.stringify(clean);
  await prisma.$executeRawUnsafe(
    `
    INSERT INTO user_permissions (user_id, permissions_json, updated_at)
    VALUES ($1, $2, NOW())
    ON CONFLICT (user_id)
    DO UPDATE SET permissions_json = EXCLUDED.permissions_json, updated_at = NOW()
    `,
    userId,
    jsonStr
  );
  return clean;
}

export async function deleteUserPermissions(userId: string): Promise<void> {
  try {
    await ensureUserPermissionsTable();
    await prisma.$executeRawUnsafe(`DELETE FROM user_permissions WHERE user_id = $1`, userId);
  } catch {
    // abaikan jika tidak ada record
  }
}
