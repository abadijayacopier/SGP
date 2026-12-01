import crypto from 'crypto';
import { prisma } from '@/lib/prisma';

// ============================================================
// Skema tabel Neon (idempotent, aman untuk deploy tanpa migrasi)
// ============================================================
let ensured = false;

export async function ensureGapoktanTables(): Promise<void> {
  if (ensured) return;
  const statements = [
    `CREATE TABLE IF NOT EXISTS gapoktan (
      id TEXT PRIMARY KEY,
      nama TEXT NOT NULL,
      desa TEXT NOT NULL,
      kecamatan TEXT NOT NULL DEFAULT 'Lembeyan',
      ketua TEXT DEFAULT '',
      sekretaris TEXT DEFAULT '',
      bendahara TEXT DEFAULT '',
      manajer_lkma TEXT DEFAULT '',
      kontak TEXT DEFAULT '',
      no_sk TEXT DEFAULT '',
      tahun_puap INTEGER,
      modal_awal DOUBLE PRECISION NOT NULL DEFAULT 0,
      status TEXT NOT NULL DEFAULT 'AKTIF',
      created_at TIMESTAMPTZ DEFAULT NOW(),
      updated_at TIMESTAMPTZ DEFAULT NOW()
    )`,
    `CREATE UNIQUE INDEX IF NOT EXISTS gapoktan_desa_uq ON gapoktan (LOWER(desa))`,
    `CREATE TABLE IF NOT EXISTS gapoktan_poktan (
      poktan_id TEXT PRIMARY KEY,
      gapoktan_id TEXT NOT NULL REFERENCES gapoktan(id) ON DELETE CASCADE
    )`,
    `CREATE TABLE IF NOT EXISTS puap_aturan (
      gapoktan_id TEXT PRIMARY KEY REFERENCES gapoktan(id) ON DELETE CASCADE,
      aturan_json TEXT NOT NULL,
      versi INTEGER NOT NULL DEFAULT 1,
      updated_by TEXT DEFAULT '',
      updated_at TIMESTAMPTZ DEFAULT NOW()
    )`,
    `CREATE TABLE IF NOT EXISTS puap_aturan_riwayat (
      id TEXT PRIMARY KEY,
      gapoktan_id TEXT NOT NULL REFERENCES gapoktan(id) ON DELETE CASCADE,
      versi INTEGER NOT NULL,
      aturan_json TEXT NOT NULL,
      updated_by TEXT DEFAULT '',
      created_at TIMESTAMPTZ DEFAULT NOW()
    )`,
    `CREATE TABLE IF NOT EXISTS puap_pinjaman (
      id TEXT PRIMARY KEY,
      no_berkas TEXT NOT NULL,
      gapoktan_id TEXT NOT NULL REFERENCES gapoktan(id) ON DELETE CASCADE,
      poktan_id TEXT DEFAULT '',
      poktan_nama TEXT DEFAULT '',
      petani_id TEXT DEFAULT '',
      petani_nama TEXT NOT NULL,
      petani_nik TEXT DEFAULT '',
      jalur TEXT NOT NULL DEFAULT 'LANGSUNG',
      tujuan TEXT DEFAULT '',
      nominal_diajukan DOUBLE PRECISION NOT NULL DEFAULT 0,
      nominal_disetujui DOUBLE PRECISION NOT NULL DEFAULT 0,
      tenor_bulan INTEGER NOT NULL DEFAULT 4,
      aturan_json TEXT DEFAULT '',
      total_jasa DOUBLE PRECISION NOT NULL DEFAULT 0,
      total_kewajiban DOUBLE PRECISION NOT NULL DEFAULT 0,
      total_dicairkan DOUBLE PRECISION NOT NULL DEFAULT 0,
      total_dibayar DOUBLE PRECISION NOT NULL DEFAULT 0,
      tanggal_cair TEXT DEFAULT '',
      jatuh_tempo TEXT DEFAULT '',
      jadwal_json TEXT DEFAULT '[]',
      status TEXT NOT NULL DEFAULT 'DIAJUKAN',
      agunan TEXT DEFAULT '',
      foto_ktp TEXT DEFAULT '',
      catatan TEXT DEFAULT '',
      riwayat_json TEXT DEFAULT '[]',
      created_by TEXT DEFAULT '',
      created_at TIMESTAMPTZ DEFAULT NOW(),
      updated_at TIMESTAMPTZ DEFAULT NOW()
    )`,
    `CREATE TABLE IF NOT EXISTS puap_pencairan (
      id TEXT PRIMARY KEY,
      pinjaman_id TEXT NOT NULL REFERENCES puap_pinjaman(id) ON DELETE CASCADE,
      termin_ke INTEGER NOT NULL DEFAULT 1,
      nominal DOUBLE PRECISION NOT NULL,
      biaya_admin DOUBLE PRECISION NOT NULL DEFAULT 0,
      metode TEXT NOT NULL DEFAULT 'TUNAI',
      rincian_saprodi TEXT DEFAULT '',
      tanggal TEXT NOT NULL,
      petugas TEXT DEFAULT '',
      foto_serah TEXT DEFAULT '',
      catatan TEXT DEFAULT '',
      created_at TIMESTAMPTZ DEFAULT NOW()
    )`,
    `CREATE TABLE IF NOT EXISTS puap_angsuran (
      id TEXT PRIMARY KEY,
      no_kuitansi TEXT NOT NULL,
      pinjaman_id TEXT NOT NULL REFERENCES puap_pinjaman(id) ON DELETE CASCADE,
      pokok DOUBLE PRECISION NOT NULL DEFAULT 0,
      jasa DOUBLE PRECISION NOT NULL DEFAULT 0,
      denda DOUBLE PRECISION NOT NULL DEFAULT 0,
      total DOUBLE PRECISION NOT NULL DEFAULT 0,
      tanggal TEXT NOT NULL,
      metode TEXT DEFAULT 'TUNAI',
      penerima TEXT DEFAULT '',
      catatan TEXT DEFAULT '',
      created_at TIMESTAMPTZ DEFAULT NOW()
    )`,
    `CREATE TABLE IF NOT EXISTS puap_kas (
      id TEXT PRIMARY KEY,
      gapoktan_id TEXT NOT NULL REFERENCES gapoktan(id) ON DELETE CASCADE,
      tanggal TEXT NOT NULL,
      jenis TEXT NOT NULL,
      kategori TEXT NOT NULL,
      nominal DOUBLE PRECISION NOT NULL,
      keterangan TEXT DEFAULT '',
      ref_id TEXT DEFAULT '',
      petugas TEXT DEFAULT '',
      created_at TIMESTAMPTZ DEFAULT NOW()
    )`,
  ];
  for (const sql of statements) {
    await prisma.$executeRawUnsafe(sql);
  }
  ensured = true;
}

