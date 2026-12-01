import crypto from 'crypto';
import { prisma } from '@/lib/prisma';

let optTablesEnsured = false;

export async function ensureOptTables(): Promise<void> {
  if (optTablesEnsured) return;
  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS laporan_opt (
      id TEXT PRIMARY KEY,
      no_laporan TEXT NOT NULL,
      petani_id TEXT DEFAULT '',
      petani_nama TEXT NOT NULL,
      petani_nik TEXT DEFAULT '',
      desa TEXT DEFAULT '',
      poktan_nama TEXT DEFAULT '',
      lahan_id TEXT DEFAULT '',
      nama_lahan TEXT DEFAULT '',
      komoditas TEXT NOT NULL DEFAULT 'Padi',
      kategori_opt TEXT NOT NULL DEFAULT 'HAMA',
      nama_opt TEXT NOT NULL,
      tingkat_serangan TEXT NOT NULL DEFAULT 'RINGAN',
      luas_terdampak_ha DOUBLE PRECISION DEFAULT 0,
      latitude DOUBLE PRECISION,
      longitude DOUBLE PRECISION,
      gejala TEXT DEFAULT '',
      foto_gejala TEXT DEFAULT '',
      status TEXT NOT NULL DEFAULT 'DILAPORKAN',
      rekomendasi_ppl TEXT DEFAULT '',
      pestisida_dosis TEXT DEFAULT '',
      petugas_ppl TEXT DEFAULT '',
      foto_tindak_lanjut TEXT DEFAULT '',
      jadwal_tanam_id TEXT DEFAULT '',
      pelapor_nama TEXT DEFAULT '',
      pelapor_role TEXT DEFAULT '',
      riwayat_json TEXT DEFAULT '[]',
      created_at TIMESTAMPTZ DEFAULT NOW(),
      updated_at TIMESTAMPTZ DEFAULT NOW()
    )
  `);
  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS opt_peringatan (
      id TEXT PRIMARY KEY,
      desa TEXT NOT NULL,
      nama_opt TEXT NOT NULL,
      pesan TEXT NOT NULL,
      tingkat TEXT NOT NULL DEFAULT 'WASPADA',
      aktif BOOLEAN NOT NULL DEFAULT TRUE,
      pengirim TEXT DEFAULT '',
      created_at TIMESTAMPTZ DEFAULT NOW()
    )
  `);
  optTablesEnsured = true;
}

export function genOptId(prefix: string): string {
  return `${prefix}_${Date.now().toString(36)}_${crypto.randomBytes(4).toString('hex')}`;
}

export function genNoLaporan(): string {
  const d = new Date();
  const ymd = `${d.getFullYear()}${String(d.getMonth() + 1).padStart(2, '0')}${String(d.getDate()).padStart(2, '0')}`;
  return `OPT-${ymd}-${crypto.randomBytes(2).toString('hex').toUpperCase()}`;
}

export const KATALOG_OPT: Array<{ kategori: string; nama: string; komoditas: string }> = [
  { kategori: 'HAMA', nama: 'Wereng Batang Coklat (WBC)', komoditas: 'Padi' },
  { kategori: 'HAMA', nama: 'Penggerek Batang Padi (Sundep/Beluk)', komoditas: 'Padi' },
  { kategori: 'HAMA', nama: 'Tikus Sawah', komoditas: 'Padi' },
  { kategori: 'HAMA', nama: 'Walang Sangit', komoditas: 'Padi' },
  { kategori: 'HAMA', nama: 'Keong Mas', komoditas: 'Padi' },
  { kategori: 'HAMA', nama: 'Ulat Grayak', komoditas: 'Jagung' },
  { kategori: 'PENYAKIT', nama: 'Hawar Daun Bakteri (Kresek)', komoditas: 'Padi' },
  { kategori: 'PENYAKIT', nama: 'Blast / Pyricularia (Potong Leher)', komoditas: 'Padi' },
  { kategori: 'PENYAKIT', nama: 'Tungro (Virus)', komoditas: 'Padi' },
  { kategori: 'PENYAKIT', nama: 'Bulai Jagung', komoditas: 'Jagung' },
  { kategori: 'GULMA', nama: 'Gulma / Rumput Teki & Echinochloa', komoditas: 'Padi' },
  { kategori: 'CUACA', nama: 'Rebah / Banjir / Kekeringan', komoditas: 'Padi' },
];

