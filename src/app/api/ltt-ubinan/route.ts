import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import {
  ensureLttUbinanTables,
  genLttId,
  hitungUbinanBps,
  HPP_BULOG_DEFAULT,
} from '@/lib/ltt-ubinan';
import { recordAuditLog } from '@/lib/audit';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

const err = (message: string, status = 400) =>
  NextResponse.json({ success: false, error: message }, { status });

export async function GET(req: Request) {
  try {
    await ensureLttUbinanTables();
    const { searchParams } = new URL(req.url);
    const tahun = Number(searchParams.get('tahun') || new Date().getFullYear());
    const bulan = searchParams.get('bulan') ? Number(searchParams.get('bulan')) : null;
    const desa = (searchParams.get('desa') || '').trim();
    const format = searchParams.get('format') || 'json';

    const lttWhere: string[] = ['tahun = $1'];
    const lttParams: unknown[] = [tahun];
    if (bulan && bulan >= 1 && bulan <= 12) {
      lttParams.push(bulan);
      lttWhere.push(`bulan = $${lttParams.length}`);
    }
    if (desa && desa !== 'SEMUA') {
      lttParams.push(desa.toLowerCase());
      lttWhere.push(`LOWER(desa) = $${lttParams.length}`);
    }

    const ubinanWhere: string[] = ['tahun = $1'];
    const ubinanParams: unknown[] = [tahun];
    if (desa && desa !== 'SEMUA') {
      ubinanParams.push(desa.toLowerCase());
      ubinanWhere.push(`LOWER(desa) = $${ubinanParams.length}`);
    }

    const [lttRows, ubinanRows, hargaRows] = await Promise.all([
      prisma.$queryRawUnsafe(
        `SELECT * FROM ltt_laporan WHERE ${lttWhere.join(' AND ')} ORDER BY bulan DESC, created_at DESC LIMIT 300`,
        ...lttParams
      ) as Promise<any[]>,
      prisma.$queryRawUnsafe(
        `SELECT * FROM ubinan_sampel WHERE ${ubinanWhere.join(' AND ')} ORDER BY tanggal_ubinan DESC, created_at DESC LIMIT 300`,
        ...ubinanParams
      ) as Promise<any[]>,
      prisma.$queryRawUnsafe(
        `SELECT * FROM harga_komoditas ORDER BY tanggal DESC, created_at DESC LIMIT 60`
      ) as Promise<any[]>,
    ]);

    const ltt = lttRows.map((r) => ({
      id: r.id,
      tahun: Number(r.tahun),
      bulan: Number(r.bulan),
      musimTanam: r.musim_tanam,
      desa: r.desa,
      poktanNama: r.poktan_nama || '',
      komoditas: r.komoditas,
      varietas: r.varietas || '',
      luasTanamHa: Number(r.luas_tanam_ha || 0),
      luasPanenHa: Number(r.luas_panen_ha || 0),
      targetLttHa: Number(r.target_ltt_ha || 0),
      estimasiPanenTanggal: r.estimasi_panen_tanggal || '',
      petugas: r.petugas || '',
      catatan: r.catatan || '',
      createdAt: r.created_at,
    }));

    const ubinan = ubinanRows.map((r) => ({
      id: r.id,
      tahun: Number(r.tahun),
      musimTanam: r.musim_tanam,
      tanggalUbinan: r.tanggal_ubinan,
      desa: r.desa,
      poktanNama: r.poktan_nama || '',
      petaniNama: r.petani_nama,
      komoditas: r.komoditas,
      varietas: r.varietas || '',
      umurTanamanHst: Number(r.umur_tanaman_hst || 0),
      panjangM: Number(r.panjang_m || 2.5),
      lebarM: Number(r.lebar_m || 2.5),
      beratUbinanKg: Number(r.berat_ubinan_kg || 0),
      provitasKuHa: Number(r.provitas_ku_ha || 0),
      provitasGkpTonHa: Number(r.provitas_gkp_ton_ha || 0),
      provitasGkgTonHa: Number(r.provitas_gkg_ton_ha || 0),
      luasHamparanHa: Number(r.luas_hamparan_ha || 0),
      estimasiProduksiTon: Number(r.estimasi_produksi_ton || 0),
      jumlahRumpun: Number(r.jumlah_rumpun || 0),
      jumlahAnakan: Number(r.jumlah_anakan || 0),
      petugas: r.petugas || '',
      catatan: r.catatan || '',
      createdAt: r.created_at,
    }));

    const harga = hargaRows.map((r) => {
      const hargaPetaniRp = Number(r.harga_petani_rp || 0);
      const hppBulogRp = Number(r.hpp_bulog_rp || 0);
      return {
        id: r.id,
        tanggal: r.tanggal,
        desa: r.desa,
        komoditas: r.komoditas,
        hargaPetaniRp,
        hppBulogRp,
        selisihHppRp: hargaPetaniRp - hppBulogRp,
        statusHpp: hppBulogRp > 0 ? (hargaPetaniRp >= hppBulogRp ? 'DI_ATAS_HPP' : 'DI_BAWAH_HPP') : 'INFO',
        sumber: r.sumber || '',
        petugas: r.petugas || '',
        catatan: r.catatan || '',
        createdAt: r.created_at,
      };
    });

    // Rekap agregat per desa (LTT + Rata-rata Ubinan + Estimasi Produksi GKP/GKG)
    const desaMap = new Map<
      string,
      {
        desa: string;
        totalLttHa: number;
        totalTargetHa: number;
        totalPanenHa: number;
        jumlahSampelUbinan: number;
        sumProvitasGkp: number;
        sumProvitasGkg: number;
      }
    >();

    const getOrCreateDesa = (d: string) => {
      const key = d.trim();
      if (!desaMap.has(key)) {
        desaMap.set(key, {
          desa: key,
          totalLttHa: 0,
          totalTargetHa: 0,
          totalPanenHa: 0,
          jumlahSampelUbinan: 0,
          sumProvitasGkp: 0,
          sumProvitasGkg: 0,
        });
      }
      return desaMap.get(key)!;
    };

    for (const item of ltt) {
      const entry = getOrCreateDesa(item.desa);
      entry.totalLttHa += item.luasTanamHa;
      entry.totalTargetHa += item.targetLttHa;
      entry.totalPanenHa += item.luasPanenHa;
    }

    for (const u of ubinan) {
      const entry = getOrCreateDesa(u.desa);
      entry.jumlahSampelUbinan += 1;
      entry.sumProvitasGkp += u.provitasGkpTonHa;
      entry.sumProvitasGkg += u.provitasGkgTonHa;
    }

    const avgProvitasGlobalGkp =
      ubinan.length > 0
        ? ubinan.reduce((s, u) => s + u.provitasGkpTonHa, 0) / ubinan.length
        : 6.4; // benchmark rata-rata Padi Kab. Magetan 6.4 Ton/Ha jika belum ada sampel
    const avgProvitasGlobalGkg =
      ubinan.length > 0
        ? ubinan.reduce((s, u) => s + u.provitasGkgTonHa, 0) / ubinan.length
        : Number((avgProvitasGlobalGkp * 0.84).toFixed(2));

    const rekapDesa = Array.from(desaMap.values())
      .map((d) => {
        const rataProvitasGkpTonHa =
          d.jumlahSampelUbinan > 0
            ? Number((d.sumProvitasGkp / d.jumlahSampelUbinan).toFixed(2))
            : Number(avgProvitasGlobalGkp.toFixed(2));
        const rataProvitasGkgTonHa =
          d.jumlahSampelUbinan > 0
            ? Number((d.sumProvitasGkg / d.jumlahSampelUbinan).toFixed(2))
            : Number(avgProvitasGlobalGkg.toFixed(2));
        const basisLuas = d.totalPanenHa > 0 ? d.totalPanenHa : d.totalLttHa;
        const estimasiProduksiGkpTon = Number((basisLuas * rataProvitasGkpTonHa).toFixed(2));
        const estimasiProduksiGkgTon = Number((basisLuas * rataProvitasGkgTonHa).toFixed(2));
        const capaianLttPersen =
          d.totalTargetHa > 0 ? Math.round((d.totalLttHa / d.totalTargetHa) * 100) : 100;

        return {
          desa: d.desa,
          totalLttHa: Number(d.totalLttHa.toFixed(2)),
          totalTargetHa: Number(d.totalTargetHa.toFixed(2)),
          totalPanenHa: Number(d.totalPanenHa.toFixed(2)),
          capaianLttPersen,
          jumlahSampelUbinan: d.jumlahSampelUbinan,
          rataProvitasGkpTonHa,
          rataProvitasGkgTonHa,
          estimasiProduksiGkpTon,
          estimasiProduksiGkgTon,
        };
      })
      .sort((a, b) => b.totalLttHa - a.totalLttHa);

    const summary = {
      tahun,
      totalLttHa: Number(ltt.reduce((s, x) => s + x.luasTanamHa, 0).toFixed(2)),
      totalPanenHa: Number(ltt.reduce((s, x) => s + x.luasPanenHa, 0).toFixed(2)),
      totalTargetHa: Number(ltt.reduce((s, x) => s + x.targetLttHa, 0).toFixed(2)),
      jumlahSampelUbinan: ubinan.length,
      rataProvitasGkpTonHa: Number(avgProvitasGlobalGkp.toFixed(2)),
      rataProvitasGkgTonHa: Number(avgProvitasGlobalGkg.toFixed(2)),
      estimasiTotalProduksiGkpTon: Number(
        rekapDesa.reduce((s, d) => s + d.estimasiProduksiGkpTon, 0).toFixed(2)
      ),
      estimasiTotalProduksiGkgTon: Number(
        rekapDesa.reduce((s, d) => s + d.estimasiProduksiGkgTon, 0).toFixed(2)
      ),
    };

    if (format === 'csv') {
      const esc = (v: unknown) => `"${String(v ?? '').replace(/"/g, '""')}"`;
      const header =
        'Desa,Total LTT (Ha),Target LTT (Ha),Capaian (%),Luas Panen (Ha),Sampel Ubinan,Rata Provitas GKP (Ton/Ha),Rata Provitas GKG (Ton/Ha),Estimasi Produksi GKP (Ton),Estimasi Produksi GKG (Ton)';
      const lines = rekapDesa.map((d) =>
        [
          d.desa,
          d.totalLttHa,
          d.totalTargetHa,
          d.capaianLttPersen,
          d.totalPanenHa,
          d.jumlahSampelUbinan,
          d.rataProvitasGkpTonHa,
          d.rataProvitasGkgTonHa,
          d.estimasiProduksiGkpTon,
          d.estimasiProduksiGkgTon,
        ]
          .map(esc)
          .join(',')
      );
      return new NextResponse([header, ...lines].join('\n'), {
        status: 200,
        headers: {
          'Content-Type': 'text/csv; charset=utf-8',
          'Content-Disposition': `attachment; filename="rekap-ltt-ubinan-lembeyan-${tahun}.csv"`,
        },
      });
    }

    return NextResponse.json({
      success: true,
      data: {
        ltt,
        ubinan,
        harga,
        rekapDesa,
        summary,
        hppBulogDefault: HPP_BULOG_DEFAULT,
      },
    });
  } catch (e: any) {
    return err(e?.message || 'Gagal memuat data LTT & Ubinan', 500);
  }
}

