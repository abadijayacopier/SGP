import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import { queryAuditLogs } from '@/lib/audit';
import { isDefaultWeakPassword, isPasswordHashed } from '@/lib/password';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

export async function GET(req: Request) {
  try {
    const { searchParams } = new URL(req.url);
    const category = searchParams.get('category') || 'SEMUA';
    const severity = searchParams.get('severity') || 'SEMUA';
    const search = searchParams.get('search') || '';
    const limit = Number(searchParams.get('limit') || 120);
    const format = searchParams.get('format') || 'json';

    const [{ logs, summary, total }, users] = await Promise.all([
      queryAuditLogs({ category, severity, search, limit }),
      prisma.user.findMany({
        where: { role: { not: 'PETANI' } },
        select: { id: true, username: true, name: true, role: true, password: true },
      }),
    ]);

    const securityAudit = {
      totalPetugas: users.length,
      hashedCount: users.filter((u) => isPasswordHashed(u.password)).length,
      weakDefaultCount: users.filter((u) => isDefaultWeakPassword(u.password)).length,
      weakAccounts: users
        .filter((u) => isDefaultWeakPassword(u.password))
        .map((u) => ({ id: u.id, username: u.username, name: u.name, role: u.role })),
    };

    if (format === 'csv') {
      const esc = (v: string) => `"${String(v || '').replace(/"/g, '""')}"`;
      const header = 'Waktu,Pelaku,Peran,Kategori,Tingkat,Aksi,Target,Rincian';
      const lines = logs.map((l) =>
        [l.createdAt, l.actor, l.actorRole, l.category, l.severity, l.action, l.targetLabel, l.detail]
          .map(esc)
          .join(',')
      );
      return new NextResponse([header, ...lines].join('\n'), {
        status: 200,
        headers: {
          'Content-Type': 'text/csv; charset=utf-8',
          'Content-Disposition': `attachment; filename="audit-trail-bpp-lembeyan-${new Date().toISOString().slice(0, 10)}.csv"`,
        },
      });
    }

    return NextResponse.json({
      success: true,
      data: logs,
      summary,
      total,
      securityAudit,
    });
  } catch (error: any) {
    return NextResponse.json(
      { success: false, error: error?.message || 'Gagal memuat Audit Trail' },
      { status: 500 }
    );
  }
}
