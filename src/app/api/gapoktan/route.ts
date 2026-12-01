import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import { ensureGapoktanTables, genId, catatKas, todayIso, getAturan } from '@/lib/gapoktan';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

const err = (message: string, status = 400) => NextResponse.json({ success: false, error: message }, { status });

async function loadGapoktan(filter: { id?: string | null; desa?: string | null }) {
  const where: string[] = [];
  const params: unknown[] = [];
  if (filter.id) {
    params.push(filter.id);
    where.push(`g.id = $${params.length}`);
  }
  if (filter.desa) {
    params.push(filter.desa.trim().toLowerCase());
    where.push(`LOWER(g.desa) = $${params.length}`);
  }
  const rows = (await prisma.$queryRawUnsafe(
    `SELECT g.*,
      COALESCE((SELECT SUM(CASE WHEN k.jenis='MASUK' THEN k.nominal ELSE -k.nominal END) FROM puap_kas k WHERE k.gapoktan_id=g.id),0)::float AS saldo_kas,
      COALESCE((SELECT SUM(p.total_dicairkan) FROM puap_pinjaman p WHERE p.gapoktan_id=g.id),0)::float AS total_disalurkan,
      COALESCE((SELECT SUM(a.pokok) FROM puap_angsuran a JOIN puap_pinjaman p ON p.id=a.pinjaman_id WHERE p.gapoktan_id=g.id),0)::float AS pokok_kembali,
      COALESCE((SELECT SUM(a.jasa + a.denda) FROM puap_angsuran a JOIN puap_pinjaman p ON p.id=a.pinjaman_id WHERE p.gapoktan_id=g.id),0)::float AS pendapatan_jasa,
      (SELECT COUNT(*) FROM puap_pinjaman p WHERE p.gapoktan_id=g.id AND p.status IN ('DICAIRKAN','DICAIRKAN_SEBAGIAN','MENUNGGAK','MACET'))::int AS pinjaman_aktif,
      (SELECT COUNT(*) FROM puap_pinjaman p WHERE p.gapoktan_id=g.id AND p.status IN ('MENUNGGAK','MACET'))::int AS pinjaman_bermasalah,
      (SELECT COUNT(*) FROM puap_pinjaman p WHERE p.gapoktan_id=g.id AND p.status IN ('DIAJUKAN','DIREKOMENDASI','DISETUJUI'))::int AS pengajuan_proses
     FROM gapoktan g ${where.length ? 'WHERE ' + where.join(' AND ') : ''}
     ORDER BY g.desa ASC`,
    ...params
  )) as any[];

  if (!rows.length) return [];
  const links = (await prisma.$queryRawUnsafe(`SELECT poktan_id, gapoktan_id FROM gapoktan_poktan`)) as Array<{
    poktan_id: string;
    gapoktan_id: string;
  }>;
  const poktanIds = links.map((l) => l.poktan_id);
  const poktans = poktanIds.length
    ? await prisma.poktan.findMany({
        where: { id: { in: poktanIds } },
        select: { id: true, nama: true, ketua: true, desa: true, jumlahAnggota: true },
      })
    : [];
  const poktanMap = new Map(poktans.map((p) => [p.id, p]));

  return Promise.all(
    rows.map(async (g) => {
      const { aturan, versi, isDefault } = await getAturan(g.id);
      const anggotaPoktan = links
        .filter((l) => l.gapoktan_id === g.id)
        .map((l) => poktanMap.get(l.poktan_id))
        .filter(Boolean);
      return {
        id: g.id,
        nama: g.nama,
        desa: g.desa,
        kecamatan: g.kecamatan,
        ketua: g.ketua,
        sekretaris: g.sekretaris,
        bendahara: g.bendahara,
        manajerLkma: g.manajer_lkma,
        kontak: g.kontak,
        noSk: g.no_sk,
        tahunPuap: g.tahun_puap,
        modalAwal: Number(g.modal_awal),
        status: g.status,
        poktan: anggotaPoktan,
        jumlahPetani: anggotaPoktan.reduce((s: number, p: any) => s + (p.jumlahAnggota || 0), 0),
        aturan,
        aturanVersi: versi,
        aturanBelumDiatur: isDefault,
        ringkasan: {
          saldoKas: Number(g.saldo_kas),
          totalDisalurkan: Number(g.total_disalurkan),
          danaBeredar: Number(g.total_disalurkan) - Number(g.pokok_kembali),
          pendapatanJasa: Number(g.pendapatan_jasa),
          pinjamanAktif: g.pinjaman_aktif,
          pinjamanBermasalah: g.pinjaman_bermasalah,
          pengajuanProses: g.pengajuan_proses,
        },
      };
    })
  );
}