export function genId(prefix: string): string {
  return `${prefix}_${Date.now().toString(36)}_${crypto.randomBytes(4).toString('hex')}`;
}

export function genNomor(prefix: string): string {
  const d = new Date();
  const ymd = `${d.getFullYear()}${String(d.getMonth() + 1).padStart(2, '0')}${String(d.getDate()).padStart(2, '0')}`;
  return `${prefix}-${ymd}-${crypto.randomBytes(2).toString('hex').toUpperCase()}`;
}

export function todayIso(): string {
  return new Date().toISOString().slice(0, 10);
}

// ============================================================
// Aturan PUAP per desa
// ============================================================
export type SkemaPuap = 'BUNGA' | 'BAGI_HASIL' | 'YARNEN';
export type BasisTarif = 'PER_BULAN' | 'PER_MUSIM' | 'FLAT_TOTAL';
export type PolaAngsuran = 'BULANAN' | 'SEKALI_PANEN' | 'FLEKSIBEL';

export interface AturanPuap {
  skema: SkemaPuap;
  tarifPersen: number;
  basisTarif: BasisTarif;
  bulanPerMusim: number;
  nisbahPetani: number;
  biayaAdminPersen: number;
  simpananPokok: number;
  simpananWajib: number;
  dendaPersenPerBulan: number;
  plafonMin: number;
  plafonMaks: number;
  plafonPerHa: number;
  jalurPencairan: Array<'LANGSUNG' | 'KOLEKTIF_POKTAN'>;
  bentukPencairan: Array<'TUNAI' | 'TRANSFER' | 'SAPRODI'>;
  izinkanTermin: boolean;
  maksTermin: number;
  polaAngsuran: PolaAngsuran;
  tenorDefault: number;
  tenorMaks: number;
  wajibRekomendasiPoktan: boolean;
  agunan: 'TANPA' | 'SPPT' | 'KTP_KK' | 'BPKB' | 'LAINNYA';
  wajibFotoSerahTerima: boolean;
  shu: { modalBergulir: number; pengelola: number; kasPoktan: number; sosial: number };
  catatan: string;
}

