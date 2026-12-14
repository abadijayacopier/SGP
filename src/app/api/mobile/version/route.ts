import { NextResponse } from 'next/server';

export const dynamic = 'force-dynamic';

const GITHUB_REPO = 'abadijayacopier/SGP';

// Fallback info jika GitHub Releases belum memiliki rilis atau sedang rate-limit
const FALLBACK_VERSION = {
  latestVersion: '1.8.0',
  buildNumber: 12,
  apkUrl: `https://github.com/${GITHUB_REPO}/releases/latest/download/SGP-Lembeyan-Release.apk`,
  releaseNotes:
    'Pembaruan SGP Lembeyan Mobile v1.8.0: Modul LTT, Ubinan BPS (2,5x2,5 m) & Info Harga Gabah HPP Bulog, Stok Kios DO & Opname, Buku Kas Poktan Mobile, Smart OPT AI Scanner, Notifikasi Status Bar Android, Audit Trail Neon, dan Enkripsi Sandi Scrypt.',
  forceUpdate: false,
  fileSizeBytes: 0,
  publishedAt: new Date().toISOString(),
};

function parseTagVersion(tag: string): { versionName: string; buildNumber: number } {
  // Format tag standar dari GitHub Actions: v1.1.0-b2 atau v1.1.0
  const clean = tag.replace(/^v/i, '').trim();
  const buildMatch = clean.match(/-b(\d+)$/i) || clean.match(/\+(\d+)$/);
  const buildNumber = buildMatch ? parseInt(buildMatch[1], 10) : 1;
  const versionName = clean.replace(/(-b\d+|\+\d+)$/i, '');
  return { versionName: versionName || '1.0.0', buildNumber: isNaN(buildNumber) ? 1 : buildNumber };
}

export async function GET() {
  try {
    const res = await fetch(`https://api.github.com/repos/${GITHUB_REPO}/releases/latest`, {
      headers: {
        Accept: 'application/vnd.github+json',
        'User-Agent': 'SGP-Lembeyan-Mobile-Updater/1.1',
      },
      next: { revalidate: 60 },
      signal: AbortSignal.timeout(5000),
    });

    if (!res.ok) {
      return NextResponse.json({
        success: true,
        source: 'fallback',
        data: FALLBACK_VERSION,
      });
    }

    const release = await res.json();
    const assets: any[] = Array.isArray(release.assets) ? release.assets : [];
    const apkAsset = assets.find(
      (a) =>
        typeof a?.name === 'string' &&
        a.name.toLowerCase().endsWith('.apk') &&
        typeof a?.browser_download_url === 'string'
    );

    const parsed = parseTagVersion(String(release.tag_name || 'v1.1.0-b2'));
    const bodyText = String(release.body || '').trim();
    const forceUpdate = bodyText.includes('[FORCE_UPDATE]');

    return NextResponse.json({
      success: true,
      source: 'github_releases',
      data: {
        latestVersion: parsed.versionName,
        buildNumber: parsed.buildNumber,
        tagName: release.tag_name,
        releaseName: release.name || `SGP Lembeyan v${parsed.versionName}`,
        apkUrl: apkAsset?.browser_download_url || FALLBACK_VERSION.apkUrl,
        fileSizeBytes: Number(apkAsset?.size) || 0,
        releaseNotes: bodyText.replace('[FORCE_UPDATE]', '').trim() || FALLBACK_VERSION.releaseNotes,
        forceUpdate,
        publishedAt: release.published_at || new Date().toISOString(),
      },
    });
  } catch {
    return NextResponse.json({
      success: true,
      source: 'fallback',
      data: FALLBACK_VERSION,
    });
  }
}
