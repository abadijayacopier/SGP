import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import {
  ensureOptTables,
  genOptId,
  genNoLaporan,
  KATALOG_OPT,
  appendOptRiwayat,
  computePolygonCentroid,
  getOptPeringatanList,
} from '@/lib/opt';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

const err = (message: string, status = 400) =>
  NextResponse.json({ success: false, error: message }, { status });

function mapLaporan(r: any) {
  let riwayat: any[] = [];
  try {
    riwayat = r.riwayat_json ? JSON.parse(r.riwayat_json) : [];
  } catch {
    riwayat = [];
  }
  return {
    id: r.id,
    noLaporan: r.no_laporan,
    petaniId: r.petani_id || '',
    petaniNama: r.petani_nama,
    petaniNik: r.petani_nik || '',
    desa: r.desa || '',
    poktanNama: r.poktan_nama || '',
    lahanId: r.lahan_id || '',
    namaLahan: r.nama_lahan || '',
    komoditas: r.komoditas || 'Padi',
    kategoriOpt: r.kategori_opt || 'HAMA',
    namaOpt: r.nama_opt,
    tingkatSerangan: r.tingkat_serangan || 'RINGAN',
    luasTerdampakHa: Number(r.luas_terdampak_ha || 0),
    latitude: r.latitude !== null && r.latitude !== undefined ? Number(r.latitude) : null,
    longitude: r.longitude !== null && r.longitude !== undefined ? Number(r.longitude) : null,
    gejala: r.gejala || '',
    fotoGejala: r.foto_gejala || '',
    status: r.status || 'DILAPORKAN',
    rekomendasiPpl: r.rekomendasi_ppl || '',
    pestisidaDosis: r.pestisida_dosis || '',
    petugasPpl: r.petugas_ppl || '',
    fotoTindakLanjut: r.foto_tindak_lanjut || '',
    jadwalTanamId: r.jadwal_tanam_id || '',
    pelaporNama: r.pelapor_nama || '',
    pelaporRole: r.pelapor_role || '',
    riwayat,
    createdAt: r.created_at,
    updatedAt: r.updated_at,
  };
}

async function ensureJadwalTanamIfNeeded() {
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
}

async function syncOptToJadwalTanam(row: any, rekomendasi: string, pestisidaDosis: string, petugas: string): Promise<string> {
  if (!row.petani_id) return '';
  await ensureJadwalTanamIfNeeded();

  const existing = (await prisma.$queryRawUnsafe(
    `SELECT id FROM jadwal_tanam WHERE petani_id = $1 ORDER BY created_at DESC LIMIT 1`,
    row.petani_id
  )) as Array<{ id: string }>;

  let jadwalId = existing[0]?.id || '';
  const today = new Date().toISOString().slice(0, 10);

  if (!jadwalId) {
    jadwalId = genOptId('jdl');
    await prisma.$executeRawUnsafe(
      `INSERT INTO jadwal_tanam (id, petani_id, petani_nik, petani_nama, desa, poktan_nama, nama_lahan, musim_tanam, tahun, komoditas, luas_ha, tanggal_tanam, catatan, status)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,'AKTIF')`,
      jadwalId,
      row.petani_id,
      row.petani_nik || '-',
      row.petani_nama,
      row.desa || '',
      row.poktan_nama || '',
      row.nama_lahan || '',
      'MT 1',
      new Date().getFullYear(),
      row.komoditas || 'Padi',
      Number(row.luas_terdampak_ha || 0),
      today,
      `Dibuat otomatis dari tindak lanjut OPT ${row.no_laporan}`
    );
  }

  const kegId = genOptId('keg');
  await prisma.$executeRawUnsafe(
    `INSERT INTO kegiatan_tanam (id, jadwal_id, kategori, judul, tanggal, bahan_dosis, catatan, status)
     VALUES ($1,$2,'SEMPROT_HAMA',$3,$4,$5,$6,'TERJADWAL')`,
    kegId,
    jadwalId,
    `Pengendalian OPT: ${row.nama_opt} (${row.no_laporan})`,
    today,
    pestisidaDosis || '-',
    `${rekomendasi}${petugas ? ` — PPL: ${petugas}` : ''}`
  );

  return jadwalId;
}

