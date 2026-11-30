import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import crypto from 'crypto';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

let tablesEnsured = false;

async function ensureJadwalTables() {
  if (tablesEnsured) return;

  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS jadwal_tanam (
      id TEXT PRIMARY KEY,
      petani_id TEXT NOT NULL,
      petani_nik TEXT NOT NULL,
      petani_nama TEXT NOT NULL,
      desa TEXT DEFAULT '',
      poktan_nama TEXT DEFAULT '',
      nama_lahan TEXT DEFAULT '',
      musim_tanam TEXT NOT NULL DEFAULT 'MT 1',
      tahun INTEGER NOT NULL DEFAULT 2026,
      komoditas TEXT NOT NULL DEFAULT 'Padi',
      varietas TEXT DEFAULT '',
      luas_ha DOUBLE PRECISION DEFAULT 0,
      tanggal_sebar_benih TEXT DEFAULT '',
      tanggal_tanam TEXT DEFAULT '',
      perkiraan_panen TEXT DEFAULT '',
      hasil_panen_kg DOUBLE PRECISION DEFAULT 0,
      catatan TEXT DEFAULT '',
      status TEXT NOT NULL DEFAULT 'AKTIF',
      created_at TIMESTAMPTZ DEFAULT NOW(),
      updated_at TIMESTAMPTZ DEFAULT NOW()
    )
  `);

  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS kegiatan_tanam (
      id TEXT PRIMARY KEY,
      jadwal_id TEXT NOT NULL REFERENCES jadwal_tanam(id) ON DELETE CASCADE,
      kategori TEXT NOT NULL DEFAULT 'LAINNYA',
      judul TEXT NOT NULL,
      tanggal TEXT NOT NULL,
      bahan_dosis TEXT DEFAULT '',
      catatan TEXT DEFAULT '',
      status TEXT NOT NULL DEFAULT 'TERJADWAL',
      created_at TIMESTAMPTZ DEFAULT NOW()
    )
  `);

  tablesEnsured = true;
}

function genId(prefix: string): string {
  return `${prefix}_${Date.now().toString(36)}_${crypto.randomBytes(4).toString('hex')}`;
}

export async function GET(request: Request) {
  try {
    await ensureJadwalTables();
    const { searchParams } = new URL(request.url);
    const petaniId = (searchParams.get('petaniId') || '').trim();
    const nik = (searchParams.get('nik') || '').trim();
    const status = (searchParams.get('status') || '').trim().toUpperCase();

    const conditions: string[] = [];
    const params: any[] = [];

    if (petaniId) {
      params.push(petaniId);
      conditions.push(`petani_id = $${params.length}`);
    } else if (nik) {
      params.push(nik);
      conditions.push(`petani_nik = $${params.length}`);
    }

    if (status && status !== 'SEMUA') {
      params.push(status);
      conditions.push(`status = $${params.length}`);
    }

    const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';
    const jadwalRows = await prisma.$queryRawUnsafe<any[]>(
      `SELECT * FROM jadwal_tanam ${whereClause} ORDER BY created_at DESC LIMIT 100`,
      ...params
    );

    if (jadwalRows.length === 0) {
      return NextResponse.json({ success: true, data: [] });
    }

    const jadwalIds = jadwalRows.map((r) => r.id);
    const placeholders = jadwalIds.map((_, idx) => `$${idx + 1}`).join(', ');
    const kegiatanRows = await prisma.$queryRawUnsafe<any[]>(
      `SELECT * FROM kegiatan_tanam WHERE jadwal_id IN (${placeholders}) ORDER BY tanggal ASC, created_at ASC`,
      ...jadwalIds
    );

    const kegiatanMap = new Map<string, any[]>();
    for (const k of kegiatanRows) {
      const list = kegiatanMap.get(k.jadwal_id) || [];
      list.push({
        id: k.id,
        jadwalId: k.jadwal_id,
        kategori: k.kategori,
        judul: k.judul,
        tanggal: k.tanggal,
        bahanDosis: k.bahan_dosis || '',
        catatan: k.catatan || '',
        status: k.status || 'TERJADWAL',
        createdAt: k.created_at,
      });
      kegiatanMap.set(k.jadwal_id, list);
    }

    const data = jadwalRows.map((r) => ({
      id: r.id,
      petaniId: r.petani_id,
      petaniNik: r.petani_nik,
      petaniNama: r.petani_nama,
      desa: r.desa || '',
      poktanNama: r.poktan_nama || '',
      namaLahan: r.nama_lahan || '',
      musimTanam: r.musim_tanam,
      tahun: Number(r.tahun) || 2026,
      komoditas: r.komoditas,
      varietas: r.varietas || '',
      luasHa: Number(r.luas_ha) || 0,
      tanggalSebarBenih: r.tanggal_sebar_benih || '',
      tanggalTanam: r.tanggal_tanam || '',
      perkiraanPanen: r.perkiraan_panen || '',
      hasilPanenKg: Number(r.hasil_panen_kg) || 0,
      catatan: r.catatan || '',
      status: r.status || 'AKTIF',
      createdAt: r.created_at,
      updatedAt: r.updated_at,
      kegiatan: kegiatanMap.get(r.id) || [],
    }));

    return NextResponse.json({ success: true, data });
  } catch (error: any) {
    console.error('GET /api/jadwal-tanam error:', error);
    return NextResponse.json({ success: false, error: error.message || 'Gagal memuat jadwal tanam' }, { status: 500 });
  }
}

