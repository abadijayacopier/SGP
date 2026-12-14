import { GoogleGenAI } from '@google/genai';
import { prisma } from '@/lib/prisma';
import { KATALOG_OPT, genOptId } from '@/lib/opt';

export interface OptDiagnosaInput {
  imageBase64?: string;
  komoditas?: string;
  gejala?: string;
  desa?: string;
  luasHa?: number;
  pelapor?: string;
}

export interface OptDiagnosaResult {
  namaOpt: string;
  kategoriOpt: 'HAMA' | 'PENYAKIT' | 'GULMA' | 'CUACA';
  tingkatSerangan: 'RINGAN' | 'SEDANG' | 'BERAT' | 'PUSO';
  confidence: number;
  ringkasanGejala: string;
  rekomendasiCepat: string;
  pestisidaDosis: string;
  tindakanPencegahan: string;
  catatanVerifikasiPpl: string;
  source: 'GEMINI_AI' | 'SISTEM_PAKAR';
  modelUsed: string;
  aiConfigured: boolean;
  fallbackReason?: string;
}

let aiLogEnsured = false;

async function ensureAiLogTable(): Promise<void> {
  if (aiLogEnsured) return;
  await prisma.$executeRawUnsafe(`
    CREATE TABLE IF NOT EXISTS opt_ai_diagnosa_log (
      id TEXT PRIMARY KEY,
      komoditas TEXT DEFAULT 'Padi',
      desa TEXT DEFAULT '',
      pelapor TEXT DEFAULT '',
      hasil_opt TEXT NOT NULL,
      kategori_opt TEXT DEFAULT 'HAMA',
      tingkat_serangan TEXT DEFAULT 'SEDANG',
      confidence INTEGER DEFAULT 0,
      source TEXT DEFAULT 'SISTEM_PAKAR',
      model_used TEXT DEFAULT '',
      created_at TIMESTAMPTZ DEFAULT NOW()
    )
  `);
  aiLogEnsured = true;
}

export function isGeminiOptConfigured(): boolean {
  const key = (process.env.GEMINI_API_KEY || process.env.GOOGLE_API_KEY || '').trim();
  return key.length > 10;
}

export function getGeminiOptModel(): string {
  return (process.env.GEMINI_OPT_MODEL || 'gemini-4-hydrogen').trim();
}

function parseDataUrl(raw: string): { mimeType: string; data: string } | null {
  const trimmed = raw.trim();
  if (!trimmed) return null;
  const match = trimmed.match(/^data:(image\/[a-zA-Z0-9.+-]+);base64,(.+)$/s);
  if (match) {
    return { mimeType: match[1].toLowerCase(), data: match[2].replace(/\s+/g, '') };
  }
  // Raw base64 fallback
  if (trimmed.length > 100 && !trimmed.startsWith('http')) {
    return { mimeType: 'image/jpeg', data: trimmed.replace(/\s+/g, '') };
  }
  return null;
}

interface RuleEntry {
  namaOpt: string;
  kategoriOpt: 'HAMA' | 'PENYAKIT' | 'GULMA' | 'CUACA';
  komoditas: string;
  keywords: string[];
  ringkasan: string;
  rekomendasi: string;
  dosis: string;
  pencegahan: string;
}

