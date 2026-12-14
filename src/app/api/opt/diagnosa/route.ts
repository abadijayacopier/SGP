import { NextResponse } from 'next/server';
import {
  diagnoseOptWithAi,
  getAiDiagnosaStats,
  getGeminiOptModel,
  isGeminiOptConfigured,
} from '@/lib/opt-ai';

export const dynamic = 'force-dynamic';
export const revalidate = 0;

export async function GET() {
  const stats = await getAiDiagnosaStats();
  return NextResponse.json({
    success: true,
    data: {
      aiConfigured: isGeminiOptConfigured(),
      model: getGeminiOptModel(),
      totalScans: stats.totalScans,
      geminiScans: stats.geminiScans,
    },
  });
}

export async function POST(req: Request) {
  try {
    const body = await req.json();
    const imageBase64 = typeof body.imageBase64 === 'string' ? body.imageBase64 : '';
    const gejala = typeof body.gejala === 'string' ? body.gejala : '';
    const komoditas = typeof body.komoditas === 'string' && body.komoditas.trim() ? body.komoditas.trim() : 'Padi';
    const desa = typeof body.desa === 'string' ? body.desa.trim() : '';
    const pelapor = typeof body.pelapor === 'string' ? body.pelapor.trim() : '';
    const luasHa = body.luasHa !== undefined && body.luasHa !== null ? Number(body.luasHa) : undefined;

    if (!imageBase64.trim() && !gejala.trim()) {
      return NextResponse.json(
        {
          success: false,
          error: 'Unggah foto gejala tanaman atau tuliskan gejala di lapangan terlebih dahulu untuk dianalisis.',
        },
        { status: 400 }
      );
    }

    // Batas wajar ukuran base64 (~4MB agar responsif di Vercel serverless)
    if (imageBase64.length > 5_500_000) {
      return NextResponse.json(
        { success: false, error: 'Ukuran foto terlalu besar. Kompres foto di bawah 3 MB lalu coba lagi.' },
        { status: 413 }
      );
    }

    const result = await diagnoseOptWithAi({
      imageBase64,
      gejala,
      komoditas,
      desa,
      luasHa: Number.isFinite(luasHa) ? luasHa : undefined,
      pelapor,
    });

    return NextResponse.json({
      success: true,
      data: result,
    });
  } catch (error: any) {
    return NextResponse.json(
      { success: false, error: error?.message || 'Gagal menganalisis gejala OPT.' },
      { status: 500 }
    );
  }
}