export const DEFAULT_ATURAN: AturanPuap = {
  skema: 'YARNEN',
  tarifPersen: 5,
  basisTarif: 'PER_MUSIM',
  bulanPerMusim: 4,
  nisbahPetani: 70,
  biayaAdminPersen: 0,
  simpananPokok: 0,
  simpananWajib: 0,
  dendaPersenPerBulan: 0,
  plafonMin: 500000,
  plafonMaks: 5000000,
  plafonPerHa: 0,
  jalurPencairan: ['LANGSUNG', 'KOLEKTIF_POKTAN'],
  bentukPencairan: ['TUNAI', 'TRANSFER', 'SAPRODI'],
  izinkanTermin: true,
  maksTermin: 2,
  polaAngsuran: 'SEKALI_PANEN',
  tenorDefault: 4,
  tenorMaks: 12,
  wajibRekomendasiPoktan: true,
  agunan: 'TANPA',
  wajibFotoSerahTerima: true,
  shu: { modalBergulir: 50, pengelola: 20, kasPoktan: 20, sosial: 10 },
  catatan: '',
};

export const PRESET_ATURAN: Array<{ id: string; label: string; aturan: Partial<AturanPuap> }> = [
  {
    id: 'yarnen5',
    label: 'Yarnen – jasa 5% per musim, lunas saat panen',
    aturan: { skema: 'YARNEN', tarifPersen: 5, basisTarif: 'PER_MUSIM', polaAngsuran: 'SEKALI_PANEN', tenorDefault: 4 },
  },
  {
    id: 'bunga1',
    label: 'Pinjaman – jasa 1% per bulan, angsuran bulanan 10 bulan',
    aturan: { skema: 'BUNGA', tarifPersen: 1, basisTarif: 'PER_BULAN', polaAngsuran: 'BULANAN', tenorDefault: 10 },
  },
  {
    id: 'syariah',
    label: 'Bagi hasil (syariah) – nisbah 70:30, estimasi margin 10%',
    aturan: { skema: 'BAGI_HASIL', tarifPersen: 10, basisTarif: 'FLAT_TOTAL', nisbahPetani: 70, polaAngsuran: 'SEKALI_PANEN', tenorDefault: 4 },
  },
  {
    id: 'saprodi',
    label: 'Saprodi non-tunai – jasa 2% per musim, via kios Gapoktan',
    aturan: { skema: 'YARNEN', tarifPersen: 2, basisTarif: 'PER_MUSIM', bentukPencairan: ['SAPRODI'], polaAngsuran: 'SEKALI_PANEN', tenorDefault: 4 },
  },
];

const num = (v: unknown, def: number, min = 0, max = Number.MAX_SAFE_INTEGER) => {
  const n = Number(v);
  if (!Number.isFinite(n)) return def;
  return Math.min(max, Math.max(min, n));
};