export async function POST(request: Request) {
  try {
    await ensureJadwalTables();
    const body = await request.json();

    // Mode 1: Tambah catatan kegiatan (Pemupukan, Semprot Wereng/Hama, Irigasi, dll.) ke jadwal yang ada
    if (body.action === 'ADD_KEGIATAN') {
      const { jadwalId, kategori, judul, tanggal, bahanDosis, catatan, status } = body;
      if (!jadwalId || !judul || !tanggal) {
        return NextResponse.json(
          { success: false, error: 'jadwalId, judul, dan tanggal kegiatan wajib diisi.' },
          { status: 400 }
        );
      }

      const id = genId('keg');
      await prisma.$executeRawUnsafe(
        `INSERT INTO kegiatan_tanam (id, jadwal_id, kategori, judul, tanggal, bahan_dosis, catatan, status)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
        id,
        String(jadwalId),
        String(kategori || 'LAINNYA').toUpperCase(),
        String(judul).trim(),
        String(tanggal).trim(),
        String(bahanDosis || '').trim(),
        String(catatan || '').trim(),
        String(status || 'TERJADWAL').toUpperCase()
      );

      await prisma.$executeRawUnsafe(
        `UPDATE jadwal_tanam SET updated_at = NOW() WHERE id = $1`,
        String(jadwalId)
      );

      return NextResponse.json({
        success: true,
        data: {
          id,
          jadwalId,
          kategori: String(kategori || 'LAINNYA').toUpperCase(),
          judul: String(judul).trim(),
          tanggal: String(tanggal).trim(),
          bahanDosis: String(bahanDosis || '').trim(),
          catatan: String(catatan || '').trim(),
          status: String(status || 'TERJADWAL').toUpperCase(),
        },
      });
    }

    // Mode 2: Buat Jadwal Musim Tanam Baru untuk Petani (+ daftar kegiatan awal otomatis/kustom)
    const {
      petaniId,
      petaniNik,
      petaniNama,
      desa,
      poktanNama,
      namaLahan,
      musimTanam,
      tahun,
      komoditas,
      varietas,
      luasHa,
      tanggalSebarBenih,
      tanggalTanam,
      perkiraanPanen,
      catatan,
      kegiatanAwal,
    } = body;

    if (!petaniNama || (!petaniId && !petaniNik)) {
      return NextResponse.json(
        { success: false, error: 'Data petani (ID/NIK dan Nama) wajib dipilih.' },
        { status: 400 }
      );
    }

    const jadwalId = genId('jdw');
    await prisma.$executeRawUnsafe(
      `INSERT INTO jadwal_tanam (
        id, petani_id, petani_nik, petani_nama, desa, poktan_nama, nama_lahan,
        musim_tanam, tahun, komoditas, varietas, luas_ha,
        tanggal_sebar_benih, tanggal_tanam, perkiraan_panen, catatan, status
      ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,'AKTIF')`,
      jadwalId,
      String(petaniId || petaniNik),
      String(petaniNik || ''),
      String(petaniNama).trim(),
      String(desa || '').trim(),
      String(poktanNama || '').trim(),
      String(namaLahan || '').trim(),
      String(musimTanam || 'MT 1').trim(),
      Number(tahun) || new Date().getFullYear(),
      String(komoditas || 'Padi').trim(),
      String(varietas || '').trim(),
      Number(luasHa) || 0,
      String(tanggalSebarBenih || '').trim(),
      String(tanggalTanam || '').trim(),
      String(perkiraanPanen || '').trim(),
      String(catatan || '').trim()
    );

    const insertedKegiatan: any[] = [];
    if (Array.isArray(kegiatanAwal)) {
      for (const k of kegiatanAwal) {
        if (!k?.judul || !k?.tanggal) continue;
        const kegId = genId('keg');
        await prisma.$executeRawUnsafe(
          `INSERT INTO kegiatan_tanam (id, jadwal_id, kategori, judul, tanggal, bahan_dosis, catatan, status)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
          kegId,
          jadwalId,
          String(k.kategori || 'LAINNYA').toUpperCase(),
          String(k.judul).trim(),
          String(k.tanggal).trim(),
          String(k.bahanDosis || '').trim(),
          String(k.catatan || '').trim(),
          String(k.status || 'TERJADWAL').toUpperCase()
        );
        insertedKegiatan.push({ id: kegId, ...k });
      }
    }

    return NextResponse.json({
      success: true,
      data: {
        id: jadwalId,
        petaniId: String(petaniId || petaniNik),
        petaniNik: String(petaniNik || ''),
        petaniNama: String(petaniNama).trim(),
        kegiatan: insertedKegiatan,
      },
    });
  } catch (error: any) {
    console.error('POST /api/jadwal-tanam error:', error);
    return NextResponse.json({ success: false, error: error.message || 'Gagal menyimpan jadwal tanam' }, { status: 500 });
  }
}