const SISTEM_PAKAR_RULES: RuleEntry[] = [
  {
    namaOpt: 'Wereng Batang Coklat (WBC)',
    kategoriOpt: 'HAMA',
    komoditas: 'Padi',
    keywords: ['wereng', 'wbc', 'pangkal', 'hopperburn', 'terbakar', 'coklat', 'mengering', 'rumpun'],
    ringkasan: 'Indikasi serangan Wereng Batang Coklat pada pangkal rumpun tanaman padi yang menyebabkan daun menguning hingga mengering seperti terbakar (hopperburn).',
    rekomendasi: 'Keringkan lahan berselang (intermittent), kurangi pupuk N berlebih, semprot terarah ke pangkal batang menggunakan insektisida sistemik/pengatur tumbuh atau agensia hayati Beauveria bassiana.',
    dosis: 'Buprofezin 100 g/L (1.5–2 ml/L air) atau Pimetrozin 50% (0.5 g/L) atau Beauveria bassiana 10 g/L',
    pencegahan: 'Gunakan varietas tahan wereng (Inpari 32/33), tanam serempak, dan pasang lampu perangkap di tepi sawah.',
  },
  {
    namaOpt: 'Penggerek Batang Padi (Sundep/Beluk)',
    kategoriOpt: 'HAMA',
    komoditas: 'Padi',
    keywords: ['sundep', 'beluk', 'penggerek', 'pucuk', 'mati', 'malai', 'hampa', 'berlubang', 'batang', 'ngengat'],
    ringkasan: 'Indikasi serangan Penggerek Batang Padi (sundep pada fase vegetatif / beluk malai hampa putih pada fase generatif) dengan lubang gerek pada batang.',
    rekomendasi: 'Kumpulkan kelompok telur di persemaian, potong pucuk terserang, aplikasikan insektisida granular pada tanah atau semprot tepat saat puncak penerbangan ngengat.',
    dosis: 'Klorantraniliprol 50 g/L (1–1.5 ml/L) atau Karbofuran 3G tabur 17 kg/Ha (sesuai rekomendasi PPL)',
    pencegahan: 'Lakukan tanam serempak dalam satu hamparan dan bersihkan jerami bekas panen untuk memutus siklus pupa.',
  },
  {
    namaOpt: 'Hawar Daun Bakteri (Kresek)',
    kategoriOpt: 'PENYAKIT',
    komoditas: 'Padi',
    keywords: ['kresek', 'hawar', 'bakteri', 'ujung daun', 'tepi daun', 'menguning', 'basah', 'layu', 'xanthomonas'],
    ringkasan: 'Indikasi Hawar Daun Bakteri (Kresek) berupa garis kuning hingga kecoklatan memanjang dari ujung/tepi daun yang meluas saat kelembapan tinggi.',
    rekomendasi: 'Hentikan pemupukan Urea/Nitrogen sementara, tambahkan Kalium (KCl), atur pengairan macak-macak, dan aplikasikan bakterisida berbahan aktif tembaga atau streptomisin sulfat.',
    dosis: 'Tembaga Oksiklorida 50% (2 g/L air) atau Bakterisida Streptomisin Sulfat 20% (0.5–1 g/L)',
    pencegahan: 'Hindari pemotongan ujung bibit saat tanam pindah dan terapkan pemupukan berimbang N-P-K.',
  },
  {
    namaOpt: 'Blast / Pyricularia (Potong Leher)',
    kategoriOpt: 'PENYAKIT',
    komoditas: 'Padi',
    keywords: ['blast', 'blas', 'belah ketupat', 'bercak', 'leher', 'potong leher', 'jamur', 'abu-abu', 'coklat'],
    ringkasan: 'Indikasi penyakit Blast (Pyricularia oryzae) berupa bercak berbentuk belah ketupat abu-abu bertepi coklat pada daun atau busuk pada pangkal leher malai.',
    rekomendasi: 'Kurangi dosis Nitrogen, jaga jarak tanam tidak terlalu rapat (Jajar Legowo), dan aplikasikan fungisida sistemik khusus blast terutama saat fase bunting hingga keluar malai.',
    dosis: 'Trisiklazol 75% (0.5–0.75 g/L air) atau Azoksistrobin + Difenokonazol (1 ml/L air)',
    pencegahan: 'Gunakan benih sehat berlabel, lakukan perlakuan benih (seed treatment), dan hindari embun malam berlebih dengan pemupukan K cukup.',
  },
  {
    namaOpt: 'Tungro (Virus)',
    kategoriOpt: 'PENYAKIT',
    komoditas: 'Padi',
    keywords: ['tungro', 'kerdil', 'oranye', 'jingga', 'kuning', 'virus', 'wereng hijau', 'terpuntir'],
    ringkasan: 'Indikasi penyakit Virus Tungro ditandai tanaman tumbuh kerdil, anakan berkurang, dan daun berubah warna kuning hingga oranye dari ujung ke pangkal.',
    rekomendasi: 'Cabut dan benamkan rumpun terserang berat segera, lalu kendalikan vektor Wereng Hijau di petak dan sekitarnya agar virus tidak meluas.',
    dosis: 'Imidakloprid 200 g/L (0.5–1 ml/L air) atau Tiametoksam 25% untuk membasmi vektor Wereng Hijau',
    pencegahan: 'Tanam serempak dengan varietas tahan tungro (Inpari 9/36/37) dan lakukan pergiliran varietas antar musim.',
  },
  {
    namaOpt: 'Walang Sangit',
    kategoriOpt: 'HAMA',
    komoditas: 'Padi',
    keywords: ['walang', 'sangit', 'bulir', 'hampa', 'bintik hitam', 'bau', 'masak susu'],
    ringkasan: 'Indikasi serangan Walang Sangit pada fase masak susu yang mengisap cairan bulir sehingga gabah menjadi hampa atau berbintik coklat kehitaman.',
    rekomendasi: 'Pasang perangkap umpan bau busuk di tepi pematang, bersihkan gulma inang, dan lakukan penyemprotan pagi/sore hari bila populasi melewati ambang ekonomi (> 6 ekor/m²).',
    dosis: 'BPMC 500 g/L (1.5–2 ml/L air) atau Fipronil 50 g/L (1 ml/L) diaplikasikan pagi/sore hari',
    pencegahan: 'Tanam serempak dalam satu blok hamparan agar fase berbunga tidak terpencar.',
  },
  {
    namaOpt: 'Tikus Sawah',
    kategoriOpt: 'HAMA',
    komoditas: 'Padi',
    keywords: ['tikus', 'terpotong', 'miring', 'lubang', 'pematang', 'rusak tengah', 'gropyokan'],
    ringkasan: 'Indikasi serangan Tikus Sawah berupa batang padi terpotong miring 45° biasanya dimulai dari bagian tengah petak sawah.',
    rekomendasi: 'Lakukan gerakan pengendalian massal (gropyokan), pengemposan belerang pada lubang aktif pematang, dan pemasangan bubu perangkap (TBS/LTBS).',
    dosis: 'Belerang pengemposan lubang aktif + Rodentisida antikoagulan (Kumatetralil/Brodifakum) hanya di stasiun umpan tertutup',
    pencegahan: 'Bersihkan semak pematang (sanitasi) dan manfaatkan musuh alami burung hantu Tyto alba (Rubuha).',
  },
  {
    namaOpt: 'Keong Mas',
    kategoriOpt: 'HAMA',
    komoditas: 'Padi',
    keywords: ['keong', 'siput', 'telur merah', 'bibit habis', 'muda', 'dimakan'],
    ringkasan: 'Indikasi serangan Keong Mas pada tanaman padi muda (< 21 HST) ditandai bibit terpotong habis dan tampak kelompok telur berwarna merah muda di batang/pematang.',
    rekomendasi: 'Pungut keong dan hancurkan telur merah muda secara mekanis, buat parit kecil (caren) di tepi sawah untuk mengeringkan lahan dangkal, atau gunakan umpan daun pepaya/talas.',
    dosis: 'Pengendalian mekanis + moluskisida nabati (saponin/biji lerak) atau Niklosamida sesuai anjuran PPL',
    pencegahan: 'Pasang saringan kawat pada saluran masuk air irigasi dan gunakan bibit usia > 21 hari.',
  },
  {
    namaOpt: 'Ulat Grayak',
    kategoriOpt: 'HAMA',
    komoditas: 'Jagung',
    keywords: ['ulat', 'grayak', 'faw', 'pucuk jagung', 'berlubang', 'kotoran', 'serbuk', 'jagung', 'daun bolong'],
    ringkasan: 'Indikasi serangan Ulat Grayak (Spodoptera frugiperda) dengan gejala daun berlubang tidak beraturan dan adanya serbuk kotoran mirip serbuk gergaji di pucuk tanaman.',
    rekomendasi: 'Semprot terarah ke bagian pucuk (corong daun) pada pagi atau sore hari menggunakan insektisida ramah lingkungan/spesifik larva.',
    dosis: 'Emamektin Benzoat 5% (0.5 g/L air) atau Spinetoram 120 g/L (0.5 ml/L) atau agensia hayati Bacillus thuringiensis',
    pencegahan: 'Amati pucuk jagung sejak umur 7 HST setiap minggu dan tanam serempak.',
  },
  {
    namaOpt: 'Bulai Jagung',
    kategoriOpt: 'PENYAKIT',
    komoditas: 'Jagung',
    keywords: ['bulai', 'putih', 'garis putih', 'tepung', 'klorosis', 'kerdil jagung'],
    ringkasan: 'Indikasi penyakit Bulai Jagung (Peronosclerospora) ditandai garis-garis klorosis putih/kuning memanjang pada daun serta lapisan spora putih mirip tepung di bawah daun pagi hari.',
    rekomendasi: 'Cabut dan musnahkan tanaman yang sudah terinfeksi sistemik agar tidak menular, lalu lindungi tanaman sehat di sekitarnya dengan fungisida sistemik.',
    dosis: 'Dimetomorf 50% (1 g/L air) atau Metalaksil 35% untuk perlakuan benih sebelum tanam',
    pencegahan: 'Wajib lakukan perlakuan benih (seed treatment) sebelum tanam dan gunakan varietas jagung tahan bulai.',
  },
  {
    namaOpt: 'Gulma / Rumput Teki & Echinochloa',
    kategoriOpt: 'GULMA',
    komoditas: 'Padi',
    keywords: ['gulma', 'rumput', 'teki', 'jajagoan', 'eceng', 'ilalang'],
    ringkasan: 'Indikasi kompetisi Gulma (rumput teki, jajagoan, atau gulma berdaun lebar) yang menyerap unsur hara pupuk subsidi tanaman utama.',
    rekomendasi: 'Lakukan penyiangan mekanis menggunakan landak/gasrok pada umur 15–25 HST atau aplikasi herbisida selektif sesuai fase pertumbuhan.',
    dosis: 'Herbisida selektif Bispiribak Natrium (1–1.5 ml/L) atau penyiangan manual/gasrok',
    pencegahan: 'Olah tanah sempurna dan jaga tinggi genangan air 2–3 cm pada 2 minggu pertama setelah tanam.',
  },
  {
    namaOpt: 'Rebah / Banjir / Kekeringan',
    kategoriOpt: 'CUACA',
    komoditas: 'Padi',
    keywords: ['rebah', 'banjir', 'kering', 'kekeringan', 'angin', 'hujan', 'genangan', 'roboh'],
    ringkasan: 'Indikasi gangguan cekaman abiotik/cuaca ekstrem (tanaman rebah karena angin/hujan, genangan banjir, atau kekeringan lahan).',
    rekomendasi: 'Buka saluran pembuangan air segera jika tergenang, ikat rumpun padi yang rebah secara berkelompok (bila fase pengisian), atau lakukan pompanisasi darurat saat kekeringan.',
    dosis: 'Aplikasi pupuk daun kaya Kalium & Silika untuk memperkuat batang + fungisida preventif bila tergenang',
    pencegahan: 'Perbaiki saluran drainase tersier dan hindari pemupukan Urea berlebih agar batang tidak lunak.',
  },
];

