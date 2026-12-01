import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import {
  ensureGapoktanTables,
  genId,
  genNomor,
  getAturan,
  sanitizeAturan,
  simulasiPinjaman,
  validasiPlafon,
  catatKas,
  getSaldoKas,
  appendRiwayat,
  todayIso,
} from '@/lib/gapoktan';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

const err = (message: string, status = 400) => NextResponse.json({ success: false, error: message }, { status });

function mapPinjaman(r: any) {
  const parse = (s: string, def: any) => {
    try {
      return s ? JSON.parse(s) : def;
    } catch {
      return def;
    }
  };
  return {
    id: r.id,
    noBerkas: r.no_berkas,
    gapoktanId: r.gapoktan_id,
    gapoktanNama: r.gapoktan_nama,
    desa: r.desa,
    poktanId: r.poktan_id,
    poktanNama: r.poktan_nama,
    petaniId: r.petani_id,
    petaniNama: r.petani_nama,
    petaniNik: r.petani_nik,
    jalur: r.jalur,
    tujuan: r.tujuan,
    nominalDiajukan: Number(r.nominal_diajukan),
    nominalDisetujui: Number(r.nominal_disetujui),
    tenorBulan: Number(r.tenor_bulan),
    aturan: parse(r.aturan_json, null),
    totalJasa: Number(r.total_jasa),
    totalKewajiban: Number(r.total_kewajiban),
    totalDicairkan: Number(r.total_dicairkan),
    totalDibayar: Number(r.total_dibayar),
    sisaKewajiban: Math.max(0, Number(r.total_kewajiban) - Number(r.total_dibayar)),
    tanggalCair: r.tanggal_cair,
    jatuhTempo: r.jatuh_tempo,
    jadwal: parse(r.jadwal_json, []),
    status: r.status,
    agunan: r.agunan,
    fotoKtp: r.foto_ktp,
    catatan: r.catatan,
    riwayat: parse(r.riwayat_json, []),
    createdBy: r.created_by,
    createdAt: r.created_at,
  };
}

async function getPinjamanRow(id: string) {
  const rows = (await prisma.$queryRawUnsafe(
    `SELECT p.*, g.nama AS gapoktan_nama, g.desa FROM puap_pinjaman p JOIN gapoktan g ON g.id = p.gapoktan_id WHERE p.id = $1`,
    id
  )) as any[];
  return rows[0] || null;
}

export async function GET(req: Request) {
  try {
    await ensureGapoktanTables();
    const { searchParams } = new URL(req.url);
    const id = searchParams.get('id');
    if (id) {
      const row = await getPinjamanRow(id);
      if (!row) return err('Pinjaman tidak ditemukan.', 404);
      const [pencairan, angsuran] = await Promise.all([
        prisma.$queryRawUnsafe(
          `SELECT id, termin_ke, nominal::float AS nominal, biaya_admin::float AS biaya_admin, metode, rincian_saprodi, tanggal, petugas, foto_serah, catatan, created_at
           FROM puap_pencairan WHERE pinjaman_id = $1 ORDER BY termin_ke ASC`,
          id
        ),
        prisma.$queryRawUnsafe(
          `SELECT id, no_kuitansi, pokok::float AS pokok, jasa::float AS jasa, denda::float AS denda, total::float AS total, tanggal, metode, penerima, catatan, created_at
           FROM puap_angsuran WHERE pinjaman_id = $1 ORDER BY tanggal ASC, created_at ASC`,
          id
        ),
      ]);
      return NextResponse.json({ success: true, data: { ...mapPinjaman(row), pencairan, angsuran } });
    }

    const where: string[] = [];
    const params: unknown[] = [];
    const add = (sql: string, v: unknown) => {
      params.push(v);
      where.push(sql.replace('?', `$${params.length}`));
    };
    if (searchParams.get('gapoktanId')) add('p.gapoktan_id = ?', searchParams.get('gapoktanId'));
    if (searchParams.get('desa')) add('LOWER(g.desa) = ?', searchParams.get('desa')!.toLowerCase());
    if (searchParams.get('petaniId')) add('p.petani_id = ?', searchParams.get('petaniId'));
    if (searchParams.get('poktanId')) add('p.poktan_id = ?', searchParams.get('poktanId'));
    const status = searchParams.get('status');
    if (status && status !== 'SEMUA') add('p.status = ?', status);

    const rows = (await prisma.$queryRawUnsafe(
      `SELECT p.*, g.nama AS gapoktan_nama, g.desa FROM puap_pinjaman p JOIN gapoktan g ON g.id = p.gapoktan_id
       ${where.length ? 'WHERE ' + where.join(' AND ') : ''} ORDER BY p.created_at DESC LIMIT 500`,
      ...params
    )) as any[];
    return NextResponse.json({ success: true, data: rows.map(mapPinjaman) });
  } catch (e: any) {
    return err(e.message, 500);
  }
}