async function setPoktanLinks(gapoktanId: string, poktanIds: unknown) {
  if (!Array.isArray(poktanIds)) return;
  const ids = Array.from(new Set(poktanIds.map((x) => String(x)).filter(Boolean)));
  await prisma.$executeRawUnsafe(`DELETE FROM gapoktan_poktan WHERE gapoktan_id = $1`, gapoktanId);
  for (const pid of ids) {
    await prisma.$executeRawUnsafe(
      `INSERT INTO gapoktan_poktan (poktan_id, gapoktan_id) VALUES ($1,$2)
       ON CONFLICT (poktan_id) DO UPDATE SET gapoktan_id = EXCLUDED.gapoktan_id`,
      pid,
      gapoktanId
    );
  }
}

export async function GET(req: Request) {
  try {
    await ensureGapoktanTables();
    const { searchParams } = new URL(req.url);
    const data = await loadGapoktan({ id: searchParams.get('id'), desa: searchParams.get('desa') });

    // Daftar desa & poktan dari Neon untuk form (hanya data nyata)
    let desaTersedia: any[] = [];
    if (searchParams.get('withOptions') === '1') {
      const poktans = await prisma.poktan.findMany({
        select: { id: true, nama: true, desa: true, ketua: true, jumlahAnggota: true },
        orderBy: [{ desa: 'asc' }, { nama: 'asc' }],
      });
      const links = (await prisma.$queryRawUnsafe(`SELECT poktan_id, gapoktan_id FROM gapoktan_poktan`)) as any[];
      const linkMap = new Map(links.map((l) => [l.poktan_id, l.gapoktan_id]));
      desaTersedia = poktans.map((p) => ({ ...p, gapoktanId: linkMap.get(p.id) || null }));
    }
    return NextResponse.json({ success: true, data, poktanOptions: desaTersedia });
  } catch (e: any) {
    return err(e.message, 500);
  }
}

export async function POST(req: Request) {
  try {
    await ensureGapoktanTables();
    const b = await req.json();
    const nama = String(b.nama || '').trim();
    const desa = String(b.desa || '').trim();
    if (!nama || !desa) return err('Nama Gapoktan dan Desa wajib diisi.');

    const exist = (await prisma.$queryRawUnsafe(`SELECT id FROM gapoktan WHERE LOWER(desa) = $1`, desa.toLowerCase())) as any[];
    if (exist.length) return err(`Desa ${desa} sudah memiliki Gapoktan. Satu desa hanya boleh satu Gapoktan.`);

    const id = genId('gpk');
    const modalAwal = Math.max(0, Number(b.modalAwal) || 0);
    await prisma.$executeRawUnsafe(
      `INSERT INTO gapoktan (id, nama, desa, kecamatan, ketua, sekretaris, bendahara, manajer_lkma, kontak, no_sk, tahun_puap, modal_awal)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)`,
      id,
      nama,
      desa,
      String(b.kecamatan || 'Lembeyan'),
      String(b.ketua || ''),
      String(b.sekretaris || ''),
      String(b.bendahara || ''),
      String(b.manajerLkma || ''),
      String(b.kontak || ''),
      String(b.noSk || ''),
      b.tahunPuap ? Number(b.tahunPuap) : null,
      modalAwal
    );
    await catatKas(prisma, {
      gapoktanId: id,
      tanggal: todayIso(),
      jenis: 'MASUK',
      kategori: 'MODAL_AWAL',
      nominal: modalAwal,
      keterangan: 'Modal awal Dana PUAP (BLM)',
      petugas: String(b.petugas || ''),
    });
    await setPoktanLinks(id, b.poktanIds);
    const [data] = await loadGapoktan({ id });
    return NextResponse.json({ success: true, data });
  } catch (e: any) {
    return err(e.message, 500);
  }
}

