import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import { ensureGapoktanTables, catatKas, todayIso, getSaldoKas } from '@/lib/gapoktan';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

const MANUAL_KATEGORI = ['MODAL_TAMBAHAN', 'OPERASIONAL', 'SHU', 'SIMPANAN', 'LAINNYA'];

export async function GET(req: Request) {
  try {
    await ensureGapoktanTables();
    const gapoktanId = new URL(req.url).searchParams.get('gapoktanId');
    if (!gapoktanId) return NextResponse.json({ success: false, error: 'gapoktanId wajib.' }, { status: 400 });
    const rows = await prisma.$queryRawUnsafe(
      `SELECT id, tanggal, jenis, kategori, nominal::float AS nominal, keterangan, ref_id, petugas, created_at
       FROM puap_kas WHERE gapoktan_id = $1 ORDER BY tanggal DESC, created_at DESC LIMIT 500`,
      gapoktanId
    );
    const saldo = await getSaldoKas(gapoktanId);
    return NextResponse.json({ success: true, data: rows, saldo });
  } catch (e: any) {
    return NextResponse.json({ success: false, error: e.message }, { status: 500 });
  }
}

export async function POST(req: Request) {
  try {
    await ensureGapoktanTables();
    const b = await req.json();
    const nominal = Number(b.nominal);
    if (!b.gapoktanId || !(nominal > 0)) {
      return NextResponse.json({ success: false, error: 'Gapoktan dan nominal wajib diisi.' }, { status: 400 });
    }
    const jenis = b.jenis === 'KELUAR' ? 'KELUAR' : 'MASUK';
    const kategori = MANUAL_KATEGORI.includes(b.kategori) ? b.kategori : 'LAINNYA';
    if (jenis === 'KELUAR' && nominal > (await getSaldoKas(b.gapoktanId))) {
      return NextResponse.json({ success: false, error: 'Saldo kas tidak mencukupi.' }, { status: 400 });
    }
    await catatKas(prisma, {
      gapoktanId: b.gapoktanId,
      tanggal: String(b.tanggal || todayIso()),
      jenis,
      kategori,
      nominal,
      keterangan: String(b.keterangan || ''),
      petugas: String(b.petugas || ''),
    });
    return NextResponse.json({ success: true });
  } catch (e: any) {
    return NextResponse.json({ success: false, error: e.message }, { status: 500 });
  }
}

// Hanya entri manual yang boleh dihapus; entri otomatis dikelola lewat pencairan/angsuran
export async function DELETE(req: Request) {
  try {
    await ensureGapoktanTables();
    const id = new URL(req.url).searchParams.get('id');
    const rows = (await prisma.$queryRawUnsafe(`SELECT kategori FROM puap_kas WHERE id = $1`, id)) as any[];
    if (!rows.length) return NextResponse.json({ success: false, error: 'Entri tidak ditemukan.' }, { status: 404 });
    if (!MANUAL_KATEGORI.includes(rows[0].kategori)) {
      return NextResponse.json(
        { success: false, error: 'Entri otomatis (modal awal/pencairan/angsuran) tidak bisa dihapus dari buku kas.' },
        { status: 400 }
      );
    }
    await prisma.$executeRawUnsafe(`DELETE FROM puap_kas WHERE id = $1`, id);
    return NextResponse.json({ success: true });
  } catch (e: any) {
    return NextResponse.json({ success: false, error: e.message }, { status: 500 });
  }
}
