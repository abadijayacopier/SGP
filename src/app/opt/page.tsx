'use client';

import React, { useCallback, useEffect, useMemo, useState } from 'react';
import {
  Bug,
  Plus,
  RefreshCw,
  AlertTriangle,
  CheckCircle2,
  MapPin,
  Search,
  Trash2,
  X,
  Stethoscope,
  CalendarCheck,
  Megaphone,
  Eye,
  ScanSearch,
  Sparkles,
  Camera,
  Loader2,
  ShieldCheck,
} from 'lucide-react';
import { useAuth } from '@/lib/auth-context';
import { showSuccess, showError, showConfirm } from '@/lib/sweetalert';

const STATUS_STYLE: Record<string, string> = {
  DILAPORKAN: 'bg-rose-100 text-rose-800',
  DICEK_PPL: 'bg-sky-100 text-sky-800',
  DITANGANI: 'bg-amber-100 text-amber-800',
  SELESAI: 'bg-emerald-600 text-white',
};

const TINGKAT_STYLE: Record<string, string> = {
  RINGAN: 'bg-emerald-50 text-emerald-700 border-emerald-200',
  SEDANG: 'bg-amber-50 text-amber-800 border-amber-200',
  BERAT: 'bg-orange-100 text-orange-800 border-orange-300',
  PUSO: 'bg-rose-100 text-rose-800 border-rose-300',
};

const inputCls =
  'w-full px-3 py-2 border border-slate-200 rounded-xl text-sm focus:ring-2 focus:ring-emerald-500 outline-none';

async function api(url: string, method = 'GET', body?: unknown) {
  const res = await fetch(url, {
    method,
    headers: body ? { 'Content-Type': 'application/json' } : undefined,
    body: body ? JSON.stringify(body) : undefined,
    cache: 'no-store',
  });
  const json = await res.json().catch(() => ({ success: false, error: 'Respons server tidak valid' }));
  if (!json.success) throw new Error(json.error || 'Terjadi kesalahan');
  return json;
}

async function compressImage(file: File): Promise<string> {
  const dataUrl: string = await new Promise((resolve, reject) => {
    const r = new FileReader();
    r.onload = () => resolve(String(r.result));
    r.onerror = reject;
    r.readAsDataURL(file);
  });
  const img: HTMLImageElement = await new Promise((resolve, reject) => {
    const i = new Image();
    i.onload = () => resolve(i);
    i.onerror = reject;
    i.src = dataUrl;
  });
  const scale = Math.min(1, 900 / Math.max(img.width, img.height));
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(img.width * scale);
  canvas.height = Math.round(img.height * scale);
  canvas.getContext('2d')!.drawImage(img, 0, 0, canvas.width, canvas.height);
  return canvas.toDataURL('image/jpeg', 0.6);
}