export async function PATCH(req: Request) {
  try {
    await ensureGapoktanTables();
    const b = await req.json();
    if (!b.id) return err('ID Gapoktan wajib.');
    const rows = (await prisma.$queryRawUnsafe(`SELECT * FROM gapoktan WHERE id = $1`, b.id)) as any[];
    if (!rows.length) return err('Gapoktan tidak ditemukan.', 404);
    const old = rows[0];

    const fields: Record<string, unknown> = {
      nama: b.nama,
      desa: b.desa,
      kecamatan: b.kecamatan,
      ketua: b.ketua,
      sekretaris: b.sekretaris,
      bendahara: b.bendahara,
      manajer_lkma: b.manajerLkma,
      kontak: b.kontak,
      no_sk: b.noSk,
      tahun_puap: b.tahunPuap === undefined ? undefined : b.tahunPuap ? Number(b.tahunPuap) : null,
      modal_awal: b.modalAwal === undefined ? undefined : Math.max(0, Number(b.modalAwal) || 0),
      status: b.status,
    };
    const sets: string[] = [];
    const params: unknown[] = [];
    for (const [k, v] of Object.entries(fields)) {
      if (v === undefined) continue;
      params.push(typeof v === 'string' ? v.trim() : v);
      sets.push(`${k} = $${params.length}`);
    }
    if (sets.length) {
      params.push(b.id);
      await prisma.$executeRawUnsafe(
        `UPDATE gapoktan SET ${sets.join(', ')}, updated_at = NOW() WHERE id = $${params.length}`,
        ...params
      );
    }

    // Selisih modal awal dicatat sebagai koreksi di buku kas agar saldo tetap konsisten
    if (fields.modal_awal !== undefined) {
      const diff = Number(fields.modal_awal) - Number(old.modal_awal);
      if (diff !== 0) {
        await catatKas(prisma, {
          gapoktanId: b.id,
          tanggal: todayIso(),
          jenis: diff > 0 ? 'MASUK' : 'KELUAR',
          kategori: 'MODAL_AWAL',
          nominal: Math.abs(diff),
          keterangan: 'Koreksi modal awal Dana PUAP',
          petugas: String(b.petugas || ''),
        });
      }
    }
    await setPoktanLinks(b.id, b.poktanIds);
    const [data] = await loadGapoktan({ id: b.id });
    return NextResponse.json({ success: true, data });
  } catch (e: any) {
    if (String(e.message).includes('gapoktan_desa_uq')) return err('Desa tersebut sudah memiliki Gapoktan.');
    return err(e.message, 500);
  }
}

export async function DELETE(req: Request) {
  try {
    await ensureGapoktanTables();
    const id = new URL(req.url).searchParams.get('id');
    if (!id) return err('ID Gapoktan wajib.');
    const cnt = (await prisma.$queryRawUnsafe(
      `SELECT COUNT(*)::int AS c FROM puap_pinjaman WHERE gapoktan_id = $1`,
      id
    )) as Array<{ c: number }>;
    if (cnt[0]?.c > 0) return err('Gapoktan masih memiliki data pinjaman PUAP, tidak dapat dihapus. Ubah status menjadi NONAKTIF.');
    await prisma.$executeRawUnsafe(`DELETE FROM gapoktan WHERE id = $1`, id);
    return NextResponse.json({ success: true });
  } catch (e: any) {
    return err(e.message, 500);
  }
}
