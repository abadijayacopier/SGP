import crypto from 'crypto';
import { prisma } from '@/lib/prisma';

let lttTablesEnsured = false;

export const HPP_BULOG_DEFAULT: Record<string, number> = {
  'Gabah Kering Panen (GKP)': 6500,
  'Gabah Kering Giling (GKG)': 8000,
  'Beras Medium': 12500,
  'Jagung Pipilan Kering': 5500,
  'Kedelai Lokal': 10500,
};

export function genLttId(prefix: string): string {
  return `${prefix}_${Date.now().toString(36)}_${crypto.randomBytes(4).toString('hex')}`;
}

/**
 * Rumus Standar Ubinan BPS / Kementan RI:
 * Petak ubinan standar = 2,5 m x 2,5 m = 6,25 m²
 * - Provitas GKP (Ku/Ha) = (beratKg / luasPetakM2) * 100   [untuk 6,25 m² = beratKg * 16]
 * - Provitas GKP (Ton/Ha) = Provitas Ku/Ha / 10            [untuk 6,25 m² = beratKg * 1,6]
 * - Provitas GKG (Ton/Ha) = Provitas GKP * 0,84            [konversi standar kadar air GKP -> GKG]
 * - Estimasi Produksi Hamparan (Ton GKP) = Provitas GKP (Ton/Ha) * luasHamparanHa
 */
export function hitungUbinanBps(params: {
  beratUbinanKg: number;
  panjangM?: number;
  lebarM?: number;
  luasHamparanHa?: number;
  komoditas?: string;
}) {
  const panjangM = params.panjangM && params.panjangM > 0 ? params.panjangM : 2.5;
  const lebarM = params.lebarM && params.lebarM > 0 ? params.lebarM : 2.5;
  const luasPetakM2 = Math.max(0.25, panjangM * lebarM);
  const berat = Math.max(0, Number(params.beratUbinanKg) || 0);
  const luasHamparan = Math.max(0, Number(params.luasHamparanHa) || 0);

  const faktorGkg = (params.komoditas || 'Padi').toLowerCase().includes('padi') ? 0.84 : 0.88;
  const provitasKuHa = Number(((berat / luasPetakM2) * 100).toFixed(2));
  const provitasGkpTonHa = Number((provitasKuHa / 10).toFixed(2));
  const provitasGkgTonHa = Number((provitasGkpTonHa * faktorGkg).toFixed(2));
  const estimasiProduksiTon = Number((provitasGkpTonHa * luasHamparan).toFixed(2));

  return {
    panjangM,
    lebarM,
    luasPetakM2: Number(luasPetakM2.toFixed(2)),
    provitasKuHa,
    provitasGkpTonHa,
    provitasGkgTonHa,
    estimasiProduksiTon,
  };
}