export default function OptPage() {
  const { currentUser } = useAuth();
  const isPplOrAdmin = currentUser.role === 'ADMIN_DINAS' || currentUser.role === 'PPL';
  const isPetani = currentUser.role === 'PETANI';

  const [rows, setRows] = useState<any[]>([]);
  const [peringatan, setPeringatan] = useState<any[]>([]);
  const [katalog, setKatalog] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [statusFilter, setStatusFilter] = useState('SEMUA');
  const [search, setSearch] = useState('');

  const [createOpen, setCreateOpen] = useState(false);
  const [aiStatus, setAiStatus] = useState<{ aiConfigured: boolean; model: string; totalScans: number } | null>(null);
  const [warnOpen, setWarnOpen] = useState(false);
  const [detail, setDetail] = useState<any | null>(null);

  useEffect(() => {
    fetch('/api/opt/diagnosa', { cache: 'no-store' })
      .then((r) => r.json())
      .then((j) => {
        if (j.success && j.data) setAiStatus(j.data);
      })
      .catch(() => {});
  }, []);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const q = new URLSearchParams({ status: statusFilter });
      if (isPetani && currentUser.petaniId) q.set('petaniId', currentUser.petaniId);
      const j = await api(`/api/opt?${q}`);
      setRows(j.data || []);
      setPeringatan(j.peringatan || []);
      setKatalog(j.katalogOpt || []);
    } catch (e: any) {
      showError('Gagal memuat laporan OPT', e.message);
    } finally {
      setLoading(false);
    }
  }, [statusFilter, isPetani, currentUser.petaniId]);

  useEffect(() => {
    load();
  }, [load]);

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!q) return rows;
    return rows.filter(
      (r) =>
        (r.namaOpt || '').toLowerCase().includes(q) ||
        (r.petaniNama || '').toLowerCase().includes(q) ||
        (r.desa || '').toLowerCase().includes(q) ||
        (r.noLaporan || '').toLowerCase().includes(q)
    );
  }, [rows, search]);

  const stats = useMemo(
    () => ({
      total: rows.length,
      dilaporkan: rows.filter((r) => r.status === 'DILAPORKAN').length,
      ditangani: rows.filter((r) => r.status === 'DICEK_PPL' || r.status === 'DITANGANI').length,
      selesai: rows.filter((r) => r.status === 'SELESAI').length,
    }),
    [rows]
  );

  return (
    <div className="space-y-5 pb-24">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <div className="w-11 h-11 rounded-2xl bg-rose-600 text-white flex items-center justify-center">
            <Bug size={22} />
          </div>
          <div>
            <div className="flex flex-wrap items-center gap-2">
              <h1 className="text-lg font-extrabold text-slate-900">Laporan Hama & Penyakit (OPT)</h1>
              {aiStatus && (
                <span
                  className={`px-2 py-0.5 rounded-full text-[10px] font-bold border inline-flex items-center gap-1 ${
                    aiStatus.aiConfigured
                      ? 'bg-emerald-50 text-emerald-800 border-emerald-200'
                      : 'bg-sky-50 text-sky-800 border-sky-200'
                  }`}
                >
                  <Sparkles size={11} />
                  {aiStatus.aiConfigured ? 'Gemini AI Vision Aktif' : 'Sistem Pakar BPP Siap'}
                  {aiStatus.totalScans > 0 ? ` · ${aiStatus.totalScans} scan` : ''}
                </span>
              )}
            </div>
            <p className="text-xs text-slate-500">
              Smart OPT AI Scanner, pelaporan gejala sawah, tindak lanjut PPL, peta sebaran GIS & catat otomatis ke Jadwal Tanam
            </p>
          </div>
        </div>
        <div className="flex flex-wrap gap-2">
          <button
            onClick={load}
            className="px-3 py-2 rounded-xl bg-slate-100 text-slate-700 text-xs font-bold flex items-center gap-1"
          >
            <RefreshCw size={14} className={loading ? 'animate-spin' : ''} /> Muat ulang
          </button>
          {isPplOrAdmin && (
            <button
              onClick={() => setWarnOpen(true)}
              className="px-3 py-2 rounded-xl bg-amber-600 text-white text-xs font-bold flex items-center gap-1"
            >
              <Megaphone size={14} /> Kirim Peringatan Dini
            </button>
          )}
          <button
            onClick={() => setCreateOpen(true)}
            className="px-3 py-2 rounded-xl bg-teal-700 hover:bg-teal-800 text-white text-xs font-bold flex items-center gap-1 shadow-xs"
          >
            <ScanSearch size={14} /> Scan Foto AI & Lapor OPT
          </button>
        </div>
      </div>

      {/* Banner Peringatan Dini Wabah Desa */}
      {peringatan.length > 0 && (
        <div className="space-y-2">
          {peringatan.map((w) => (
            <div
              key={w.id}
              className={`p-3.5 rounded-2xl border flex items-start justify-between gap-3 ${
                w.tingkat === 'DARURAT'
                  ? 'bg-rose-50 border-rose-200 text-rose-900'
                  : 'bg-amber-50 border-amber-200 text-amber-900'
              }`}
            >
              <div className="flex items-start gap-2.5 text-xs">
                <AlertTriangle size={18} className="shrink-0 mt-0.5" />
                <div>
                  <div className="font-extrabold">
                    [{w.tingkat}] WASPADA {w.namaOpt.toUpperCase()} — DESA {w.desa.toUpperCase()} ({w.sumber})
                  </div>
                  <div className="mt-0.5">{w.pesan}</div>
                </div>
              </div>
              {w.sumber === 'BPP' && isPplOrAdmin && (
                <button
                  onClick={async () => {
                    await api('/api/opt', 'PATCH', { aksi: 'TUTUP_PERINGATAN', id: w.id });
                    load();
                  }}
                  className="text-xs font-bold underline shrink-0"
                >
                  Tutup
                </button>
              )}
            </div>
          ))}
        </div>
      )}

      {/* Ringkasan */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <StatCard label="Total Laporan" value={stats.total} tone="slate" />
        <StatCard label="Menunggu Cek PPL" value={stats.dilaporkan} tone="rose" />
        <StatCard label="Dicek / Ditangani" value={stats.ditangani} tone="amber" />
        <StatCard label="Terkendali / Selesai" value={stats.selesai} tone="emerald" />
      </div>

      {/* Filter */}
      <div className="bg-white p-4 rounded-3xl border border-slate-200 space-y-3">
        <div className="flex flex-wrap gap-2 items-center justify-between">
          <div className="flex gap-1.5 overflow-x-auto">
            {['SEMUA', 'DILAPORKAN', 'DICEK_PPL', 'DITANGANI', 'SELESAI'].map((st) => (
              <button
                key={st}
                onClick={() => setStatusFilter(st)}
                className={`px-3 py-1.5 rounded-xl text-xs font-bold whitespace-nowrap ${
                  statusFilter === st ? 'bg-emerald-600 text-white' : 'bg-slate-100 text-slate-600'
                }`}
              >
                {st.replace('_', ' ')}
              </button>
            ))}
          </div>
          <div className="relative min-w-[230px]">
            <Search size={14} className="absolute left-3 top-2.5 text-slate-400" />
            <input
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="Cari OPT, petani, desa..."
              className={`${inputCls} pl-8 text-xs`}
            />
          </div>
        </div>

        <div className="overflow-x-auto">
          <table className="w-full text-xs">
            <thead className="text-left text-slate-500 border-b border-slate-100">
              <tr>
                <th className="p-2">No. Laporan</th>
                <th className="p-2">Jenis OPT</th>
                <th className="p-2">Petani & Desa</th>
                <th className="p-2">Tingkat</th>
                <th className="p-2">Luas</th>
                <th className="p-2">Status</th>
                <th className="p-2 text-right">Aksi</th>
              </tr>
            </thead>
            <tbody>
              {filtered.map((r) => (
                <tr key={r.id} className="border-t border-slate-100 hover:bg-slate-50">
                  <td className="p-2 font-mono">{r.noLaporan}</td>
                  <td className="p-2">
                    <div className="font-bold text-slate-800">{r.namaOpt}</div>
                    <div className="text-[11px] text-slate-500">
                      {r.kategoriOpt} · {r.komoditas}
                    </div>
                  </td>
                  <td className="p-2">
                    <div className="font-semibold text-slate-800">{r.petaniNama}</div>
                    <div className="text-[11px] text-slate-500">
                      Desa {r.desa || '-'} {r.namaLahan ? `· ${r.namaLahan}` : ''}
                    </div>
                  </td>
                  <td className="p-2">
                    <span className={`px-2 py-0.5 rounded-full border font-bold text-[10px] ${TINGKAT_STYLE[r.tingkatSerangan] || ''}`}>
                      {r.tingkatSerangan}
                    </span>
                  </td>
                  <td className="p-2">{Number(r.luasTerdampakHa || 0).toFixed(2)} Ha</td>
                  <td className="p-2">
                    <span className={`px-2 py-0.5 rounded-full font-bold text-[10px] ${STATUS_STYLE[r.status] || ''}`}>
                      {r.status.replace('_', ' ')}
                    </span>
                  </td>
                  <td className="p-2 text-right">
                    <button
                      onClick={() => setDetail(r)}
                      className="px-2.5 py-1 rounded-lg bg-emerald-50 text-emerald-700 font-bold inline-flex items-center gap-1"
                    >
                      <Eye size={13} /> Detail
                    </button>
                  </td>
                </tr>
              ))}
              {filtered.length === 0 && (
                <tr>
                  <td colSpan={7} className="p-8 text-center text-slate-400">
                    Belum ada laporan OPT.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        </div>
      </div>

      {createOpen && (
        <CreateOptModal
          katalog={katalog}
          currentUser={currentUser}
          onClose={() => setCreateOpen(false)}
          onSaved={() => {
            setCreateOpen(false);
            load();
          }}
        />
      )}

      {warnOpen && (
        <CreateWarningModal
          katalog={katalog}
          pengirim={currentUser.name}
          onClose={() => setWarnOpen(false)}
          onSaved={() => {
            setWarnOpen(false);
            load();
          }}
        />
      )}

      {detail && (
        <DetailOptModal
          data={detail}
          isPplOrAdmin={isPplOrAdmin}
          actor={currentUser.name}
          onClose={() => setDetail(null)}
          onChanged={(updated) => {
            setDetail(updated);
            load();
          }}
          onDeleted={() => {
            setDetail(null);
            load();
          }}
        />
      )}
    </div>
  );
}

function StatCard({ label, value, tone }: { label: string; value: number; tone: string }) {
  const cls: Record<string, string> = {
    slate: 'bg-slate-50 text-slate-800',
    rose: 'bg-rose-50 text-rose-700',
    amber: 'bg-amber-50 text-amber-800',
    emerald: 'bg-emerald-50 text-emerald-700',
  };
  return (
    <div className={`rounded-2xl p-3.5 ${cls[tone]}`}>
      <div className="text-[11px] font-semibold opacity-80">{label}</div>
      <div className="text-xl font-extrabold">{value}</div>
    </div>
  );
}

function CreateOptModal({
  katalog,
  currentUser,
  onClose,
  onSaved,
}: {
  katalog: any[];
  currentUser: any;
  onClose: () => void;
  onSaved: () => void;
}) {
  const [petaniList, setPetaniList] = useState<any[]>([]);
  const [petaniId, setPetaniId] = useState(currentUser.petaniId || '');
  const [petaniNama, setPetaniNama] = useState(currentUser.role === 'PETANI' ? currentUser.name : '');
  const [desa, setDesa] = useState('');
  const [komoditas, setKomoditas] = useState('Padi');
  const [kategoriOpt, setKategoriOpt] = useState('HAMA');
  const [namaOpt, setNamaOpt] = useState(katalog[0]?.nama || 'Wereng Batang Coklat (WBC)');
  const [tingkat, setTingkat] = useState('SEDANG');
  const [luas, setLuas] = useState('0.25');
  const [lat, setLat] = useState('');
  const [lng, setLng] = useState('');
  const [gejala, setGejala] = useState('');
  const [foto, setFoto] = useState('');
  const [saving, setSaving] = useState(false);
  const [scanningAi, setScanningAi] = useState(false);
  const [aiResult, setAiResult] = useState<any | null>(null);

  const runAiScan = async (overrideFoto?: string) => {
    const imgToUse = overrideFoto ?? foto;
    if (!imgToUse && !gejala.trim()) {
      showError('Data Belum Cukup', 'Unggah foto gejala tanaman atau isi teks gejala terlebih dahulu.');
      return;
    }
    setScanningAi(true);
    try {
      const j = await api('/api/opt/diagnosa', 'POST', {
        imageBase64: imgToUse,
        komoditas,
        gejala,
        desa,
        luasHa: Number(luas) || 0,
        pelapor: currentUser.name,
      });
      const res = j.data;
      setAiResult(res);

      // Cocokkan dengan katalog resmi jika ada, atau gunakan hasil AI langsung
      const match = katalog.find(
        (k) => k.nama.toLowerCase() === String(res.namaOpt || '').toLowerCase()
      );
      if (match) {
        setNamaOpt(match.nama);
        setKategoriOpt(match.kategori);
      } else if (res.namaOpt) {
        setNamaOpt(res.namaOpt);
        setKategoriOpt(res.kategoriOpt || 'HAMA');
      }
      if (res.tingkatSerangan) setTingkat(res.tingkatSerangan);
      if (res.ringkasanGejala && !gejala.trim()) {
        setGejala(res.ringkasanGejala);
      }
    } catch (e: any) {
      showError('Analisa AI Gagal', e.message);
    } finally {
      setScanningAi(false);
    }
  };

  useEffect(() => {
    fetch('/api/petani')
      .then((r) => r.json())
      .then((j) => {
        if (j.success && Array.isArray(j.data)) setPetaniList(j.data);
      })
      .catch(() => {});
  }, []);

  const useGps = () => {
    if (!navigator.geolocation) return showError('Browser tidak mendukung GPS');
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        setLat(pos.coords.latitude.toFixed(6));
        setLng(pos.coords.longitude.toFixed(6));
      },
      (err) => showError('Gagal mengambil GPS', err.message)
    );
  };

  const submit = async () => {
    setSaving(true);
    try {
      await api('/api/opt', 'POST', {
        petaniId,
        petaniNama,
        desa,
        komoditas,
        kategoriOpt,
        namaOpt,
        tingkatSerangan: tingkat,
        luasTerdampakHa: Number(luas) || 0,
        latitude: lat ? Number(lat) : null,
        longitude: lng ? Number(lng) : null,
        gejala,
        fotoGejala: foto,
        pelaporNama: currentUser.name,
        pelaporRole: currentUser.role,
      });
      showSuccess('Laporan OPT terkirim', 'PPL akan segera menindaklanjuti.');
      onSaved();
    } catch (e: any) {
      showError('Gagal mengirim laporan', e.message);
    } finally {
      setSaving(false);
    }
  };

  return (
    <Modal title="Lapor Serangan Hama / Penyakit (OPT)" onClose={onClose}>
      <div className="space-y-3 text-xs">
        <div>
          <label className="font-bold text-slate-600 block mb-1">Petani / Pemilik Lahan</label>
          <select
            value={petaniId}
            onChange={(e) => {
              const id = e.target.value;
              setPetaniId(id);
              const found = petaniList.find((p) => p.id === id);
              if (found) {
                setPetaniNama(found.nama);
                setDesa(found.desa || '');
              }
            }}
            className={inputCls}
          >
            <option value="">— Pilih Petani Terdaftar (atau isi manual di bawah) —</option>
            {petaniList.slice(0, 300).map((p) => (
              <option key={p.id} value={p.id}>
                {p.nama} · Desa {p.desa} ({p.nik})
              </option>
            ))}
          </select>
        </div>

        {!petaniId && (
          <div className="grid grid-cols-2 gap-2">
            <input placeholder="Nama Petani *" value={petaniNama} onChange={(e) => setPetaniNama(e.target.value)} className={inputCls} />
            <input placeholder="Desa *" value={desa} onChange={(e) => setDesa(e.target.value)} className={inputCls} />
          </div>
        )}

        {/* Smart OPT AI Scanner Card */}
        <div className="p-3.5 rounded-2xl bg-gradient-to-br from-emerald-50 via-teal-50/70 to-white border border-emerald-200 space-y-2.5">
          <div className="flex items-center justify-between gap-2">
            <div className="flex items-center gap-2">
              <div className="w-8 h-8 rounded-xl bg-teal-700 text-white flex items-center justify-center shrink-0">
                <ScanSearch size={16} />
              </div>
              <div>
                <div className="font-extrabold text-emerald-950 text-xs">Smart OPT AI Scanner (Gemini Vision)</div>
                <div className="text-[11px] text-emerald-700">
                  Foto daun/batang terserang lalu analisa otomatis jenis hama, tingkat serangan & solusi cepat
                </div>
              </div>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <label className="px-3 py-2 rounded-xl bg-white border border-emerald-300 text-emerald-800 font-bold inline-flex items-center gap-1.5 cursor-pointer hover:bg-emerald-50">
              <Camera size={14} />
              <span>{foto ? 'Ganti Foto Tanaman' : 'Pilih / Ambil Foto Gejala'}</span>
              <input
                type="file"
                accept="image/*"
                capture="environment"
                className="hidden"
                onChange={async (e) => {
                  const file = e.target.files?.[0];
                  if (!file) return;
                  const compressed = await compressImage(file);
                  setFoto(compressed);
                }}
              />
            </label>

            <button
              type="button"
              disabled={scanningAi || (!foto && !gejala.trim())}
              onClick={() => runAiScan()}
              className="px-3.5 py-2 rounded-xl bg-teal-700 hover:bg-teal-800 text-white font-bold inline-flex items-center gap-1.5 disabled:opacity-50"
            >
              {scanningAi ? <Loader2 size={14} className="animate-spin" /> : <Sparkles size={14} />}
              <span>{scanningAi ? 'Menganalisa Foto...' : 'Analisa dengan AI OPT'}</span>
            </button>
          </div>

          {foto && (
            <img
              src={foto}
              alt="Preview Foto Gejala"
              className="max-h-40 rounded-xl border border-emerald-200 object-cover"
            />
          )}

          {aiResult && (
            <div className="p-3 rounded-xl bg-white border border-emerald-200 space-y-1.5 shadow-2xs">
              <div className="flex flex-wrap items-center justify-between gap-1.5">
                <span className="font-extrabold text-emerald-900 text-xs flex items-center gap-1">
                  <ShieldCheck size={14} className="text-emerald-600" />
                  Indikasi: {aiResult.namaOpt}
                </span>
                <div className="flex items-center gap-1.5">
                  <span className="px-2 py-0.5 rounded-full bg-emerald-100 text-emerald-800 font-bold text-[10px]">
                    Keyakinan {aiResult.confidence}%
                  </span>
                  <span className="px-2 py-0.5 rounded-full bg-slate-100 text-slate-700 font-bold text-[10px]">
                    {aiResult.source === 'GEMINI_AI' ? 'Gemini AI' : 'Sistem Pakar'}
                  </span>
                </div>
              </div>
              {aiResult.ringkasanGejala && (
                <p className="text-[11px] text-slate-600">{aiResult.ringkasanGejala}</p>
              )}
              <div className="p-2 rounded-lg bg-emerald-50/70 text-[11px] text-emerald-950 space-y-0.5">
                <div>
                  <strong>Penanganan Cepat:</strong> {aiResult.rekomendasiCepat}
                </div>
                <div>
                  <strong>Anjuran Bahan / Dosis:</strong> {aiResult.pestisidaDosis}
                </div>
              </div>
              {aiResult.fallbackReason && (
                <p className="text-[10px] text-amber-700">{aiResult.fallbackReason}</p>
              )}
              <p className="text-[10px] text-slate-400 italic">{aiResult.catatanVerifikasiPpl}</p>
            </div>
          )}
        </div>

        <div>
          <label className="font-bold text-slate-600 block mb-1">Jenis Hama / Penyakit (OPT)</label>
          <select
            value={katalog.some((k) => k.nama === namaOpt) ? namaOpt : '__CUSTOM__'}
            onChange={(e) => {
              if (e.target.value === '__CUSTOM__') return;
              setNamaOpt(e.target.value);
              const hit = katalog.find((k) => k.nama === e.target.value);
              if (hit) {
                setKategoriOpt(hit.kategori);
                setKomoditas(hit.komoditas);
              }
            }}
            className={inputCls}
          >
            {katalog.map((k) => (
              <option key={k.nama} value={k.nama}>
                [{k.kategori}] {k.nama} ({k.komoditas})
              </option>
            ))}
            {!katalog.some((k) => k.nama === namaOpt) && (
              <option value="__CUSTOM__">[Hasil AI] {namaOpt}</option>
            )}
          </select>
        </div>

        <div className="grid grid-cols-3 gap-2">
          <div>
            <label className="font-bold text-slate-600 block mb-1">Tingkat Serangan</label>
            <select value={tingkat} onChange={(e) => setTingkat(e.target.value)} className={inputCls}>
              <option value="RINGAN">Ringan (&lt; 25%)</option>
              <option value="SEDANG">Sedang (25–50%)</option>
              <option value="BERAT">Berat (50–85%)</option>
              <option value="PUSO">Puso (&gt; 85%)</option>
            </select>
          </div>
          <div>
            <label className="font-bold text-slate-600 block mb-1">Luas Terdampak (Ha)</label>
            <input type="number" step="0.01" value={luas} onChange={(e) => setLuas(e.target.value)} className={inputCls} />
          </div>
          <div>
            <label className="font-bold text-slate-600 block mb-1">Komoditas</label>
            <input value={komoditas} onChange={(e) => setKomoditas(e.target.value)} className={inputCls} />
          </div>
        </div>

        <div className="grid grid-cols-3 gap-2 items-end">
          <input placeholder="Latitude (opsional)" value={lat} onChange={(e) => setLat(e.target.value)} className={inputCls} />
          <input placeholder="Longitude (opsional)" value={lng} onChange={(e) => setLng(e.target.value)} className={inputCls} />
          <button type="button" onClick={useGps} className="px-3 py-2 rounded-xl bg-sky-50 text-sky-700 font-bold flex items-center justify-center gap-1">
            <MapPin size={14} /> GPS Saya
          </button>
        </div>

        <textarea
          rows={3}
          placeholder="Jelaskan gejala di lapangan (mis. daun menguning, pangkal batang membusuk, banyak wereng di pangkal rumpun)..."
          value={gejala}
          onChange={(e) => setGejala(e.target.value)}
          className={inputCls}
        />

        <button
          disabled={saving}
          onClick={submit}
          className="w-full py-2.5 rounded-xl bg-emerald-600 text-white font-bold disabled:opacity-50"
        >
          {saving ? 'Mengirim...' : 'Kirim Laporan OPT'}
        </button>
      </div>
    </Modal>
  );
}

