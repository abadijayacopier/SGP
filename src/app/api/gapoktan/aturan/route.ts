import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import {
  ensureGapoktanTables,
  getAturan,
  sanitizeAturan,
  simulasiPinjaman,
  genId,
  PRESET_ATURAN,
  DEFAULT_ATURAN,
} from '@/lib/gapoktan';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

// GET ?gapoktanId=...            -> aturan aktif + preset + riwayat versi
// GET ?gapoktanId=...&nominal=..&tenor=.. -> sekaligus simulasi
export async function GET(req: Request) {
  try {
    await ensureGapoktanTables();
    const { searchParams } = new URL(req.url);
    const gapoktanId = searchParams.get('gapoktanId');
    if (!gapoktanId) {
      return NextResponse.json({ success: true, data: { aturan: DEFAULT_ATURAN, preset: PRESET_ATURAN } });
    }
    const { aturan, versi, isDefault } = await getAturan(gapoktanId);
    const riwayat = await prisma.$queryRawUnsafe(
      `SELECT id, versi, aturan_json, updated_by, created_at FROM puap_aturan_riwayat
       WHERE gapoktan_id = $1 ORDER BY versi DESC LIMIT 20`,
      gapoktanId
    );
    const nominal = Number(searchParams.get('nominal') || 0);
    const tenor = Number(searchParams.get('tenor') || aturan.tenorDefault);
    const simulasi = nominal > 0 ? simulasiPinjaman(aturan, nominal, tenor) : null;
    return NextResponse.json({
      success: true,
      data: { aturan, versi, isDefault, preset: PRESET_ATURAN, riwayat, simulasi },
    });
  } catch (e: any) {
    return NextResponse.json({ success: false, error: e.message }, { status: 500 });
  }
}

// PUT { gapoktanId, aturan, updatedBy }
export async function PUT(req: Request) {
  try {
    await ensureGapoktanTables();
    const b = await req.json();
    if (!b.gapoktanId) {
      return NextResponse.json({ success: false, error: 'gapoktanId wajib.' }, { status: 400 });
    }
    const aturan = sanitizeAturan(b.aturan);
    const shuTotal = aturan.shu.modalBergulir + aturan.shu.pengelola + aturan.shu.kasPoktan + aturan.shu.sosial;
    if (Math.round(shuTotal) !== 100) {
      return NextResponse.json({ success: false, error: `Total pembagian SHU harus 100% (saat ini ${shuTotal}%).` }, { status: 400 });
    }
    if (aturan.plafonMaks > 0 && aturan.plafonMin > aturan.plafonMaks) {
      return NextResponse.json({ success: false, error: 'Plafon minimum tidak boleh melebihi plafon maksimum.' }, { status: 400 });
    }
    if (aturan.tenorDefault > aturan.tenorMaks) aturan.tenorDefault = aturan.tenorMaks;

    const { versi } = await getAturan(b.gapoktanId);
    const next = versi + 1;
    const json = JSON.stringify(aturan);
    const by = String(b.updatedBy || '');
    await prisma.$transaction([
      prisma.$executeRawUnsafe(
        `INSERT INTO puap_aturan (gapoktan_id, aturan_json, versi, updated_by, updated_at)
         VALUES ($1,$2,$3,$4,NOW())
         ON CONFLICT (gapoktan_id) DO UPDATE SET aturan_json = EXCLUDED.aturan_json, versi = EXCLUDED.versi,
           updated_by = EXCLUDED.updated_by, updated_at = NOW()`,
        b.gapoktanId,
        json,
        next,
        by
      ),
      prisma.$executeRawUnsafe(
        `INSERT INTO puap_aturan_riwayat (id, gapoktan_id, versi, aturan_json, updated_by) VALUES ($1,$2,$3,$4,$5)`,
        genId('atr'),
        b.gapoktanId,
        next,
        json,
        by
      ),
    ]);
    return NextResponse.json({ success: true, data: { aturan, versi: next } });
  } catch (e: any) {
    return NextResponse.json({ success: false, error: e.message }, { status: 500 });
  }
}