function diagnoseWithRuleEngine(input: OptDiagnosaInput, fallbackReason?: string): OptDiagnosaResult {
  const text = `${input.gejala || ''} ${input.komoditas || ''}`.toLowerCase();
  const komoditasLower = (input.komoditas || 'Padi').toLowerCase();

  let bestRule = SISTEM_PAKAR_RULES[0];
  let bestScore = -1;

  for (const rule of SISTEM_PAKAR_RULES) {
    let score = 0;
    if (rule.komoditas.toLowerCase() === komoditasLower) score += 2;
    for (const kw of rule.keywords) {
      if (text.includes(kw)) score += 5;
    }
    if (score > bestScore) {
      bestScore = score;
      bestRule = rule;
    }
  }

  let tingkat: 'RINGAN' | 'SEDANG' | 'BERAT' | 'PUSO' = 'SEDANG';
  if (text.includes('puso') || text.includes('habis') || text.includes('total') || text.includes('mati semua')) {
    tingkat = 'PUSO';
  } else if (text.includes('berat') || text.includes('parah') || text.includes('meluas') || text.includes('banyak')) {
    tingkat = 'BERAT';
  } else if (text.includes('sedikit') || text.includes('awal') || text.includes('ringan')) {
    tingkat = 'RINGAN';
  }

  const confidence = bestScore >= 10 ? 78 : bestScore >= 5 ? 66 : 52;

  return {
    namaOpt: bestRule.namaOpt,
    kategoriOpt: bestRule.kategoriOpt,
    tingkatSerangan: tingkat,
    confidence,
    ringkasanGejala: input.gejala?.trim()
      ? `${bestRule.ringkasan} (Catatan pelapor: ${input.gejala.trim()})`
      : bestRule.ringkasan,
    rekomendasiCepat: bestRule.rekomendasi,
    pestisidaDosis: bestRule.dosis,
    tindakanPencegahan: bestRule.pencegahan,
    catatanVerifikasiPpl:
      'Hasil skrining awal Sistem Pakar BPP Lembeyan. Konfirmasi langsung dengan Penyuluh Pertanian Lapangan (PPL) sebelum aplikasi pestisida skala luas.',
    source: 'SISTEM_PAKAR',
    modelUsed: 'BPP-RuleEngine-v1',
    aiConfigured: isGeminiOptConfigured(),
    fallbackReason,
  };
}