// Pengajuan baru
export async function POST(req: Request) {
  try {
    await ensureGapoktanTables();
    const b = await req.json();
    if (!b.gapoktanId) return err('Gapoktan wajib dipilih.');
    const nominal = Math.round(Number(b.nominal) || 0);
    const { aturan, isDefault } = await getAturan(b.gapoktanId);
    if (isDefault) return err('Aturan PUAP desa ini belum diatur. Minta pengurus Gapoktan menyimpan aturan PUAP terlebih dahulu.');

    const jalur = b.jalur === 'KOLEKTIF_POKTAN' ? 'KOLEKTIF_POKTAN' : 'LANGSUNG';
    if (!aturan.jalurPencairan.includes(jalur)) return err('Jalur pencairan tersebut tidak diizinkan oleh aturan desa.');

    let petaniNama = String(b.petaniNama || '').trim();
    let petaniNik = String(b.petaniNik || '').trim();
    let poktanId = String(b.poktanId || '');
    let poktanNama = '';
    let luasHa = 0;

    if (jalur === 'LANGSUNG') {
      if (!b.petaniId) return err('Petani penerima wajib dipilih.');
      const petani = await prisma.petani.findUnique({
        where: { id: b.petaniId },
        include: { poktan: true, lahan: { select: { luasHa: true } } },
      });
      if (!petani) return err('Petani tidak ditemukan di database.');
      petaniNama = petani.nama;
      petaniNik = petani.nik;
      poktanId = petani.poktanId;
      poktanNama = petani.poktan?.nama || '';
      luasHa = petani.lahan.reduce((s, l) => s + (l.luasHa || 0), 0);

      const aktif = (await prisma.$queryRawUnsafe(
        `SELECT COUNT(*)::int AS c FROM puap_pinjaman WHERE petani_id = $1 AND status IN ('DIAJUKAN','DIREKOMENDASI','DISETUJUI','DICAIRKAN_SEBAGIAN','DICAIRKAN','MENUNGGAK','MACET')`,
        b.petaniId
      )) as Array<{ c: number }>;
      if (aktif[0]?.c > 0) return err(`${petani.nama} masih memiliki pinjaman PUAP yang belum lunas/selesai.`);
    } else {
      if (!poktanId) return err('Poktan penerima wajib dipilih untuk jalur kolektif.');
      const pk = await prisma.poktan.findUnique({ where: { id: poktanId } });
      if (!pk) return err('Poktan tidak ditemukan.');
      poktanNama = pk.nama;
      petaniNama = `Kolektif Poktan ${pk.nama} (Ketua: ${pk.ketua})`;
    }

    const plafonErr = validasiPlafon(aturan, nominal, luasHa);
    if (plafonErr) return err(plafonErr);

    const tenor = Math.min(aturan.tenorMaks, Math.max(1, Number(b.tenorBulan) || aturan.tenorDefault));
    const id = genId('puap');
    const status = aturan.wajibRekomendasiPoktan ? 'DIAJUKAN' : 'DIREKOMENDASI';
    await prisma.$executeRawUnsafe(
      `INSERT INTO puap_pinjaman (id, no_berkas, gapoktan_id, poktan_id, poktan_nama, petani_id, petani_nama, petani_nik, jalur, tujuan,
        nominal_diajukan, tenor_bulan, status, agunan, foto_ktp, catatan, riwayat_json, created_by)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18)`,
      id,
      genNomor('PUAP'),
      b.gapoktanId,
      poktanId,
      poktanNama,
      jalur === 'LANGSUNG' ? String(b.petaniId) : '',
      petaniNama,
      petaniNik,
      jalur,
      String(b.tujuan || ''),
      nominal,
      tenor,
      status,
      String(b.agunan || ''),
      String(b.fotoKtp || ''),
      String(b.catatan || ''),
      appendRiwayat('[]', { aksi: 'DIAJUKAN', oleh: String(b.oleh || ''), catatan: b.catatan }),
      String(b.oleh || '')
    );
    return NextResponse.json({ success: true, data: mapPinjaman(await getPinjamanRow(id)) });
  } catch (e: any) {
    return err(e.message, 500);
  }
}