function CreateWarningModal({
  katalog,
  pengirim,
  onClose,
  onSaved,
}: {
  katalog: any[];
  pengirim: string;
  onClose: () => void;
  onSaved: () => void;
}) {
  const [desa, setDesa] = useState('Kediren');
  const [namaOpt, setNamaOpt] = useState(katalog[0]?.nama || 'Wereng Batang Coklat (WBC)');
  const [tingkat, setTingkat] = useState('WASPADA');
  const [pesan, setPesan] = useState('');
  const [saving, setSaving] = useState(false);

  const submit = async () => {
    setSaving(true);
    try {
      await api('/api/opt', 'POST', { type: 'PERINGATAN', desa, namaOpt, tingkat, pesan, pengirim });
      showSuccess('Peringatan Dini Terkirim', `Muncul otomatis di Beranda petani & petugas Desa ${desa}.`);
      onSaved();
    } catch (e: any) {
      showError('Gagal mengirim peringatan', e.message);
    } finally {
      setSaving(false);
    }
  };

  return (
    <Modal title="Kirim Peringatan Dini Wabah OPT (BPP)" onClose={onClose}>
      <div className="space-y-3 text-xs">
        <input placeholder="Nama Desa *" value={desa} onChange={(e) => setDesa(e.target.value)} className={inputCls} />
        <select value={namaOpt} onChange={(e) => setNamaOpt(e.target.value)} className={inputCls}>
          {katalog.map((k) => (
            <option key={k.nama} value={k.nama}>
              {k.nama}
            </option>
          ))}
        </select>
        <select value={tingkat} onChange={(e) => setTingkat(e.target.value)} className={inputCls}>
          <option value="WASPADA">WASPADA</option>
          <option value="DARURAT">DARURAT (Gerakan Pengendalian Massal)</option>
        </select>
        <textarea
          rows={3}
          placeholder="Instruksi pengendalian serentak untuk petani desa..."
          value={pesan}
          onChange={(e) => setPesan(e.target.value)}
          className={inputCls}
        />
        <button disabled={saving} onClick={submit} className="w-full py-2.5 rounded-xl bg-amber-600 text-white font-bold">
          {saving ? 'Mengirim...' : 'Terbitkan Peringatan'}
        </button>
      </div>
    </Modal>
  );
}