export async function GET(req: Request) {
  try {
    await ensureOptTables();
    const { searchParams } = new URL(req.url);
    const id = searchParams.get('id');

    if (id) {
      const rows = (await prisma.$queryRawUnsafe(
        `SELECT * FROM laporan_opt WHERE id = $1 LIMIT 1`,
        id
      )) as any[];
      if (!rows.length) return err('Laporan OPT tidak ditemukan.', 404);
      return NextResponse.json({ success: true, data: mapLaporan(rows[0]) });
    }

    const where: string[] = [];
    const params: unknown[] = [];
    const add = (sql: string, v: unknown) => {
      params.push(v);
      where.push(sql.replace('?', `$${params.length}`));
    };

    if (searchParams.get('desa')) add('LOWER(desa) = ?', searchParams.get('desa')!.trim().toLowerCase());
    if (searchParams.get('petaniId')) add('petani_id = ?', searchParams.get('petaniId'));
    const status = searchParams.get('status');
    if (status && status !== 'SEMUA') add('status = ?', status);
    if (searchParams.get('aktifOnly') === '1') where.push(`status != 'SELESAI'`);

    const [rows, peringatan] = await Promise.all([
      prisma.$queryRawUnsafe(
        `SELECT * FROM laporan_opt ${where.length ? 'WHERE ' + where.join(' AND ') : ''} ORDER BY created_at DESC LIMIT 400`,
        ...params
      ) as Promise<any[]>,
      getOptPeringatanList(),
    ]);

    return NextResponse.json({
      success: true,
      data: rows.map(mapLaporan),
      peringatan,
      katalogOpt: KATALOG_OPT,
    });
  } catch (e: any) {
    return err(e.message, 500);
  }
}

export async function POST(req: Request) {
  try {
    await ensureOptTables();
    const b = await req.json();

    // Peringatan resmi manual dari Admin BPP / PPL
    if (b.type === 'PERINGATAN') {
      const desa = String(b.desa || '').trim();
      const namaOpt = String(b.namaOpt || '').trim();
      const pesan = String(b.pesan || '').trim();
      if (!desa || !namaOpt || !pesan) {
        return err('Desa, jenis OPT, dan pesan peringatan wajib diisi.');
      }
      const id = genOptId('warn');
      await prisma.$executeRawUnsafe(
        `INSERT INTO opt_peringatan (id, desa, nama_opt, pesan, tingkat, aktif, pengirim)
         VALUES ($1,$2,$3,$4,$5,TRUE,$6)`,
        id,
        desa,
        namaOpt,
        pesan,
        b.tingkat === 'DARURAT' ? 'DARURAT' : 'WASPADA',
        String(b.pengirim || 'BPP Lembeyan')
      );
      return NextResponse.json({ success: true, id });
    }

    const namaOpt = String(b.namaOpt || '').trim();
    if (!namaOpt) return err('Nama hama/penyakit (OPT) wajib dipilih atau diisi.');

    let petaniId = String(b.petaniId || '').trim();
    let petaniNama = String(b.petaniNama || '').trim();
    let petaniNik = String(b.petaniNik || '').trim();
    let desa = String(b.desa || '').trim();
    let poktanNama = String(b.poktanNama || '').trim();
    let lahanId = String(b.lahanId || '').trim();
    let namaLahan = String(b.namaLahan || '').trim();
    let komoditas = String(b.komoditas || 'Padi').trim();
    let lat = b.latitude !== undefined && b.latitude !== null && b.latitude !== '' ? Number(b.latitude) : null;
    let lng = b.longitude !== undefined && b.longitude !== null && b.longitude !== '' ? Number(b.longitude) : null;

    if (petaniId) {
      const petani = await prisma.petani.findUnique({
        where: { id: petaniId },
        include: { poktan: true, lahan: true },
      });
      if (petani) {
        petaniNama = petani.nama;
        petaniNik = petani.nik;
        desa = desa || petani.desa;
        poktanNama = poktanNama || petani.poktan?.nama || '';
        const chosenLahan = lahanId
          ? petani.lahan.find((l) => l.id === lahanId)
          : petani.lahan[0];
        if (chosenLahan) {
          lahanId = chosenLahan.id;
          namaLahan = namaLahan || chosenLahan.namaLahan;
          komoditas = chosenLahan.komoditas || komoditas;
          if (lat === null || lng === null) {
            if (chosenLahan.centerLat && chosenLahan.centerLng) {
              lat = chosenLahan.centerLat;
              lng = chosenLahan.centerLng;
            } else if (chosenLahan.coordinates) {
              const center = computePolygonCentroid(chosenLahan.coordinates);
              if (center) {
                lat = center.lat;
                lng = center.lng;
              }
            }
          }
        }
      }
    }

    if (!petaniNama) return err('Nama petani atau pelapor wajib diisi.');

    const id = genOptId('opt');
    const noLaporan = genNoLaporan();
    const tingkat = ['RINGAN', 'SEDANG', 'BERAT', 'PUSO'].includes(String(b.tingkatSerangan))
      ? String(b.tingkatSerangan)
      : 'RINGAN';
    const kategori = ['HAMA', 'PENYAKIT', 'GULMA', 'CUACA'].includes(String(b.kategoriOpt))
      ? String(b.kategoriOpt)
      : 'HAMA';
    const luas = Math.max(0, Number(b.luasTerdampakHa) || 0);
    const pelaporNama = String(b.pelaporNama || petaniNama);
    const pelaporRole = String(b.pelaporRole || 'PETANI');

    await prisma.$executeRawUnsafe(
      `INSERT INTO laporan_opt (
        id, no_laporan, petani_id, petani_nama, petani_nik, desa, poktan_nama,
        lahan_id, nama_lahan, komoditas, kategori_opt, nama_opt, tingkat_serangan,
        luas_terdampak_ha, latitude, longitude, gejala, foto_gejala, status,
        pelapor_nama, pelapor_role, riwayat_json
      ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,'DILAPORKAN',$19,$20,$21)`,
      id,
      noLaporan,
      petaniId,
      petaniNama,
      petaniNik,
      desa,
      poktanNama,
      lahanId,
      namaLahan,
      komoditas,
      kategori,
      namaOpt,
      tingkat,
      luas,
      lat,
      lng,
      String(b.gejala || ''),
      String(b.fotoGejala || ''),
      pelaporNama,
      pelaporRole,
      appendOptRiwayat('[]', { aksi: 'DILAPORKAN', oleh: pelaporNama, catatan: `${namaOpt} (${tingkat})` })
    );

    const rows = (await prisma.$queryRawUnsafe(`SELECT * FROM laporan_opt WHERE id = $1`, id)) as any[];
    return NextResponse.json({ success: true, data: mapLaporan(rows[0]) });
  } catch (e: any) {
    return err(e.message, 500);
  }
}