export function sanitizeAturan(raw: any): AturanPuap {
  const r = raw && typeof raw === 'object' ? raw : {};
  const d = DEFAULT_ATURAN;
  const pick = <T extends string>(v: unknown, allowed: readonly T[], def: T): T =>
    allowed.includes(v as T) ? (v as T) : def;
  const pickArr = <T extends string>(v: unknown, allowed: readonly T[], def: T[]): T[] => {
    const arr = Array.isArray(v) ? v.filter((x) => allowed.includes(x)) : [];
    return arr.length ? (Array.from(new Set(arr)) as T[]) : def;
  };
  const shu = r.shu || {};
  return {
    skema: pick(r.skema, ['BUNGA', 'BAGI_HASIL', 'YARNEN'] as const, d.skema),
    tarifPersen: num(r.tarifPersen, d.tarifPersen, 0, 100),
    basisTarif: pick(r.basisTarif, ['PER_BULAN', 'PER_MUSIM', 'FLAT_TOTAL'] as const, d.basisTarif),
    bulanPerMusim: num(r.bulanPerMusim, d.bulanPerMusim, 1, 12),
    nisbahPetani: num(r.nisbahPetani, d.nisbahPetani, 0, 100),
    biayaAdminPersen: num(r.biayaAdminPersen, d.biayaAdminPersen, 0, 100),
    simpananPokok: num(r.simpananPokok, d.simpananPokok),
    simpananWajib: num(r.simpananWajib, d.simpananWajib),
    dendaPersenPerBulan: num(r.dendaPersenPerBulan, d.dendaPersenPerBulan, 0, 100),
    plafonMin: num(r.plafonMin, d.plafonMin),
    plafonMaks: num(r.plafonMaks, d.plafonMaks),
    plafonPerHa: num(r.plafonPerHa, d.plafonPerHa),
    jalurPencairan: pickArr(r.jalurPencairan, ['LANGSUNG', 'KOLEKTIF_POKTAN'] as const, d.jalurPencairan),
    bentukPencairan: pickArr(r.bentukPencairan, ['TUNAI', 'TRANSFER', 'SAPRODI'] as const, d.bentukPencairan),
    izinkanTermin: r.izinkanTermin === undefined ? d.izinkanTermin : Boolean(r.izinkanTermin),
    maksTermin: num(r.maksTermin, d.maksTermin, 1, 6),
    polaAngsuran: pick(r.polaAngsuran, ['BULANAN', 'SEKALI_PANEN', 'FLEKSIBEL'] as const, d.polaAngsuran),
    tenorDefault: num(r.tenorDefault, d.tenorDefault, 1, 60),
    tenorMaks: num(r.tenorMaks, d.tenorMaks, 1, 60),
    wajibRekomendasiPoktan:
      r.wajibRekomendasiPoktan === undefined ? d.wajibRekomendasiPoktan : Boolean(r.wajibRekomendasiPoktan),
    agunan: pick(r.agunan, ['TANPA', 'SPPT', 'KTP_KK', 'BPKB', 'LAINNYA'] as const, d.agunan),
    wajibFotoSerahTerima:
      r.wajibFotoSerahTerima === undefined ? d.wajibFotoSerahTerima : Boolean(r.wajibFotoSerahTerima),
    shu: {
      modalBergulir: num(shu.modalBergulir, d.shu.modalBergulir, 0, 100),
      pengelola: num(shu.pengelola, d.shu.pengelola, 0, 100),
      kasPoktan: num(shu.kasPoktan, d.shu.kasPoktan, 0, 100),
      sosial: num(shu.sosial, d.shu.sosial, 0, 100),
    },
    catatan: String(r.catatan || '').slice(0, 2000),
  };
}

export async function getAturan(gapoktanId: string): Promise<{ aturan: AturanPuap; versi: number; isDefault: boolean }> {
  const rows = (await prisma.$queryRawUnsafe(
    `SELECT aturan_json, versi FROM puap_aturan WHERE gapoktan_id = $1`,
    gapoktanId
  )) as Array<{ aturan_json: string; versi: number }>;
  if (!rows.length) return { aturan: DEFAULT_ATURAN, versi: 0, isDefault: true };
  let parsed: any = {};
  try {
    parsed = JSON.parse(rows[0].aturan_json);
  } catch {
    parsed = {};
  }
  return { aturan: sanitizeAturan(parsed), versi: Number(rows[0].versi), isDefault: false };
}

// ============================================================
// Simulasi kewajiban sesuai aturan desa
// ============================================================
export interface JadwalItem {
  ke: number;
  jatuhTempo: string;
  nominal: number;
}

function addMonths(iso: string, months: number): string {
  const d = new Date(`${iso}T00:00:00Z`);
  d.setUTCMonth(d.getUTCMonth() + months);
  return d.toISOString().slice(0, 10);
}