function normalizeKategori(val: unknown): 'HAMA' | 'PENYAKIT' | 'GULMA' | 'CUACA' {
  const s = String(val || 'HAMA').toUpperCase();
  if (s === 'PENYAKIT' || s === 'GULMA' || s === 'CUACA') return s;
  return 'HAMA';
}

function normalizeTingkat(val: unknown): 'RINGAN' | 'SEDANG' | 'BERAT' | 'PUSO' {
  const s = String(val || 'SEDANG').toUpperCase();
  if (s === 'RINGAN' || s === 'BERAT' || s === 'PUSO') return s;
  return 'SEDANG';
}

async function logDiagnosaResult(input: OptDiagnosaInput, res: OptDiagnosaResult): Promise<void> {
  try {
    await ensureAiLogTable();
    await prisma.$executeRawUnsafe(
      `INSERT INTO opt_ai_diagnosa_log (id, komoditas, desa, pelapor, hasil_opt, kategori_opt, tingkat_serangan, confidence, source, model_used)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`,
      genOptId('ai'),
      input.komoditas || 'Padi',
      input.desa || '',
      input.pelapor || '',
      res.namaOpt,
      res.kategoriOpt,
      res.tingkatSerangan,
      res.confidence,
      res.source,
      res.modelUsed
    );
  } catch {
    // Non-blocking telemetry log
  }
}