export async function POST(req: Request) {
  try {
    await ensureLttUbinanTables();
    const b = await req.json();
    const type = String(b.type || 'LTT').toUpperCase();

    if (type === 'LTT') {
      const desa = String(b.desa || '').trim();
      const luasTanamHa = Number(b.luasTanamHa || 0);
      const luasPanenHa = Number(b.luasPanenHa || 0);
      if (!desa) return err('Nama desa wajib diisi.');
      if (luasTanamHa <= 0 && luasPanenHa <= 0) {
        return err('Isi minimal Luas Tambah Tanam (Ha) atau Luas Panen (Ha) lebih dari 0.');
      }

      const id = genLttId('ltt');
      const tahun = Number(b.tahun || new Date().getFullYear());
      const bulan = Number(b.bulan || new Date().getMonth() + 1);
      const komoditas = String(b.komoditas || 'Padi').trim();

      await prisma.$executeRawUnsafe(
        `INSERT INTO ltt_laporan (id, tahun, bulan, musim_tanam, desa, poktan_nama, komoditas, varietas, luas_tanam_ha, luas_panen_ha, target_ltt_ha, estimasi_panen_tanggal, petugas, catatan)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14)`,
        id,
        tahun,
        bulan,
        String(b.musimTanam || 'MT 1'),
        desa,
        String(b.poktanNama || '').trim(),
        komoditas,
        String(b.varietas || '').trim(),
        luasTanamHa,
        luasPanenHa,
        Number(b.targetLttHa || 0),
        String(b.estimasiPanenTanggal || '').trim(),
        String(b.petugas || 'PPL BPP Lembeyan').trim(),
        String(b.catatan || '').trim()
      );

      await recordAuditLog({
        actor: String(b.petugas || 'PPL BPP Lembeyan'),
        actorRole: 'PPL',
        action: `Input Laporan LTT & Panen (${komoditas})`,
        category: 'LTT_UBINAN',
        targetId: id,
        targetLabel: `Desa ${desa}`,
        detail: `Desa ${desa} (${b.musimTanam || 'MT 1'} ${tahun}): LTT ${luasTanamHa} Ha, Panen ${luasPanenHa} Ha (${komoditas}).`,
        severity: 'INFO',
        href: '/ltt-ubinan',
      });

      return NextResponse.json({ success: true, id, message: 'Laporan LTT & Panen berhasil disimpan.' }, { status: 201 });
    }

    if (type === 'UBINAN') {
      const desa = String(b.desa || '').trim();
      const petaniNama = String(b.petaniNama || '').trim();
      const beratUbinanKg = Number(b.beratUbinanKg || 0);
      if (!desa || !petaniNama) return err('Desa dan nama petani sampel ubinan wajib diisi.');
      if (beratUbinanKg <= 0 || beratUbinanKg > 30) {
        return err('Berat ubinan (kg) harus berada di rentang wajar (0,1 – 30 kg per petak 2,5x2,5 m).');
      }

      const komoditas = String(b.komoditas || 'Padi').trim();
      const calc = hitungUbinanBps({
        beratUbinanKg,
        panjangM: Number(b.panjangM || 2.5),
        lebarM: Number(b.lebarM || 2.5),
        luasHamparanHa: Number(b.luasHamparanHa || 0),
        komoditas,
      });

      const id = genLttId('ubn');
      const tanggalUbinan = String(b.tanggalUbinan || new Date().toISOString().slice(0, 10));
      const tahun = Number(b.tahun || new Date(tanggalUbinan).getFullYear() || new Date().getFullYear());

      await prisma.$executeRawUnsafe(
        `INSERT INTO ubinan_sampel (
          id, tahun, musim_tanam, tanggal_ubinan, desa, poktan_nama, petani_nama,
          komoditas, varietas, umur_tanaman_hst, panjang_m, lebar_m, berat_ubinan_kg,
          provitas_ku_ha, provitas_gkp_ton_ha, provitas_gkg_ton_ha, luas_hamparan_ha,
          estimasi_produksi_ton, jumlah_rumpun, jumlah_anakan, petugas, catatan
        ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20,$21,$22)`,
        id,
        tahun,
        String(b.musimTanam || 'MT 1'),
        tanggalUbinan,
        desa,
        String(b.poktanNama || '').trim(),
        petaniNama,
        komoditas,
        String(b.varietas || 'Inpari 32').trim(),
        Number(b.umurTanamanHst || 105),
        calc.panjangM,
        calc.lebarM,
        beratUbinanKg,
        calc.provitasKuHa,
        calc.provitasGkpTonHa,
        calc.provitasGkgTonHa,
        Number(b.luasHamparanHa || 0),
        calc.estimasiProduksiTon,
        Number(b.jumlahRumpun || 0),
        Number(b.jumlahAnakan || 0),
        String(b.petugas || 'PPL BPP Lembeyan').trim(),
        String(b.catatan || '').trim()
      );

      await recordAuditLog({
        actor: String(b.petugas || 'PPL BPP Lembeyan'),
        actorRole: 'PPL',
        action: `Input Sampel Ubinan BPS (${komoditas})`,
        category: 'LTT_UBINAN',
        targetId: id,
        targetLabel: `${petaniNama} · Desa ${desa}`,
        detail: `Ubinan ${calc.panjangM}x${calc.lebarM}m = ${beratUbinanKg} kg → Provitas ${calc.provitasGkpTonHa} Ton/Ha GKP (${calc.provitasGkgTonHa} Ton/Ha GKG).`,
        severity: 'INFO',
        href: '/ltt-ubinan',
      });

      return NextResponse.json(
        { success: true, id, calculated: calc, message: 'Data ubinan BPS berhasil disimpan.' },
        { status: 201 }
      );
    }

    if (type === 'HARGA') {
      const komoditas = String(b.komoditas || 'Gabah Kering Panen (GKP)').trim();
      const hargaPetaniRp = Math.round(Number(b.hargaPetaniRp || 0));
      if (hargaPetaniRp <= 0) return err('Harga petani (Rp/kg) wajib lebih dari 0.');

      const hppDefault = HPP_BULOG_DEFAULT[komoditas] ?? 0;
      const hppBulogRp = Math.round(Number(b.hppBulogRp ?? hppDefault));
      const id = genLttId('hrg');
      const tanggal = String(b.tanggal || new Date().toISOString().slice(0, 10));
      const desa = String(b.desa || 'Kec. Lembeyan').trim();

      await prisma.$executeRawUnsafe(
        `INSERT INTO harga_komoditas (id, tanggal, desa, komoditas, harga_petani_rp, hpp_bulog_rp, sumber, petugas, catatan)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
        id,
        tanggal,
        desa,
        komoditas,
        hargaPetaniRp,
        hppBulogRp,
        String(b.sumber || 'Pemantauan Lapangan BPP').trim(),
        String(b.petugas || 'PPL BPP Lembeyan').trim(),
        String(b.catatan || '').trim()
      );

      await recordAuditLog({
        actor: String(b.petugas || 'PPL BPP Lembeyan'),
        actorRole: 'PPL',
        action: `Update Info Harga ${komoditas}`,
        category: 'LTT_UBINAN',
        targetId: id,
        targetLabel: desa,
        detail: `${komoditas} di ${desa}: Rp ${hargaPetaniRp.toLocaleString('id-ID')}/kg (Acuan HPP Bulog: Rp ${hppBulogRp.toLocaleString('id-ID')}/kg).`,
        severity: hppBulogRp > 0 && hargaPetaniRp < hppBulogRp ? 'WARNING' : 'INFO',
        href: '/ltt-ubinan',
      });

      return NextResponse.json({ success: true, id, message: 'Info harga komoditas berhasil diperbarui.' }, { status: 201 });
    }

    return err('Tipe data tidak dikenali (gunakan LTT, UBINAN, atau HARGA).');
  } catch (e: any) {
    return err(e?.message || 'Gagal menyimpan data LTT & Ubinan', 500);
  }
}

export async function DELETE(req: Request) {
  try {
    await ensureLttUbinanTables();
    const { searchParams } = new URL(req.url);
    const type = (searchParams.get('type') || '').toUpperCase();
    const id = searchParams.get('id') || '';
    if (!id) return err('ID data wajib disertakan.');

    const tableMap: Record<string, string> = {
      LTT: 'ltt_laporan',
      UBINAN: 'ubinan_sampel',
      HARGA: 'harga_komoditas',
    };
    const table = tableMap[type];
    if (!table) return err('Parameter type harus LTT, UBINAN, atau HARGA.');

    await prisma.$executeRawUnsafe(`DELETE FROM ${table} WHERE id = $1`, id);
    await recordAuditLog({
      actor: 'Petugas BPP',
      actorRole: 'PPL',
      action: `Menghapus Data ${type}`,
      category: 'LTT_UBINAN',
      targetId: id,
      targetLabel: type,
      detail: `Menghapus entri ${type} (${id}) dari modul LTT & Ubinan.`,
      severity: 'WARNING',
      href: '/ltt-ubinan',
    });

    return NextResponse.json({ success: true, message: 'Data berhasil dihapus.' });
  } catch (e: any) {
    return err(e?.message || 'Gagal menghapus data', 500);
  }
}