export async function PATCH(req: Request) {
  try {
    await ensureOptTables();
    const b = await req.json();
    const aksi = String(b.aksi || '');

    if (aksi === 'TUTUP_PERINGATAN') {
      if (!b.id) return err('ID peringatan wajib.');
      await prisma.$executeRawUnsafe(`UPDATE opt_peringatan SET aktif = FALSE WHERE id = $1`, b.id);
      return NextResponse.json({ success: true });
    }

    const id = String(b.id || '');
    const rows = (await prisma.$queryRawUnsafe(`SELECT * FROM laporan_opt WHERE id = $1`, id)) as any[];
    const row = rows[0];
    if (!row) return err('Laporan OPT tidak ditemukan.', 404);

    const oleh = String(b.oleh || 'Petugas PPL');

    if (aksi === 'CEK_PPL') {
      await prisma.$executeRawUnsafe(
        `UPDATE laporan_opt SET status='DICEK_PPL', petugas_ppl=$2, riwayat_json=$3, updated_at=NOW() WHERE id=$1`,
        id,
        oleh,
        appendOptRiwayat(row.riwayat_json, { aksi: 'DICEK_PPL', oleh, catatan: b.catatan })
      );
    } else if (aksi === 'TINDAK_LANJUT') {
      const rekomendasi = String(b.rekomendasiPpl || '').trim();
      const pestisidaDosis = String(b.pestisidaDosis || '').trim();
      if (!rekomendasi) return err('Rekomendasi penanganan PPL wajib diisi.');

      let jadwalId = row.jadwal_tanam_id || '';
      if (b.catatKeJadwal !== false && row.petani_id) {
        jadwalId = await syncOptToJadwalTanam(row, rekomendasi, pestisidaDosis, oleh);
      }

      await prisma.$executeRawUnsafe(
        `UPDATE laporan_opt
         SET status='DITANGANI', rekomendasi_ppl=$2, pestisida_dosis=$3, petugas_ppl=$4,
             foto_tindak_lanjut=COALESCE(NULLIF($5,''), foto_tindak_lanjut),
             jadwal_tanam_id=$6, riwayat_json=$7, updated_at=NOW()
         WHERE id=$1`,
        id,
        rekomendasi,
        pestisidaDosis,
        oleh,
        String(b.fotoTindakLanjut || ''),
        jadwalId,
        appendOptRiwayat(row.riwayat_json, {
          aksi: 'DITANGANI_PPL',
          oleh,
          catatan: `${rekomendasi}${pestisidaDosis ? ' · Dosis: ' + pestisidaDosis : ''}`,
        })
      );
    } else if (aksi === 'SELESAI') {
      await prisma.$executeRawUnsafe(
        `UPDATE laporan_opt SET status='SELESAI', riwayat_json=$2, updated_at=NOW() WHERE id=$1`,
        id,
        appendOptRiwayat(row.riwayat_json, { aksi: 'SELESAI', oleh, catatan: b.catatan || 'Serangan terkendali' })
      );
    } else {
      return err('Aksi tidak dikenal.');
    }

    const updated = (await prisma.$queryRawUnsafe(`SELECT * FROM laporan_opt WHERE id = $1`, id)) as any[];
    return NextResponse.json({ success: true, data: mapLaporan(updated[0]) });
  } catch (e: any) {
    return err(e.message, 500);
  }
}

export async function DELETE(req: Request) {
  try {
    await ensureOptTables();
    const id = new URL(req.url).searchParams.get('id') || '';
    if (!id) return err('ID wajib diisi.');
    await prisma.$executeRawUnsafe(`DELETE FROM laporan_opt WHERE id = $1`, id);
    return NextResponse.json({ success: true });
  } catch (e: any) {
    return err(e.message, 500);
  }
}