export async function ensureLttUbinanTables(): Promise<void> {
  if (lttTablesEnsured) return;

  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS ltt_laporan (
      id TEXT PRIMARY KEY,
      tahun INTEGER NOT NULL DEFAULT 2026,
      bulan INTEGER NOT NULL DEFAULT 1,
      musim_tanam TEXT NOT NULL DEFAULT 'MT 1',
      desa TEXT NOT NULL,
      poktan_nama TEXT DEFAULT '',
      komoditas TEXT NOT NULL DEFAULT 'Padi',
      varietas TEXT DEFAULT '',
      luas_tanam_ha DOUBLE PRECISION NOT NULL DEFAULT 0,
      luas_panen_ha DOUBLE PRECISION NOT NULL DEFAULT 0,
      target_ltt_ha DOUBLE PRECISION NOT NULL DEFAULT 0,
      estimasi_panen_tanggal TEXT DEFAULT '',
      petugas TEXT DEFAULT '',
      catatan TEXT DEFAULT '',
      created_at TIMESTAMPTZ DEFAULT NOW(),
      updated_at TIMESTAMPTZ DEFAULT NOW()
    )
  `);

  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS ubinan_sampel (
      id TEXT PRIMARY KEY,
      tahun INTEGER NOT NULL DEFAULT 2026,
      musim_tanam TEXT NOT NULL DEFAULT 'MT 1',
      tanggal_ubinan TEXT NOT NULL,
      desa TEXT NOT NULL,
      poktan_nama TEXT DEFAULT '',
      petani_nama TEXT NOT NULL,
      komoditas TEXT NOT NULL DEFAULT 'Padi',
      varietas TEXT DEFAULT 'Inpari 32',
      umur_tanaman_hst INTEGER DEFAULT 105,
      panjang_m DOUBLE PRECISION NOT NULL DEFAULT 2.5,
      lebar_m DOUBLE PRECISION NOT NULL DEFAULT 2.5,
      berat_ubinan_kg DOUBLE PRECISION NOT NULL,
      provitas_ku_ha DOUBLE PRECISION NOT NULL,
      provitas_gkp_ton_ha DOUBLE PRECISION NOT NULL,
      provitas_gkg_ton_ha DOUBLE PRECISION NOT NULL,
      luas_hamparan_ha DOUBLE PRECISION NOT NULL DEFAULT 0,
      estimasi_produksi_ton DOUBLE PRECISION NOT NULL DEFAULT 0,
      jumlah_rumpun INTEGER DEFAULT 0,
      jumlah_anakan INTEGER DEFAULT 0,
      petugas TEXT DEFAULT '',
      catatan TEXT DEFAULT '',
      created_at TIMESTAMPTZ DEFAULT NOW()
    )
  `);

  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS harga_komoditas (
      id TEXT PRIMARY KEY,
      tanggal TEXT NOT NULL,
      desa TEXT NOT NULL DEFAULT 'Kec. Lembeyan',
      komoditas TEXT NOT NULL,
      harga_petani_rp INTEGER NOT NULL,
      hpp_bulog_rp INTEGER NOT NULL DEFAULT 0,
      sumber TEXT DEFAULT 'Pemantauan BPP Lembeyan',
      petugas TEXT DEFAULT '',
      catatan TEXT DEFAULT '',
      created_at TIMESTAMPTZ DEFAULT NOW()
    )
  `);

  // Seed harga acuan HPP Bulog awal bila tabel harga masih kosong
  const countRows = (await prisma.$queryRawUnsafe(
    `SELECT COUNT(*)::int AS cnt FROM harga_komoditas`
  )) as Array<{ cnt: number }>;

  if ((countRows[0]?.cnt ?? 0) === 0) {
    const today = new Date().toISOString().slice(0, 10);
    const seedItems = [
      { komoditas: 'Gabah Kering Panen (GKP)', harga: 6600, hpp: 6500, catatan: 'Harga rata-rata tingkat petani sawah Kec. Lembeyan' },
      { komoditas: 'Gabah Kering Giling (GKG)', harga: 8100, hpp: 8000, catatan: 'Harga tingkat penggilingan lokal' },
      { komoditas: 'Jagung Pipilan Kering', harga: 5600, hpp: 5500, catatan: 'Kadar air 15% tingkat petani' },
      { komoditas: 'Kedelai Lokal', harga: 10500, hpp: 10500, catatan: 'Acuan harga lokal Kec. Lembeyan' },
    ];
    for (const item of seedItems) {
      await prisma.$executeRawUnsafe(
        `INSERT INTO harga_komoditas (id, tanggal, desa, komoditas, harga_petani_rp, hpp_bulog_rp, sumber, petugas, catatan)
         VALUES ($1,$2,'Kec. Lembeyan',$3,$4,$5,'Acuan HPP Bulog & BPP Lembeyan','Sistem BPP',$6)`,
        genLttId('hrg'),
        today,
        item.komoditas,
        item.harga,
        item.hpp,
        item.catatan
      );
    }
  }

  lttTablesEnsured = true;
}
