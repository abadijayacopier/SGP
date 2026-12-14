import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import { ensureOptTables, getOptPeringatanList } from '@/lib/opt';
import { queryAuditLogs } from '@/lib/audit';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

interface SystemAlert {
  id: string;
  title: string;
  message: string;
  severity: 'danger' | 'warning' | 'info' | 'success';
  category: 'OPT' | 'JADWAL' | 'ERDKK' | 'STOK_KIOS';
  href: string;
  targetRole: string[];
  desa?: string;
  urgent?: boolean;
}

export async function GET(req: Request) {
  try {
    const { searchParams } = new URL(req.url);
    const filterRole = (searchParams.get('role') || '').trim().toUpperCase();
    const filterDesa = (searchParams.get('desa') || '').trim().toLowerCase();
    const filterPetaniId = (searchParams.get('petaniId') || '').trim();

    await ensureOptTables().catch(() => {});

    const [pengajuanList, penyaluranList, stokList, mutasiList, optWarnings, optPendingRows, jadwalReminderRows] =
      await Promise.all([
        prisma.pengajuanLahan.findMany({
          include: { poktan: true },
          orderBy: { updatedAt: 'desc' },
          take: 15,
        }),
        prisma.penyaluranPupuk.findMany({
          include: { petani: true },
          orderBy: { tanggalPenyaluran: 'desc' },
          take: 10,
        }),
        prisma.stokKios.findMany(),
        prisma.mutasiStokKios.findMany({
          orderBy: { tanggal: 'desc' },
          take: 5,
        }),
        getOptPeringatanList().catch(() => []),
        (prisma.$queryRawUnsafe(
          `SELECT id, no_laporan, nama_opt, petani_nama, desa, tingkat_serangan, created_at
           FROM laporan_opt
           WHERE status = 'DILAPORKAN'
           ORDER BY created_at DESC
           LIMIT 10`
        ) as Promise<any[]>).catch(() => []),
        (async () => {
          try {
            const today = new Date();
            const tomorrow = new Date(today.getTime() + 24 * 60 * 60 * 1000);
            const t0 = today.toISOString().slice(0, 10);
            const t1 = tomorrow.toISOString().slice(0, 10);
            if (filterPetaniId) {
              return (await prisma.$queryRawUnsafe(
                `SELECT k.id, k.judul, k.tanggal, k.kategori, k.bahan_dosis, j.petani_nama, j.desa
                 FROM kegiatan_tanam k
                 JOIN jadwal_tanam j ON j.id = k.jadwal_id
                 WHERE k.status = 'TERJADWAL' AND k.tanggal IN ($1, $2) AND j.petani_id = $3
                 ORDER BY k.tanggal ASC
                 LIMIT 6`,
                t0,
                t1,
                filterPetaniId
              )) as any[];
            }
            return (await prisma.$queryRawUnsafe(
              `SELECT k.id, k.judul, k.tanggal, k.kategori, k.bahan_dosis, j.petani_nama, j.desa
               FROM kegiatan_tanam k
               JOIN jadwal_tanam j ON j.id = k.jadwal_id
               WHERE k.status = 'TERJADWAL' AND k.tanggal IN ($1, $2)
               ORDER BY k.tanggal ASC
               LIMIT 6`,
              t0,
              t1
            )) as any[];
          } catch {
            return [];
          }
        })(),
      ]);

    const menungguPplCount = pengajuanList.filter((p) => p.status === 'DIAJUKAN_POKTAN').length;
    const menungguDinasCount = pengajuanList.filter((p) => p.status === 'DIVERIFIKASI_PPL').length;
    const disetujuiCount = pengajuanList.filter((p) => p.status === 'DISETUJUI_DINAS').length;

    const alerts: SystemAlert[] = [];

    // 1. Peringatan Dini Wabah OPT (Prioritas Paling Atas!)
    for (const w of optWarnings) {
      const isDarurat = w.tingkat === 'DARURAT';
      alerts.push({
        id: `opt-warn-${w.id}`,
        title: `${isDarurat ? 'DARURAT OPT' : 'WASPADA OPT'}: ${w.namaOpt} (Desa ${w.desa})`,
        message: w.pesan,
        severity: isDarurat ? 'danger' : 'warning',
        category: 'OPT',
        href: '/opt',
        targetRole: ['ADMIN_DINAS', 'PPL', 'POKTAN', 'GAPOKTAN', 'KIOS', 'PETANI'],
        desa: w.desa,
        urgent: true,
      });
    }

    // 2. Laporan OPT Baru Menunggu Tindak Lanjut PPL
    if (optPendingRows.length > 0) {
      const latest = optPendingRows[0];
      alerts.push({
        id: `opt-pending-${latest.id}`,
        title: `${optPendingRows.length} Laporan Hama/OPT Menunggu Cek PPL`,
        message: `Terbaru: ${latest.nama_opt} (${latest.tingkat_serangan}) di lahan ${latest.petani_nama}, Desa ${latest.desa || '-'}.`,
        severity: latest.tingkat_serangan === 'PUSO' || latest.tingkat_serangan === 'BERAT' ? 'danger' : 'warning',
        category: 'OPT',
        href: '/opt',
        targetRole: ['PPL', 'ADMIN_DINAS', 'POKTAN', 'GAPOKTAN'],
        desa: latest.desa || '',
        urgent: latest.tingkat_serangan === 'PUSO' || latest.tingkat_serangan === 'BERAT',
      });
    }

    // 3. Pengingat Jadwal Tanam / Semprot H-1 & Hari Ini
    const todayStr = new Date().toISOString().slice(0, 10);
    for (const k of jadwalReminderRows) {
      const isToday = String(k.tanggal) === todayStr;
      alerts.push({
        id: `jadwal-${k.id}`,
        title: `${isToday ? 'Jadwal Hari Ini' : 'Pengingat Besok (H-1)'}: ${k.judul}`,
        message: `${k.petani_nama || 'Petani'} (Desa ${k.desa || '-'}) • Dosis/Bahan: ${k.bahan_dosis || '-'}`,
        severity: 'info',
        category: 'JADWAL',
        href: '/dashboard',
        targetRole: ['PETANI', 'PPL', 'POKTAN', 'ADMIN_DINAS'],
        desa: k.desa || '',
        urgent: isToday,
      });
    }

    // 4. Verifikasi & Otorisasi e-RDKK
    if (menungguPplCount > 0) {
      alerts.push({
        id: 'alert-ppl',
        title: `${menungguPplCount} Berkas Usulan Menunggu Verifikasi PPL`,
        message:
          'Terdapat usulan lahan & e-RDKK dari Poktan yang perlu diperiksa kelengkapan SPPT/KTP dan titik koordinatnya.',
        severity: 'warning',
        category: 'ERDKK',
        href: '/pengajuan',
        targetRole: ['PPL', 'ADMIN_DINAS', 'POKTAN'],
      });
    }

    if (menungguDinasCount > 0) {
      alerts.push({
        id: 'alert-dinas',
        title: `${menungguDinasCount} Usulan Siap Disahkan SK Kuota Kecamatan`,
        message:
          'Berkas telah lolos verifikasi lapangan BPP dan menunggu otorisasi Koordinator Kecamatan Lembeyan.',
        severity: 'info',
        category: 'ERDKK',
        href: '/pengajuan',
        targetRole: ['ADMIN_DINAS', 'PPL', 'POKTAN'],
      });
    }

    // 5. Peringatan Stok Kios Menipis
    for (const s of stokList) {
      if (s.stokSisaKg < 500) {
        alerts.push({
          id: `alert-stok-${s.id}`,
          title: `Peringatan Stok ${s.jenisPupuk} (${s.namaKios})`,
          message: `Sisa stok ${s.jenisPupuk} tinggal ${s.stokSisaKg} Kg, mendekati batas minimum penyaluran.`,
          severity: 'warning',
          category: 'STOK_KIOS',
          href: '/kios',
          targetRole: ['KIOS', 'ADMIN_DINAS'],
        });
      }
    }

    alerts.push({
      id: 'alert-sk-ready',
      title: `${disetujuiCount} Kuota Petani Aktif di Lampiran SK e-RDKK`,
      message:
        'Dokumen SK & Lampiran Resmi e-RDKK Kecamatan Lembeyan siap dicetak atau diekspor ke format CSV Kementan.',
      severity: 'success',
      category: 'ERDKK',
      href: '/cetak-erdkk',
      targetRole: ['ADMIN_DINAS', 'PPL', 'POKTAN', 'KIOS', 'PETANI'],
    });

    // Filter opsional per role & desa bila diminta client mobile
    const filteredAlerts = alerts.filter((a) => {
      if (filterRole && !a.targetRole.includes(filterRole)) return false;
      if (
        filterDesa &&
        filterRole === 'PETANI' &&
        a.category === 'OPT' &&
        a.desa &&
        a.desa.trim().toLowerCase() !== filterDesa
      ) {
        // Petani tetap menerima peringatan darurat lintas desa jika DARURAT, selain itu fokus desanya
        return a.severity === 'danger';
      }
      return true;
    });

    // Susun Log Audit Aktivitas (Audit Trail Inspektorat — Gabungan Tabel Permanen audit_logs + Aktivitas Utama)
    const auditLogs: Array<{
      id: string;
      timestamp: string;
      actor: string;
      action: string;
      detail: string;
      category: string;
      href: string;
    }> = [];

    try {
      const persistent = await queryAuditLogs({ limit: 8 });
      for (const pLog of persistent.logs) {
        auditLogs.push({
          id: pLog.id,
          timestamp: pLog.createdAt,
          actor: pLog.actor,
          action: pLog.action,
          detail: pLog.detail,
          category: pLog.category,
          href: pLog.href || '/audit-log',
        });
      }
    } catch {
      // Non-fatal
    }

    for (const o of optPendingRows.slice(0, 4)) {
      auditLogs.push({
        id: `audit-opt-${o.id}`,
        timestamp: o.created_at ? new Date(o.created_at).toISOString() : new Date().toISOString(),
        actor: o.petani_nama || 'Pelapor OPT',
        action: `Laporan Serangan OPT (${o.no_laporan})`,
        detail: `${o.nama_opt} • Tingkat ${o.tingkat_serangan} • Desa ${o.desa || '-'}`,
        category: 'OPT',
        href: '/opt',
      });
    }

    for (const p of pengajuanList.slice(0, 6)) {
      if (p.status === 'DISETUJUI_DINAS') {
        auditLogs.push({
          id: `audit-p-${p.id}`,
          timestamp: p.tanggalPersetujuan
            ? new Date(p.tanggalPersetujuan).toISOString()
            : new Date(p.updatedAt).toISOString(),
          actor: p.disetujuiOleh || 'Admin Kecamatan Lembeyan',
          action: 'Mengesahkan SK Kuota e-RDKK',
          detail: `${p.namaPemilik} (NIK: ${p.nikPemilik}) • ${p.luasHa} Ha (${p.komoditasRencana}) Desa ${p.desa}`,
          category: 'ERDKK',
          href: '/pengajuan',
        });
      } else if (p.status === 'DIVERIFIKASI_PPL') {
        auditLogs.push({
          id: `audit-p-${p.id}`,
          timestamp: p.tanggalVerifikasi
            ? new Date(p.tanggalVerifikasi).toISOString()
            : new Date(p.updatedAt).toISOString(),
          actor: p.diverifikasiOleh || 'Iis Sugiarti, S.P (PPL BPP)',
          action: 'Memverifikasi Lapangan & Poligon Sawah',
          detail: `${p.namaPemilik} • ${p.luasHa} Ha (${p.komoditasRencana}) Desa ${p.desa}`,
          category: 'ERDKK',
          href: '/pengajuan',
        });
      } else {
        auditLogs.push({
          id: `audit-p-${p.id}`,
          timestamp: new Date(p.createdAt).toISOString(),
          actor: p.poktan?.nama || 'Pengurus Poktan',
          action: 'Mengajukan Usulan Lahan e-RDKK Baru',
          detail: `${p.namaPemilik} (TTL: ${p.tempatLahir || 'Magetan'}, Ibu: ${p.namaIbuKandung || '-'})`,
          category: 'ERDKK',
          href: '/pengajuan',
        });
      }
    }

    for (const t of penyaluranList.slice(0, 5)) {
      auditLogs.push({
        id: `audit-t-${t.id}`,
        timestamp: new Date(t.tanggalPenyaluran).toISOString(),
        actor: `${t.petugasKios} (${t.namaKios})`,
        action: `Penebusan Pupuk Bersubsidi (${t.nomorNota})`,
        detail: `${t.petani?.nama || 'Petani'} • Urea ${t.jumlahUreaKg}Kg, NPK ${t.jumlahNpkKg}Kg, Org ${t.jumlahOrganikKg}Kg`,
        category: 'PENYALURAN',
        href: `/cetak-nota/${t.id}`,
      });
    }

    for (const m of mutasiList.slice(0, 3)) {
      auditLogs.push({
        id: `audit-m-${m.id}`,
        timestamp: new Date(m.tanggal).toISOString(),
        actor: m.petugas || 'Petugas Gudang KPL',
        action: `Mutasi Stok ${m.jenisPupuk} (${m.tipeMutasi})`,
        detail: `${m.namaKios} • ${m.jumlahKg} Kg (${m.nomorReferensi || '-'})`,
        category: 'STOK_KIOS',
        href: '/kios',
      });
    }

    auditLogs.sort((a, b) => new Date(b.timestamp).getTime() - new Date(a.timestamp).getTime());

    const optAlertsCount = filteredAlerts.filter((a) => a.category === 'OPT').length;
    const jadwalReminderCount = filteredAlerts.filter((a) => a.category === 'JADWAL').length;
    const urgentCount = filteredAlerts.filter((a) => a.urgent || a.severity === 'danger').length;

    return NextResponse.json({
      success: true,
      serverTime: new Date().toISOString(),
      counts: {
        menungguPplCount,
        menungguDinasCount,
        disetujuiCount,
        optAlertsCount,
        jadwalReminderCount,
        urgentCount,
        totalUnread: menungguPplCount + menungguDinasCount + optAlertsCount + jadwalReminderCount,
      },
      alerts: filteredAlerts,
      auditLogs: auditLogs.slice(0, 12),
    });
  } catch (error: any) {
    return NextResponse.json(
      { success: false, error: error.message || 'Gagal memuat notifikasi' },
      { status: 500 }
    );
  }
}