// Aksi alur kerja: REKOMENDASI | SETUJUI | TOLAK | CAIRKAN | TANDAI
export async function PATCH(req: Request) {
  try {
    await ensureGapoktanTables();
    const b = await req.json();
    const row = await getPinjamanRow(String(b.id || ''));
    if (!row) return err('Pinjaman tidak ditemukan.', 404);
    const oleh = String(b.oleh || '');
    const aksi = String(b.aksi || '');

    if (aksi === 'REKOMENDASI') {
      if (row.status !== 'DIAJUKAN') return err('Hanya pengajuan berstatus DIAJUKAN yang bisa direkomendasikan.');
      await prisma.$executeRawUnsafe(
        `UPDATE puap_pinjaman SET status='DIREKOMENDASI', riwayat_json=$2, updated_at=NOW() WHERE id=$1`,
        row.id,
        appendRiwayat(row.riwayat_json, { aksi: 'DIREKOMENDASI_POKTAN', oleh, catatan: b.catatan })
      );
    } else if (aksi === 'SETUJUI') {
      if (!['DIAJUKAN', 'DIREKOMENDASI'].includes(row.status)) return err('Status pengajuan tidak dapat disetujui.');
      const { aturan } = await getAturan(row.gapoktan_id);
      if (aturan.wajibRekomendasiPoktan && row.status !== 'DIREKOMENDASI') {
        return err('Aturan desa mewajibkan rekomendasi Ketua Poktan sebelum persetujuan Gapoktan.');
      }
      const nominal = Math.round(Number(b.nominalDisetujui) || Number(row.nominal_diajukan));
      const plafonErr = validasiPlafon(aturan, nominal);
      if (plafonErr) return err(plafonErr);
      const tenor = Math.min(aturan.tenorMaks, Math.max(1, Number(b.tenorBulan) || Number(row.tenor_bulan)));
      const sim = simulasiPinjaman(aturan, nominal, tenor);
      // Aturan dikunci pada saat persetujuan
      await prisma.$executeRawUnsafe(
        `UPDATE puap_pinjaman SET status='DISETUJUI', nominal_disetujui=$2, tenor_bulan=$3, aturan_json=$4,
          total_jasa=$5, total_kewajiban=$6, jadwal_json=$7, jatuh_tempo=$8, riwayat_json=$9, updated_at=NOW() WHERE id=$1`,
        row.id,
        nominal,
        tenor,
        JSON.stringify(aturan),
        sim.jasa,
        sim.totalKewajiban,
        JSON.stringify(sim.jadwal),
        sim.jatuhTempo,
        appendRiwayat(row.riwayat_json, { aksi: 'DISETUJUI_GAPOKTAN', oleh, catatan: b.catatan })
      );
    } else if (aksi === 'TOLAK') {
      if (!['DIAJUKAN', 'DIREKOMENDASI', 'DISETUJUI'].includes(row.status)) return err('Pinjaman yang sudah dicairkan tidak dapat ditolak.');
      await prisma.$executeRawUnsafe(
        `UPDATE puap_pinjaman SET status='DITOLAK', riwayat_json=$2, updated_at=NOW() WHERE id=$1`,
        row.id,
        appendRiwayat(row.riwayat_json, { aksi: 'DITOLAK', oleh, catatan: b.catatan || b.alasan })
      );
    } else if (aksi === 'CAIRKAN') {
      if (!['DISETUJUI', 'DICAIRKAN_SEBAGIAN'].includes(row.status)) return err('Pinjaman belum disetujui atau sudah dicairkan penuh.');
      const aturan = sanitizeAturan(JSON.parse(row.aturan_json || '{}'));
      const metode = ['TUNAI', 'TRANSFER', 'SAPRODI'].includes(b.metode) ? b.metode : 'TUNAI';
      if (!aturan.bentukPencairan.includes(metode)) return err(`Bentuk pencairan ${metode} tidak diizinkan aturan desa.`);
      if (metode === 'SAPRODI' && !String(b.rincianSaprodi || '').trim()) return err('Rincian barang saprodi wajib diisi.');
      if (aturan.wajibFotoSerahTerima && !b.fotoSerah) return err('Aturan desa mewajibkan foto bukti serah terima.');

      const disetujui = Number(row.nominal_disetujui);
      const sudah = Number(row.total_dicairkan);
      const sisa = disetujui - sudah;
      const nominal = Math.round(Number(b.nominal) || sisa);
      if (nominal <= 0 || nominal > sisa) return err(`Nominal pencairan tidak valid. Sisa yang bisa dicairkan Rp ${sisa.toLocaleString('id-ID')}.`);

      const terminRows = (await prisma.$queryRawUnsafe(
        `SELECT COUNT(*)::int AS c FROM puap_pencairan WHERE pinjaman_id = $1`,
        row.id
      )) as Array<{ c: number }>;
      const terminKe = (terminRows[0]?.c || 0) + 1;
      if (!aturan.izinkanTermin && nominal !== sisa) return err('Aturan desa tidak mengizinkan pencairan bertahap. Cairkan penuh.');
      if (aturan.izinkanTermin && terminKe >= aturan.maksTermin && nominal !== sisa) {
        return err(`Termin ke-${terminKe} adalah termin terakhir (maks ${aturan.maksTermin}). Cairkan seluruh sisa.`);
      }
      if (nominal > (await getSaldoKas(row.gapoktan_id))) return err('Saldo kas dana bergulir Gapoktan tidak mencukupi.');

      const tanggal = String(b.tanggal || todayIso());
      const biayaAdmin = terminKe === 1 ? Math.round((disetujui * aturan.biayaAdminPersen) / 100) : 0;
      const pencairanId = genId('cair');
      const totalBaru = sudah + nominal;
      const statusBaru = totalBaru >= disetujui ? 'DICAIRKAN' : 'DICAIRKAN_SEBAGIAN';

      // Jadwal & jatuh tempo dihitung ulang dari tanggal pencairan pertama
      let jadwalJson = row.jadwal_json;
      let jatuhTempo = row.jatuh_tempo;
      let tanggalCair = row.tanggal_cair;
      if (terminKe === 1) {
        const sim = simulasiPinjaman(aturan, disetujui, Number(row.tenor_bulan), tanggal);
        jadwalJson = JSON.stringify(sim.jadwal);
        jatuhTempo = sim.jatuhTempo;
        tanggalCair = tanggal;
      }

      await prisma.$transaction(async (tx) => {
        await tx.$executeRawUnsafe(
          `INSERT INTO puap_pencairan (id, pinjaman_id, termin_ke, nominal, biaya_admin, metode, rincian_saprodi, tanggal, petugas, foto_serah, catatan)
           VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
          pencairanId,
          row.id,
          terminKe,
          nominal,
          biayaAdmin,
          metode,
          String(b.rincianSaprodi || ''),
          tanggal,
          oleh,
          String(b.fotoSerah || ''),
          String(b.catatan || '')
        );
        await tx.$executeRawUnsafe(
          `UPDATE puap_pinjaman SET status=$2, total_dicairkan=$3, tanggal_cair=$4, jadwal_json=$5, jatuh_tempo=$6, riwayat_json=$7, updated_at=NOW() WHERE id=$1`,
          row.id,
          statusBaru,
          totalBaru,
          tanggalCair,
          jadwalJson,
          jatuhTempo,
          appendRiwayat(row.riwayat_json, {
            aksi: `DICAIRKAN_TERMIN_${terminKe}`,
            oleh,
            catatan: `Rp ${nominal.toLocaleString('id-ID')} (${metode})`,
          })
        );
        await catatKas(tx, {
          gapoktanId: row.gapoktan_id,
          tanggal,
          jenis: 'KELUAR',
          kategori: 'PENCAIRAN',
          nominal,
          keterangan: `Pencairan PUAP ${row.no_berkas} termin ${terminKe} – ${row.petani_nama} (${metode})`,
          refId: pencairanId,
          petugas: oleh,
        });
        await catatKas(tx, {
          gapoktanId: row.gapoktan_id,
          tanggal,
          jenis: 'MASUK',
          kategori: 'ADMIN',
          nominal: biayaAdmin,
          keterangan: `Biaya administrasi PUAP ${row.no_berkas}`,
          refId: pencairanId,
          petugas: oleh,
        });
      });
    } else if (aksi === 'TANDAI') {
      // Penandaan manual oleh bendahara (sesuai keputusan: tidak otomatis)
      const target = String(b.status || '');
      if (!['MENUNGGAK', 'MACET', 'NORMAL'].includes(target)) return err('Status penandaan tidak valid.');
      if (!['DICAIRKAN', 'DICAIRKAN_SEBAGIAN', 'MENUNGGAK', 'MACET'].includes(row.status)) {
        return err('Hanya pinjaman yang sudah dicairkan yang bisa ditandai.');
      }
      const statusBaru =
        target === 'NORMAL' ? (Number(row.total_dicairkan) >= Number(row.nominal_disetujui) ? 'DICAIRKAN' : 'DICAIRKAN_SEBAGIAN') : target;
      await prisma.$executeRawUnsafe(
        `UPDATE puap_pinjaman SET status=$2, riwayat_json=$3, updated_at=NOW() WHERE id=$1`,
        row.id,
        statusBaru,
        appendRiwayat(row.riwayat_json, { aksi: `DITANDAI_${target}`, oleh, catatan: b.catatan })
      );
    } else {
      return err('Aksi tidak dikenal.');
    }
    return NextResponse.json({ success: true, data: mapPinjaman(await getPinjamanRow(row.id)) });
  } catch (e: any) {
    return err(e.message, 500);
  }
}

export async function DELETE(req: Request) {
  try {
    await ensureGapoktanTables();
    const id = new URL(req.url).searchParams.get('id') || '';
    const row = await getPinjamanRow(id);
    if (!row) return err('Pinjaman tidak ditemukan.', 404);
    if (Number(row.total_dicairkan) > 0) return err('Pinjaman yang sudah dicairkan tidak dapat dihapus.');
    await prisma.$executeRawUnsafe(`DELETE FROM puap_pinjaman WHERE id = $1`, id);
    return NextResponse.json({ success: true });
  } catch (e: any) {
    return err(e.message, 500);
  }
}