export function simulasiPinjaman(aturan: AturanPuap, nominal: number, tenorBulan: number, tanggalCair = todayIso()) {
  const P = Math.max(0, Math.round(nominal));
  const n = Math.max(1, Math.round(tenorBulan));
  const t = aturan.tarifPersen / 100;
  let jasa = 0;
  if (aturan.basisTarif === 'PER_BULAN') jasa = P * t * n;
  else if (aturan.basisTarif === 'PER_MUSIM') jasa = P * t * Math.ceil(n / aturan.bulanPerMusim);
  else jasa = P * t;
  jasa = Math.round(jasa);
  const biayaAdmin = Math.round((P * aturan.biayaAdminPersen) / 100);
  const total = P + jasa;

  const jadwal: JadwalItem[] = [];
  if (aturan.polaAngsuran === 'BULANAN') {
    const per = Math.floor(total / n);
    for (let i = 1; i <= n; i++) {
      jadwal.push({ ke: i, jatuhTempo: addMonths(tanggalCair, i), nominal: i === n ? total - per * (n - 1) : per });
    }
  } else {
    jadwal.push({ ke: 1, jatuhTempo: addMonths(tanggalCair, n), nominal: total });
  }
  return {
    pokok: P,
    jasa,
    biayaAdmin,
    totalKewajiban: total,
    tenorBulan: n,
    jatuhTempo: jadwal[jadwal.length - 1].jatuhTempo,
    jadwal,
  };
}

export function validasiPlafon(aturan: AturanPuap, nominal: number, luasHa = 0): string | null {
  if (nominal <= 0) return 'Nominal pinjaman harus lebih dari 0.';
  if (aturan.plafonMin > 0 && nominal < aturan.plafonMin) return `Nominal di bawah plafon minimum desa (Rp ${aturan.plafonMin.toLocaleString('id-ID')}).`;
  if (aturan.plafonMaks > 0 && nominal > aturan.plafonMaks) return `Nominal melebihi plafon maksimum desa (Rp ${aturan.plafonMaks.toLocaleString('id-ID')}).`;
  if (aturan.plafonPerHa > 0 && luasHa > 0 && nominal > aturan.plafonPerHa * luasHa) {
    return `Nominal melebihi plafon berbasis luas lahan (Rp ${Math.round(aturan.plafonPerHa * luasHa).toLocaleString('id-ID')}).`;
  }
  return null;
}

// ============================================================
// Kas bergulir
// ============================================================
export async function catatKas(
  tx: { $executeRawUnsafe: typeof prisma.$executeRawUnsafe },
  data: { gapoktanId: string; tanggal: string; jenis: 'MASUK' | 'KELUAR'; kategori: string; nominal: number; keterangan?: string; refId?: string; petugas?: string }
) {
  if (!(data.nominal > 0)) return;
  await tx.$executeRawUnsafe(
    `INSERT INTO puap_kas (id, gapoktan_id, tanggal, jenis, kategori, nominal, keterangan, ref_id, petugas)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
    genId('kas'),
    data.gapoktanId,
    data.tanggal,
    data.jenis,
    data.kategori,
    data.nominal,
    data.keterangan || '',
    data.refId || '',
    data.petugas || ''
  );
}

export async function getSaldoKas(gapoktanId: string): Promise<number> {
  const rows = (await prisma.$queryRawUnsafe(
    `SELECT COALESCE(SUM(CASE WHEN jenis='MASUK' THEN nominal ELSE -nominal END),0)::float AS saldo
     FROM puap_kas WHERE gapoktan_id = $1`,
    gapoktanId
  )) as Array<{ saldo: number }>;
  return Number(rows[0]?.saldo || 0);
}

export function appendRiwayat(raw: string | null | undefined, entry: { aksi: string; oleh?: string; catatan?: string }) {
  let arr: any[] = [];
  try {
    arr = JSON.parse(raw || '[]');
    if (!Array.isArray(arr)) arr = [];
  } catch {
    arr = [];
  }
  arr.push({ ...entry, waktu: new Date().toISOString() });
  return JSON.stringify(arr);
}