function DetailOptModal({
  data,
  isPplOrAdmin,
  actor,
  onClose,
  onChanged,
  onDeleted,
}: {
  data: any;
  isPplOrAdmin: boolean;
  actor: string;
  onClose: () => void;
  onChanged: (d: any) => void;
  onDeleted: () => void;
}) {
  const [rekomendasi, setRekomendasi] = useState(data.rekomendasiPpl || '');
  const [dosis, setDosis] = useState(data.pestisidaDosis || '');
  const [catatJadwal, setCatatJadwal] = useState(true);
  const [busy, setBusy] = useState(false);
  const [aiAssisting, setAiAssisting] = useState(false);

  const assistWithAi = async () => {
    setAiAssisting(true);
    try {
      const j = await api('/api/opt/diagnosa', 'POST', {
        imageBase64: data.fotoGejala || '',
        komoditas: data.komoditas || 'Padi',
        gejala: `${data.namaOpt || ''} ${data.gejala || ''}`.trim(),
        desa: data.desa || '',
        luasHa: Number(data.luasTerdampakHa) || 0,
        pelapor: actor,
      });
      const res = j.data;
      if (res?.rekomendasiCepat) {
        setRekomendasi(
          `[${res.source === 'GEMINI_AI' ? 'Saran AI' : 'Sistem Pakar'} · ${res.confidence}%] ${res.rekomendasiCepat}`
        );
      }
      if (res?.pestisidaDosis) setDosis(res.pestisidaDosis);
      showSuccess('Rekomendasi AI Siap', 'Silakan periksa atau sesuaikan sebelum disimpan ke petani.');
    } catch (e: any) {
      showError('Gagal Meminta Saran AI', e.message);
    } finally {
      setAiAssisting(false);
    }
  };

  const doPatch = async (payload: any, msg: string) => {
    setBusy(true);
    try {
      const j = await api('/api/opt', 'PATCH', { id: data.id, oleh: actor, ...payload });
      showSuccess(msg);
      onChanged(j.data);
    } catch (e: any) {
      showError('Gagal', e.message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal title={`${data.noLaporan} · ${data.namaOpt}`} onClose={onClose} wide>
      <div className="space-y-4 text-xs">
        <div className="flex flex-wrap gap-2 items-center">
          <span className={`px-2 py-0.5 rounded-full font-bold ${STATUS_STYLE[data.status]}`}>{data.status.replace('_', ' ')}</span>
          <span className={`px-2 py-0.5 rounded-full border font-bold ${TINGKAT_STYLE[data.tingkatSerangan]}`}>
            Serangan {data.tingkatSerangan}
          </span>
          <span className="text-slate-500">
            {data.petaniNama} · Desa {data.desa || '-'} · {Number(data.luasTerdampakHa || 0).toFixed(2)} Ha
          </span>
        </div>

        {data.gejala && (
          <div className="p-3 rounded-xl bg-slate-50">
            <div className="font-bold text-slate-700 mb-1">Gejala Dilaporkan:</div>
            <p className="text-slate-700">{data.gejala}</p>
          </div>
        )}

        {data.fotoGejala && (
          <div>
            <div className="font-bold text-slate-700 mb-1">Foto Gejala:</div>
            <img src={data.fotoGejala} alt="Gejala OPT" className="max-h-60 rounded-2xl border border-slate-200 object-contain" />
          </div>
        )}

        {data.rekomendasiPpl && (
          <div className="p-3 rounded-xl bg-emerald-50 border border-emerald-200 space-y-1">
            <div className="font-bold text-emerald-800 flex items-center gap-1">
              <Stethoscope size={14} /> Rekomendasi PPL ({data.petugasPpl || '-'})
            </div>
            <p className="text-slate-800">{data.rekomendasiPpl}</p>
            {data.pestisidaDosis && (
              <p className="font-semibold text-emerald-900">Pestisida / Dosis: {data.pestisidaDosis}</p>
            )}
            {data.jadwalTanamId && (
              <p className="text-[11px] text-emerald-700 flex items-center gap-1">
                <CalendarCheck size={13} /> Tercatat otomatis ke Jadwal Tanam Petani
              </p>
            )}
          </div>
        )}

        {isPplOrAdmin && data.status !== 'SELESAI' && (
          <div className="p-3 rounded-2xl border border-sky-200 bg-sky-50 space-y-2">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="font-bold text-sky-900">Tindak Lanjut Petugas PPL</div>
              <button
                type="button"
                disabled={aiAssisting}
                onClick={assistWithAi}
                className="px-2.5 py-1 rounded-lg bg-teal-700 hover:bg-teal-800 text-white font-bold inline-flex items-center gap-1 text-[11px] disabled:opacity-50"
              >
                {aiAssisting ? <Loader2 size={12} className="animate-spin" /> : <Sparkles size={12} />}
                <span>{aiAssisting ? 'Menganalisa...' : 'Bantu Solusi AI'}</span>
              </button>
            </div>
            <textarea
              rows={2}
              placeholder="Rekomendasi pengendalian (hayati / kimia / sanitasi lahan)..."
              value={rekomendasi}
              onChange={(e) => setRekomendasi(e.target.value)}
              className={inputCls}
            />
            <input
              placeholder="Pestisida / Agensia Hayati & Dosis (mis. Applaud 1.5 ml/L atau Beauveria bassiana)"
              value={dosis}
              onChange={(e) => setDosis(e.target.value)}
              className={inputCls}
            />
            {data.petaniId && (
              <label className="flex items-center gap-1.5 text-slate-700">
                <input type="checkbox" checked={catatJadwal} onChange={(e) => setCatatJadwal(e.target.checked)} />
                Catat otomatis sebagai kegiatan semprot di Jadwal Tanam petani
              </label>
            )}
            <div className="flex flex-wrap gap-2">
              {data.status === 'DILAPORKAN' && (
                <button
                  disabled={busy}
                  onClick={() => doPatch({ aksi: 'CEK_PPL' }, 'Ditandai sedang dicek PPL')}
                  className="px-3 py-2 rounded-xl bg-sky-600 text-white font-bold"
                >
                  Tandai Dicek PPL
                </button>
              )}
              <button
                disabled={busy}
                onClick={() =>
                  doPatch(
                    { aksi: 'TINDAK_LANJUT', rekomendasiPpl: rekomendasi, pestisidaDosis: dosis, catatKeJadwal: catatJadwal },
                    'Rekomendasi PPL disimpan'
                  )
                }
                className="px-3 py-2 rounded-xl bg-emerald-600 text-white font-bold"
              >
                Simpan Solusi & Tangani
              </button>
              <button
                disabled={busy}
                onClick={() => doPatch({ aksi: 'SELESAI' }, 'Serangan dinyatakan selesai/terkendali')}
                className="px-3 py-2 rounded-xl bg-teal-700 text-white font-bold flex items-center gap-1"
              >
                <CheckCircle2 size={14} /> Tandai Selesai
              </button>
            </div>
          </div>
        )}

        {isPplOrAdmin && (
          <div className="flex justify-end">
            <button
              onClick={async () => {
                if (!(await showConfirm({ title: 'Hapus laporan OPT ini?', icon: 'warning' }))) return;
                await api(`/api/opt?id=${data.id}`, 'DELETE');
                showSuccess('Laporan dihapus');
                onDeleted();
              }}
              className="px-3 py-2 rounded-xl bg-rose-50 text-rose-600 font-bold flex items-center gap-1"
            >
              <Trash2 size={14} /> Hapus
            </button>
          </div>
        )}
      </div>
    </Modal>
  );
}

function Modal({ title, onClose, children, wide }: { title: string; onClose: () => void; children: React.ReactNode; wide?: boolean }) {
  return (
    <div className="fixed inset-0 z-[1000] bg-slate-900/50 flex items-end sm:items-center justify-center p-2" onClick={onClose}>
      <div
        className={`bg-white rounded-3xl w-full ${wide ? 'max-w-2xl' : 'max-w-lg'} max-h-[92vh] overflow-y-auto`}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="sticky top-0 bg-white p-4 border-b border-slate-100 flex justify-between items-center">
          <h2 className="font-extrabold text-slate-900 text-sm">{title}</h2>
          <button onClick={onClose} className="p-1 rounded-lg hover:bg-slate-100">
            <X size={18} />
          </button>
        </div>
        <div className="p-4">{children}</div>
      </div>
    </div>
  );
}