export async function diagnoseOptWithAi(input: OptDiagnosaInput): Promise<OptDiagnosaResult> {
  const apiKey = (process.env.GEMINI_API_KEY || process.env.GOOGLE_API_KEY || '').trim();
  const model = getGeminiOptModel();

  if (!apiKey) {
    const fallback = diagnoseWithRuleEngine(
      input,
      'GEMINI_API_KEY belum dipasang di Environment Variable Vercel; menggunakan Sistem Pakar BPP otomatis.'
    );
    await logDiagnosaResult(input, fallback);
    return fallback;
  }

  const catalogNames = KATALOG_OPT.map((k) => `[${k.kategori}] ${k.nama} (${k.komoditas})`).join('\n');
  const promptText = [
    'Anda adalah Penyuluh Pertanian Lapangan (PPL) & Pakar Perlindungan Tanaman (POPT) BPP Kecamatan Lembeyan, Kabupaten Magetan, Jawa Timur.',
    'Analisis foto tanaman dan/atau gejala lapangan berikut secara cermat untuk skrining awal Organisme Pengganggu Tumbuhan (OPT).',
    `Komoditas utama: ${input.komoditas || 'Padi'}`,
    input.desa ? `Lokasi: Desa ${input.desa}, Kec. Lembeyan, Magetan` : 'Lokasi: Kec. Lembeyan, Magetan',
    input.luasHa ? `Perkiraan luas terdampak: ${input.luasHa} Ha` : '',
    input.gejala ? `Gejala yang ditulis petani/petugas: ${input.gejala}` : 'Gejala teks tidak diisi, fokus analisis visual pada foto.',
    '',
    'Daftar Katalog OPT resmi BPP Lembeyan (prioritaskan memilih nama yang sama persis jika cocok):',
    catalogNames,
    '',
    'Berikan jawaban HANYA dalam format JSON valid berbahasa Indonesia yang praktis, aman, dan mengutamakan Pengendalian Hama Terpadu (PHT / agensia hayati + bahan aktif spesifik jika diperlukan).',
    'Jika foto tidak jelas atau bukan tanaman pertanian, tetap isi field JSON dengan confidence rendah (<= 35) dan jelaskan agar mengambil ulang foto bagian daun/batang terserang dengan cahaya cukup.',
  ]
    .filter(Boolean)
    .join('\n');

  const responseSchema = {
    type: 'object',
    properties: {
      namaOpt: {
        type: 'string',
        description: 'Nama OPT (prioritaskan persis seperti katalog BPP jika cocok)',
      },
      kategoriOpt: {
        type: 'string',
        enum: ['HAMA', 'PENYAKIT', 'GULMA', 'CUACA'],
      },
      tingkatSerangan: {
        type: 'string',
        enum: ['RINGAN', 'SEDANG', 'BERAT', 'PUSO'],
      },
      confidence: {
        type: 'integer',
        description: 'Tingkat keyakinan deteksi 0 sampai 100',
      },
      ringkasanGejala: {
        type: 'string',
        description: 'Ringkasan gejala visual/lapangan yang teramati dalam 1-2 kalimat jelas',
      },
      rekomendasiCepat: {
        type: 'string',
        description: 'Langkah pengendalian terpadu (kultur teknis, mekanis, hayati, kimiawi) praktis untuk petani',
      },
      pestisidaDosis: {
        type: 'string',
        description: 'Contoh bahan aktif pestisida/agensia hayati dan dosis anjuran per liter air atau per hektar',
      },
      tindakanPencegahan: {
        type: 'string',
        description: 'Saran pencegahan agar tidak meluas ke petak sekitar',
      },
    },
    required: [
      'namaOpt',
      'kategoriOpt',
      'tingkatSerangan',
      'confidence',
      'ringkasanGejala',
      'rekomendasiCepat',
      'pestisidaDosis',
      'tindakanPencegahan',
    ],
  };

  try {
    const ai = new GoogleGenAI({ apiKey });
    const parsedImg = input.imageBase64 ? parseDataUrl(input.imageBase64) : null;

    const inputParts: any[] = [{ type: 'text', text: promptText }];
    if (parsedImg) {
      inputParts.push({
        type: 'image',
        data: parsedImg.data,
        mime_type: parsedImg.mimeType,
      });
    }

    const interaction = await ai.interactions.create({
      model,
      input: inputParts,
      store: false,
      response_format: {
        type: 'text',
        mime_type: 'application/json',
        schema: responseSchema,
      },
    });

    const rawText = (interaction.output_text || '').trim();
    if (!rawText) {
      throw new Error('Respons teks Gemini kosong.');
    }

    const cleanedJson = rawText.replace(/^```json\s*/i, '').replace(/```$/i, '').trim();
    const parsed = JSON.parse(cleanedJson);

    const result: OptDiagnosaResult = {
      namaOpt: String(parsed.namaOpt || 'Wereng Batang Coklat (WBC)').trim(),
      kategoriOpt: normalizeKategori(parsed.kategoriOpt),
      tingkatSerangan: normalizeTingkat(parsed.tingkatSerangan),
      confidence: Math.max(0, Math.min(100, Math.round(Number(parsed.confidence) || 75))),
      ringkasanGejala: String(parsed.ringkasanGejala || '').trim(),
      rekomendasiCepat: String(parsed.rekomendasiCepat || '').trim(),
      pestisidaDosis: String(parsed.pestisidaDosis || '').trim(),
      tindakanPencegahan: String(parsed.tindakanPencegahan || '').trim(),
      catatanVerifikasiPpl:
        'Hasil skrining cepat Gemini AI Vision. Tetap verifikasi bersama PPL BPP Lembeyan sebelum aplikasi bahan kimia skala luas.',
      source: 'GEMINI_AI',
      modelUsed: model,
      aiConfigured: true,
    };

    await logDiagnosaResult(input, result);
    return result;
  } catch (err: any) {
    const fallback = diagnoseWithRuleEngine(
      input,
      `Gemini AI sementara tidak tersedia (${err?.message || 'gangguan koneksi'}); dialihkan ke Sistem Pakar BPP.`
    );
    await logDiagnosaResult(input, fallback);
    return fallback;
  }
}

export async function getAiDiagnosaStats(): Promise<{ totalScans: number; geminiScans: number }> {
  try {
    await ensureAiLogTable();
    const rows = (await prisma.$queryRawUnsafe(`
      SELECT
        COUNT(*)::int AS total,
        COUNT(*) FILTER (WHERE source = 'GEMINI_AI')::int AS gemini
      FROM opt_ai_diagnosa_log
    `)) as Array<{ total: number; gemini: number }>;
    return {
      totalScans: rows[0]?.total ?? 0,
      geminiScans: rows[0]?.gemini ?? 0,
    };
  } catch {
    return { totalScans: 0, geminiScans: 0 };
  }
}