export async function PATCH(request: Request) {
  try {
    await ensureJadwalTables();
    const body = await request.json();

    if (body.action === 'UPDATE_KEGIATAN') {
      const { id, status, judul, tanggal, bahanDosis, catatan } = body;
      if (!id) {
        return NextResponse.json({ success: false, error: 'ID kegiatan wajib diisi.' }, { status: 400 });
      }
      await prisma.$executeRawUnsafe(
        `UPDATE kegiatan_tanam
         SET status = COALESCE($2, status),
             judul = COALESCE($3, judul),
             tanggal = COALESCE($4, tanggal),
             bahan_dosis = COALESCE($5, bahan_dosis),
             catatan = COALESCE($6, catatan)
         WHERE id = $1`,
        String(id),
        status ? String(status).toUpperCase() : null,
        judul !== undefined ? String(judul).trim() : null,
        tanggal !== undefined ? String(tanggal).trim() : null,
        bahanDosis !== undefined ? String(bahanDosis).trim() : null,
        catatan !== undefined ? String(catatan).trim() : null
      );
      return NextResponse.json({ success: true });
    }

    // Update status jadwal (misal SELESAI / Panen) + hasil panen
    const { id, status, hasilPanenKg, catatan, tanggalTanam, perkiraanPanen } = body;
    if (!id) {
      return NextResponse.json({ success: false, error: 'ID jadwal wajib diisi.' }, { status: 400 });
    }

    await prisma.$executeRawUnsafe(
      `UPDATE jadwal_tanam
       SET status = COALESCE($2, status),
           hasil_panen_kg = COALESCE($3, hasil_panen_kg),
           catatan = COALESCE($4, catatan),
           tanggal_tanam = COALESCE($5, tanggal_tanam),
           perkiraan_panen = COALESCE($6, perkiraan_panen),
           updated_at = NOW()
       WHERE id = $1`,
      String(id),
      status ? String(status).toUpperCase() : null,
      hasilPanenKg !== undefined ? Number(hasilPanenKg) : null,
      catatan !== undefined ? String(catatan).trim() : null,
      tanggalTanam !== undefined ? String(tanggalTanam).trim() : null,
      perkiraanPanen !== undefined ? String(perkiraanPanen).trim() : null
    );

    return NextResponse.json({ success: true });
  } catch (error: any) {
    console.error('PATCH /api/jadwal-tanam error:', error);
    return NextResponse.json({ success: false, error: error.message || 'Gagal memperbarui jadwal tanam' }, { status: 500 });
  }
}

export async function DELETE(request: Request) {
  try {
    await ensureJadwalTables();
    const { searchParams } = new URL(request.url);
    const id = (searchParams.get('id') || '').trim();
    const type = (searchParams.get('type') || 'jadwal').trim().toLowerCase();

    if (!id) {
      return NextResponse.json({ success: false, error: 'Parameter id wajib diisi.' }, { status: 400 });
    }

    if (type === 'kegiatan') {
      await prisma.$executeRawUnsafe(`DELETE FROM kegiatan_tanam WHERE id = $1`, id);
    } else {
      await prisma.$executeRawUnsafe(`DELETE FROM jadwal_tanam WHERE id = $1`, id);
    }

    return NextResponse.json({ success: true });
  } catch (error: any) {
    console.error('DELETE /api/jadwal-tanam error:', error);
    return NextResponse.json({ success: false, error: error.message || 'Gagal menghapus data' }, { status: 500 });
  }
}