export function appendOptRiwayat(raw: string | null | undefined, entry: { aksi: string; oleh?: string; catatan?: string }) {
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

export function computePolygonCentroid(polygonCoords: string | null | undefined): { lat: number; lng: number } | null {
  if (!polygonCoords) return null;
  try {
    const parsed = JSON.parse(polygonCoords);
    if (!Array.isArray(parsed) || parsed.length === 0) return null;
    let sumLat = 0;
    let sumLng = 0;
    let count = 0;
    for (const pt of parsed) {
      if (Array.isArray(pt) && pt.length >= 2) {
        const lat = Number(pt[0]);
        const lng = Number(pt[1]);
        if (Number.isFinite(lat) && Number.isFinite(lng)) {
          sumLat += lat;
          sumLng += lng;
          count++;
        }
      } else if (pt && typeof pt === 'object' && 'lat' in pt && 'lng' in pt) {
        const lat = Number(pt.lat);
        const lng = Number(pt.lng);
        if (Number.isFinite(lat) && Number.isFinite(lng)) {
          sumLat += lat;
          sumLng += lng;
          count++;
        }
      }
    }
    if (count === 0) return null;
    return { lat: sumLat / count, lng: sumLng / count };
  } catch {
    return null;
  }
}

export async function getOptPeringatanList() {
  await ensureOptTables();
  const [autoRows, manualRows] = await Promise.all([
    prisma.$queryRawUnsafe(`
      SELECT desa, nama_opt, COUNT(*)::int AS jumlah, COALESCE(SUM(luas_terdampak_ha), 0)::float AS total_ha
      FROM laporan_opt
      WHERE status != 'SELESAI' AND COALESCE(TRIM(desa), '') != ''
      GROUP BY desa, nama_opt
      HAVING COUNT(*) >= 3
      ORDER BY COUNT(*) DESC
    `) as Promise<Array<{ desa: string; nama_opt: string; jumlah: number; total_ha: number }>>,
    prisma.$queryRawUnsafe(`
      SELECT id, desa, nama_opt, pesan, tingkat, pengirim, created_at
      FROM opt_peringatan
      WHERE aktif = TRUE
      ORDER BY created_at DESC
    `) as Promise<Array<{ id: string; desa: string; nama_opt: string; pesan: string; tingkat: string; pengirim: string; created_at: Date }>>,
  ]);

  const alerts: Array<{
    id: string;
    sumber: 'OTOMATIS' | 'BPP';
    desa: string;
    namaOpt: string;
    tingkat: string;
    pesan: string;
    jumlahLaporan: number;
    pengirim: string;
  }> = [];

  for (const a of autoRows) {
    alerts.push({
      id: `auto_${a.desa}_${a.nama_opt}`,
      sumber: 'OTOMATIS',
      desa: a.desa,
      namaOpt: a.nama_opt,
      tingkat: a.jumlah >= 5 ? 'DARURAT' : 'WASPADA',
      pesan: `Terdeteksi ${a.jumlah} laporan aktif ${a.nama_opt} di Desa ${a.desa} (${a.total_ha.toFixed(2)} Ha). Segera lakukan pengamatan & pengendalian bersama PPL.`,
      jumlahLaporan: a.jumlah,
      pengirim: 'Sistem Deteksi Dini SGP',
    });
  }

  for (const m of manualRows) {
    alerts.push({
      id: m.id,
      sumber: 'BPP',
      desa: m.desa,
      namaOpt: m.nama_opt,
      tingkat: m.tingkat,
      pesan: m.pesan,
      jumlahLaporan: 0,
      pengirim: m.pengirim || 'BPP Lembeyan',
    });
  }

  return alerts;
}
