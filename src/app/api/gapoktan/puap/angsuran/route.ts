import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import { ensureGapoktanTables, genId, genNomor, catatKas, appendRiwayat, todayIso } from '@/lib/gapoktan';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

const err = (message: string, status = 400) => NextResponse.json({ success: false, error: message }, { status });

export async function GET(req: Request) {
  try {
    await ensureGapoktanTables();
    const { searchParams } = new URL(req.url);
    const params: unknown[] = [];
    const where: string[] = [];
    if (searchParams.get('pinjamanId')) {
      params.push(searchParams.get('pinjamanId'));
      where.push(`a.pinjaman_id = $${params.length}`);
    }
    if (searchParams.get('gapoktanId')) {
      params.push(searchParams.get('gapoktanId'));
      where.push(`p.gapoktan_id = $${params.length}`);
    }
    const rows = await prisma.$queryRawUnsafe(
      `SELECT a.id, a.no_kuitansi, a.pinjaman_id, a.pokok::float AS pokok, a.jasa::float AS jasa, a.denda::float AS denda,
        a.total::float AS total, a.tanggal, a.metode, a.penerima, a.catatan, a.created_at,
        p.no_berkas, p.petani_nama, p.poktan_nama
       FROM puap_angsuran a JOIN puap_pinjaman p ON p.id = a.pinjaman_id
       ${where.length ? 'WHERE ' + where.join(' AND ') : ''} ORDER BY a.tanggal DESC, a.created_at DESC LIMIT 500`,
      ...params
    );
    return NextResponse.json({ success: true, data: rows });
  } catch (e: any) {
    return err(e.message, 500);
  }
}

// POST { pinjamanId, nominal (pokok+jasa), denda?, tanggal?, metode?, penerima, catatan? }
export async function POST(req: Request) {
  try {
    await ensureGapoktanTables();
    const b = await req.json();
    const rows = (await prisma.$queryRawUnsafe(`SELECT * FROM puap_pinjaman WHERE id = $1`, b.pinjamanId)) as any[];
    const p = rows[0];
    if (!p) return err('Pinjaman tidak ditemukan.', 404);
    if (!['DICAIRKAN', 'DICAIRKAN_SEBAGIAN', 'MENUNGGAK', 'MACET'].includes(p.status)) {
      return err('Angsuran hanya untuk pinjaman yang sudah dicairkan dan belum lunas.');
    }
    const kewajiban = Number(p.total_kewajiban);
    const sisa = Math.max(0, kewajiban - Number(p.total_dibayar));
    const bayar = Math.round(Number(b.nominal) || 0);
    const denda = Math.max(0, Math.round(Number(b.denda) || 0));
    if (bayar <= 0 && denda <= 0) return err('Nominal setoran wajib diisi.');
    if (bayar > sisa) return err(`Setoran melebihi sisa kewajiban (Rp ${sisa.toLocaleString('id-ID')}).`);

    // Porsi pokok & jasa proporsional terhadap total kewajiban
    const rasioPokok = kewajiban > 0 ? Number(p.nominal_disetujui) / kewajiban : 1;
    const pokok = bayar === sisa ? Math.round(Number(p.nominal_disetujui) - (Number(p.total_dibayar) * rasioPokok)) : Math.round(bayar * rasioPokok);
    const pokokFinal = Math.min(bayar, Math.max(0, pokok));
    const jasa = bayar - pokokFinal;
    const totalDibayar = Number(p.total_dibayar) + bayar;
    const lunas = totalDibayar >= kewajiban;
    const statusBaru = lunas ? 'LUNAS' : p.status;

    const id = genId('ang');
    const noKuitansi = genNomor('KWT');
    const tanggal = String(b.tanggal || todayIso());
    const penerima = String(b.penerima || '');

    await prisma.$transaction(async (tx) => {
      await tx.$executeRawUnsafe(
        `INSERT INTO puap_angsuran (id, no_kuitansi, pinjaman_id, pokok, jasa, denda, total, tanggal, metode, penerima, catatan)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
        id,
        noKuitansi,
        p.id,
        pokokFinal,
        jasa,
        denda,
        bayar + denda,
        tanggal,
        String(b.metode || 'TUNAI'),
        penerima,
        String(b.catatan || '')
      );
      await tx.$executeRawUnsafe(
        `UPDATE puap_pinjaman SET total_dibayar=$2, status=$3, riwayat_json=$4, updated_at=NOW() WHERE id=$1`,
        p.id,
        totalDibayar,
        statusBaru,
        appendRiwayat(p.riwayat_json, {
          aksi: lunas ? 'LUNAS' : 'ANGSURAN',
          oleh: penerima,
          catatan: `${noKuitansi} Rp ${(bayar + denda).toLocaleString('id-ID')}`,
        })
      );
      const base = { gapoktanId: p.gapoktan_id, tanggal, jenis: 'MASUK' as const, refId: id, petugas: penerima };
      await catatKas(tx, { ...base, kategori: 'ANGSURAN_POKOK', nominal: pokokFinal, keterangan: `Pokok ${p.no_berkas} – ${p.petani_nama}` });
      await catatKas(tx, { ...base, kategori: 'JASA', nominal: jasa, keterangan: `Jasa/bagi hasil ${p.no_berkas} – ${p.petani_nama}` });
      await catatKas(tx, { ...base, kategori: 'DENDA', nominal: denda, keterangan: `Denda ${p.no_berkas} – ${p.petani_nama}` });
    });

    return NextResponse.json({
      success: true,
      data: {
        id,
        noKuitansi,
        pokok: pokokFinal,
        jasa,
        denda,
        total: bayar + denda,
        tanggal,
        sisaKewajiban: Math.max(0, kewajiban - totalDibayar),
        status: statusBaru,
      },
    });
  } catch (e: any) {
    return err(e.message, 500);
  }
}

// Pembatalan angsuran (salah input) – membalik kas & status
export async function DELETE(req: Request) {
  try {
    await ensureGapoktanTables();
    const id = new URL(req.url).searchParams.get('id') || '';
    const rows = (await prisma.$queryRawUnsafe(
      `SELECT a.*, p.total_dibayar AS p_dibayar, p.status AS p_status, p.total_dicairkan, p.nominal_disetujui, p.riwayat_json
       FROM puap_angsuran a JOIN puap_pinjaman p ON p.id = a.pinjaman_id WHERE a.id = $1`,
      id
    )) as any[];
    const a = rows[0];
    if (!a) return err('Angsuran tidak ditemukan.', 404);
    const bayar = Number(a.pokok) + Number(a.jasa);
    const statusBaru =
      a.p_status === 'LUNAS'
        ? Number(a.total_dicairkan) >= Number(a.nominal_disetujui)
          ? 'DICAIRKAN'
          : 'DICAIRKAN_SEBAGIAN'
        : a.p_status;
    await prisma.$transaction([
      prisma.$executeRawUnsafe(`DELETE FROM puap_kas WHERE ref_id = $1`, id),
      prisma.$executeRawUnsafe(`DELETE FROM puap_angsuran WHERE id = $1`, id),
      prisma.$executeRawUnsafe(
        `UPDATE puap_pinjaman SET total_dibayar = GREATEST(0, total_dibayar - $2), status=$3, riwayat_json=$4, updated_at=NOW() WHERE id=$1`,
        a.pinjaman_id,
        bayar,
        statusBaru,
        appendRiwayat(a.riwayat_json, { aksi: 'ANGSURAN_DIBATALKAN', catatan: a.no_kuitansi })
      ),
    ]);
    return NextResponse.json({ success: true });
  } catch (e: any) {
    return err(e.message, 500);
  }
}
