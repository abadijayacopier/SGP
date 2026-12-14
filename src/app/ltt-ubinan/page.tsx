'use client';

import React, { useCallback, useEffect, useMemo, useState } from 'react';
import {
  Wheat,
  Scale,
  TrendingUp,
  Download,
  Plus,
  RefreshCw,
  Trash2,
  X,
  BarChart3,
  CheckCircle2,
  AlertTriangle,
} from 'lucide-react';
import { useAuth } from '@/lib/auth-context';
import { showConfirm, showError, showSuccess } from '@/lib/sweetalert';

const BULAN_LIST = [
  'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
  'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
];

const DESA_LEMBEYAN = [
  'Kediren', 'Lembeyan Kulon', 'Lembeyan Wetan', 'Dukuh', 'Krowe',
  'Nguri', 'Pupus', 'Tapen', 'Tunggur', 'Tugu',
];

const inputCls =
  'w-full px-3 py-2 border border-slate-200 rounded-xl text-xs focus:ring-2 focus:ring-emerald-500 outline-none bg-white';

export default function LttUbinanPage() {
  const { currentUser } = useAuth();
  const canInput = ['ADMIN_DINAS', 'PPL', 'POKTAN', 'GAPOKTAN'].includes(currentUser.role);

  const [tab, setTab] = useState<'REKAP' | 'LTT' | 'UBINAN' | 'HARGA'>('REKAP');
  const [tahun, setTahun] = useState(new Date().getFullYear());
  const [desaFilter, setDesaFilter] = useState('SEMUA');
  const [loading, setLoading] = useState(true);
  const [data, setData] = useState<any>({
    ltt: [],
    ubinan: [],
    harga: [],
    rekapDesa: [],
    summary: {},
  });

  const [modalType, setModalType] = useState<'LTT' | 'UBINAN' | 'HARGA' | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const q = new URLSearchParams({ tahun: String(tahun) });
      if (desaFilter !== 'SEMUA') q.set('desa', desaFilter);
      const res = await fetch(`/api/ltt-ubinan?${q}`, { cache: 'no-store' });
      const j = await res.json();
      if (!j.success) throw new Error(j.error || 'Gagal memuat data');
      setData(j.data);
    } catch (e: any) {
      showError('Gagal Memuat LTT & Ubinan', e.message);
    } finally {
      setLoading(false);
    }
  }, [tahun, desaFilter]);

  useEffect(() => {
    load();
  }, [load]);

  const s = data.summary || {};

  const deleteItem = async (type: 'LTT' | 'UBINAN' | 'HARGA', id: string) => {
    const ok = await showConfirm({ title: `Hapus data ${type} ini?`, icon: 'warning' });
    if (!ok) return;
    try {
      const res = await fetch(`/api/ltt-ubinan?type=${type}&id=${id}`, { method: 'DELETE' });
      const j = await res.json();
      if (!j.success) throw new Error(j.error || 'Gagal menghapus');
      showSuccess('Data dihapus');
      load();
    } catch (e: any) {
      showError('Gagal', e.message);
    }
  };

  return (
    <div className="space-y-5 pb-24">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <div className="w-11 h-11 rounded-2xl bg-emerald-700 text-white flex items-center justify-center shadow-sm">
            <Wheat size={22} />
          </div>
          <div>
            <h1 className="text-lg font-extrabold text-slate-900">
              LTT, Ubinan BPS & Estimasi Panen
            </h1>
            <p className="text-xs text-slate-500">
              Laporan Luas Tambah Tanam, produktivitas ubinan 2,5×2,5 m (GKP/GKG) & pantauan harga gabah vs HPP Bulog
            </p>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <select
            value={tahun}
            onChange={(e) => setTahun(Number(e.target.value))}
            className="px-3 py-2 rounded-xl border border-slate-200 text-xs font-bold bg-white"
          >
            {[2025, 2026, 2027].map((y) => (
              <option key={y} value={y}>
                Tahun {y}
              </option>
            ))}
          </select>
          <select
            value={desaFilter}
            onChange={(e) => setDesaFilter(e.target.value)}
            className="px-3 py-2 rounded-xl border border-slate-200 text-xs font-bold bg-white"
          >
            <option value="SEMUA">Semua Desa (Lembeyan)</option>
            {DESA_LEMBEYAN.map((d) => (
              <option key={d} value={d}>
                Desa {d}
              </option>
            ))}
          </select>
          <button
            onClick={load}
            className="px-3 py-2 rounded-xl bg-slate-100 hover:bg-slate-200 text-slate-700 text-xs font-bold inline-flex items-center gap-1"
          >
            <RefreshCw size={14} className={loading ? 'animate-spin' : ''} /> Muat Ulang
          </button>
          <a
            href={`/api/ltt-ubinan?tahun=${tahun}&desa=${encodeURIComponent(desaFilter)}&format=csv`}
            className="px-3 py-2 rounded-xl bg-sky-700 hover:bg-sky-800 text-white text-xs font-bold inline-flex items-center gap-1"
          >
            <Download size={14} /> Ekspor CSV Dinas
          </a>
        </div>
      </div>

      {/* Ringkasan KPI */}
      <div className="grid grid-cols-2 lg:grid-cols-5 gap-3">
        <KpiCard label="Total LTT (Tanam)" value={`${s.totalLttHa ?? 0} Ha`} sub={`Target ${s.totalTargetHa ?? 0} Ha`} tone="emerald" />
        <KpiCard label="Total Luas Panen" value={`${s.totalPanenHa ?? 0} Ha`} sub="Akumulasi tahun berjalan" tone="teal" />
        <KpiCard label="Rata-Rata Provitas GKP" value={`${s.rataProvitasGkpTonHa ?? 0} Ton/Ha`} sub={`${s.jumlahSampelUbinan ?? 0} sampel ubinan BPS`} tone="amber" />
        <KpiCard label="Estimasi Produksi GKP" value={`${s.estimasiTotalProduksiGkpTon ?? 0} Ton`} sub="Gabah Kering Panen" tone="sky" />
        <KpiCard label="Estimasi Produksi GKG" value={`${s.estimasiTotalProduksiGkgTon ?? 0} Ton`} sub="Konversi standar 84%" tone="slate" />
      </div>

      {/* Tabs + Quick Input Actions */}
      <div className="flex flex-wrap items-center justify-between gap-3 bg-white p-3 rounded-2xl border border-slate-200">
        <div className="flex flex-wrap gap-1.5">
          {[
            { id: 'REKAP', label: 'Rekap Per Desa', icon: BarChart3 },
            { id: 'LTT', label: `Laporan LTT (${data.ltt.length})`, icon: Wheat },
            { id: 'UBINAN', label: `Ubinan BPS (${data.ubinan.length})`, icon: Scale },
            { id: 'HARGA', label: `Harga Gabah & HPP (${data.harga.length})`, icon: TrendingUp },
          ].map((t) => {
            const Icon = t.icon;
            return (
              <button
                key={t.id}
                onClick={() => setTab(t.id as any)}
                className={`px-3 py-2 rounded-xl text-xs font-bold inline-flex items-center gap-1.5 ${
                  tab === t.id ? 'bg-emerald-600 text-white shadow-xs' : 'bg-slate-100 text-slate-700 hover:bg-slate-200'
                }`}
              >
                <Icon size={14} /> {t.label}
              </button>
            );
          })}
        </div>

        {canInput && (
          <div className="flex flex-wrap gap-2">
            <button
              onClick={() => setModalType('LTT')}
              className="px-3 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-bold inline-flex items-center gap-1"
            >
              <Plus size={14} /> Input LTT
            </button>
            <button
              onClick={() => setModalType('UBINAN')}
              className="px-3 py-2 rounded-xl bg-amber-600 hover:bg-amber-700 text-white text-xs font-bold inline-flex items-center gap-1"
            >
              <Scale size={14} /> Input Ubinan
            </button>
            <button
              onClick={() => setModalType('HARGA')}
              className="px-3 py-2 rounded-xl bg-teal-700 hover:bg-teal-800 text-white text-xs font-bold inline-flex items-center gap-1"
            >
              <TrendingUp size={14} /> Update Harga
            </button>
          </div>
        )}
      </div>

      {/* Konten Tab */}
      <div className="bg-white rounded-3xl border border-slate-200 p-4 overflow-x-auto">
        {tab === 'REKAP' && (
          <table className="w-full text-xs">
            <thead className="text-left text-slate-500 border-b border-slate-100">
              <tr>
                <th className="p-2.5">Desa</th>
                <th className="p-2.5">Total LTT (Ha)</th>
                <th className="p-2.5">Target & Capaian</th>
                <th className="p-2.5">Luas Panen (Ha)</th>
                <th className="p-2.5">Ubinan (Sampel)</th>
                <th className="p-2.5">Provitas GKP / GKG</th>
                <th className="p-2.5 text-right">Estimasi Panen (Ton)</th>
              </tr>
            </thead>
            <tbody>
              {data.rekapDesa.map((d: any) => (
                <tr key={d.desa} className="border-t border-slate-100 hover:bg-slate-50">
                  <td className="p-2.5 font-extrabold text-slate-900">Desa {d.desa}</td>
                  <td className="p-2.5 font-bold text-emerald-700">{d.totalLttHa} Ha</td>
                  <td className="p-2.5">
                    <span>{d.totalTargetHa} Ha</span>
                    <span className="ml-1.5 px-1.5 py-0.5 rounded-full bg-emerald-50 text-emerald-700 font-bold text-[10px]">
                      {d.capaianLttPersen}%
                    </span>
                  </td>
                  <td className="p-2.5 font-semibold">{d.totalPanenHa} Ha</td>
                  <td className="p-2.5">{d.jumlahSampelUbinan} titik</td>
                  <td className="p-2.5">
                    <span className="font-bold text-amber-800">{d.rataProvitasGkpTonHa}</span> /{' '}
                    <span className="text-slate-600">{d.rataProvitasGkgTonHa} Ton/Ha</span>
                  </td>
                  <td className="p-2.5 text-right">
                    <div className="font-extrabold text-slate-900">{d.estimasiProduksiGkpTon} Ton GKP</div>
                    <div className="text-[10px] text-slate-500">≈ {d.estimasiProduksiGkgTon} Ton GKG</div>
                  </td>
                </tr>
              ))}
              {data.rekapDesa.length === 0 && (
                <tr>
                  <td colSpan={7} className="p-10 text-center text-slate-400">
                    Belum ada data LTT atau Ubinan untuk tahun {tahun}. Klik <strong>Input LTT</strong> atau <strong>Input Ubinan</strong> untuk mulai mencatat.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        )}

        {tab === 'LTT' && (
          <table className="w-full text-xs">
            <thead className="text-left text-slate-500 border-b border-slate-100">
              <tr>
                <th className="p-2.5">Periode</th>
                <th className="p-2.5">Desa & Poktan</th>
                <th className="p-2.5">Komoditas / Varietas</th>
                <th className="p-2.5">LTT (Ha)</th>
                <th className="p-2.5">Luas Panen (Ha)</th>
                <th className="p-2.5">Est. Panen</th>
                <th className="p-2.5 text-right">Aksi</th>
              </tr>
            </thead>
            <tbody>
              {data.ltt.map((r: any) => (
                <tr key={r.id} className="border-t border-slate-100 hover:bg-slate-50">
                  <td className="p-2.5">
                    <div className="font-bold">{BULAN_LIST[(r.bulan || 1) - 1]} {r.tahun}</div>
                    <div className="text-[10px] text-slate-500">{r.musimTanam}</div>
                  </td>
                  <td className="p-2.5">
                    <div className="font-bold text-slate-900">Desa {r.desa}</div>
                    <div className="text-[11px] text-slate-500">{r.poktanNama || '-'}</div>
                  </td>
                  <td className="p-2.5">
                    <span className="font-bold text-emerald-800">{r.komoditas}</span>
                    {r.varietas && <span className="text-slate-500"> · {r.varietas}</span>}
                  </td>
                  <td className="p-2.5 font-extrabold text-emerald-700">{r.luasTanamHa} Ha</td>
                  <td className="p-2.5 font-bold text-amber-800">{r.luasPanenHa} Ha</td>
                  <td className="p-2.5 text-slate-600">{r.estimasiPanenTanggal || '-'}</td>
                  <td className="p-2.5 text-right">
                    {canInput && (
                      <button
                        onClick={() => deleteItem('LTT', r.id)}
                        className="p-1.5 rounded-lg bg-rose-50 text-rose-600 hover:bg-rose-100"
                      >
                        <Trash2 size={14} />
                      </button>
                    )}
                  </td>
                </tr>
              ))}
              {data.ltt.length === 0 && (
                <tr>
                  <td colSpan={7} className="p-10 text-center text-slate-400">
                    Belum ada laporan Luas Tambah Tanam (LTT).
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        )}

        {tab === 'UBINAN' && (
          <table className="w-full text-xs">
            <thead className="text-left text-slate-500 border-b border-slate-100">
              <tr>
                <th className="p-2.5">Tanggal</th>
                <th className="p-2.5">Petani & Desa</th>
                <th className="p-2.5">Komoditas</th>
                <th className="p-2.5">Sampel (2,5×2,5 m)</th>
                <th className="p-2.5">Provitas GKP</th>
                <th className="p-2.5">Provitas GKG</th>
                <th className="p-2.5">Est. Hamparan</th>
                <th className="p-2.5 text-right">Aksi</th>
              </tr>
            </thead>
            <tbody>
              {data.ubinan.map((u: any) => (
                <tr key={u.id} className="border-t border-slate-100 hover:bg-slate-50">
                  <td className="p-2.5 font-mono">{u.tanggalUbinan}</td>
                  <td className="p-2.5">
                    <div className="font-bold text-slate-900">{u.petaniNama}</div>
                    <div className="text-[11px] text-slate-500">
                      Desa {u.desa} {u.poktanNama ? `· ${u.poktanNama}` : ''}
                    </div>
                  </td>
                  <td className="p-2.5">
                    <div className="font-bold text-emerald-800">{u.komoditas}</div>
                    <div className="text-[10px] text-slate-500">{u.varietas} ({u.umurTanamanHst} HST)</div>
                  </td>
                  <td className="p-2.5 font-bold">{u.beratUbinanKg} kg</td>
                  <td className="p-2.5">
                    <span className="font-extrabold text-emerald-700">{u.provitasGkpTonHa} Ton/Ha</span>
                    <div className="text-[10px] text-slate-500">{u.provitasKuHa} Ku/Ha</div>
                  </td>
                  <td className="p-2.5 font-bold text-sky-800">{u.provitasGkgTonHa} Ton/Ha</td>
                  <td className="p-2.5">
                    {u.luasHamparanHa > 0 ? (
                      <>
                        <div className="font-bold">{u.estimasiProduksiTon} Ton</div>
                        <div className="text-[10px] text-slate-500">dari {u.luasHamparanHa} Ha</div>
                      </>
                    ) : (
                      '-'
                    )}
                  </td>
                  <td className="p-2.5 text-right">
                    {canInput && (
                      <button
                        onClick={() => deleteItem('UBINAN', u.id)}
                        className="p-1.5 rounded-lg bg-rose-50 text-rose-600 hover:bg-rose-100"
                      >
                        <Trash2 size={14} />
                      </button>
                    )}
                  </td>
                </tr>
              ))}
              {data.ubinan.length === 0 && (
                <tr>
                  <td colSpan={8} className="p-10 text-center text-slate-400">
                    Belum ada sampel ubinan BPS tercatat.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        )}

        {tab === 'HARGA' && (
          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-3">
            {data.harga.map((h: any) => {
              const above = h.statusHpp !== 'DI_BAWAH_HPP';
              return (
                <div
                  key={h.id}
                  className="p-4 rounded-2xl border border-slate-200 bg-slate-50/60 space-y-2 relative"
                >
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <div className="text-xs font-extrabold text-slate-900">{h.komoditas}</div>
                      <div className="text-[11px] text-slate-500">
                        {h.desa} · {h.tanggal}
                      </div>
                    </div>
                    <span
                      className={`px-2 py-0.5 rounded-full text-[10px] font-bold inline-flex items-center gap-1 ${
                        above ? 'bg-emerald-100 text-emerald-800' : 'bg-rose-100 text-rose-800'
                      }`}
                    >
                      {above ? <CheckCircle2 size={11} /> : <AlertTriangle size={11} />}
                      {above ? 'Sesuai/Di Atas HPP' : 'Di Bawah HPP'}
                    </span>
                  </div>

                  <div className="flex items-baseline justify-between pt-1">
                    <div>
                      <div className="text-[10px] text-slate-500">Harga Petani</div>
                      <div className="text-lg font-black text-emerald-800">
                        Rp {Number(h.hargaPetaniRp).toLocaleString('id-ID')}/kg
                      </div>
                    </div>
                    <div className="text-right">
                      <div className="text-[10px] text-slate-500">Acuan HPP Bulog</div>
                      <div className="text-xs font-bold text-slate-700">
                        Rp {Number(h.hppBulogRp).toLocaleString('id-ID')}/kg
                      </div>
                    </div>
                  </div>
                  {h.catatan && <p className="text-[11px] text-slate-600">{h.catatan}</p>}
                  {canInput && (
                    <div className="flex justify-end pt-1">
                      <button
                        onClick={() => deleteItem('HARGA', h.id)}
                        className="text-[11px] text-rose-600 font-bold inline-flex items-center gap-1 hover:underline"
                      >
                        <Trash2 size={12} /> Hapus
                      </button>
                    </div>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </div>

      {/* Modal Input */}
      {modalType && (
        <LttInputModal
          type={modalType}
          tahun={tahun}
          petugas={currentUser.name}
          onClose={() => setModalType(null)}
          onSaved={() => {
            setModalType(null);
            load();
          }}
        />
      )}
    </div>
  );
}

function KpiCard({ label, value, sub, tone }: { label: string; value: string; sub: string; tone: string }) {
  const cls: Record<string, string> = {
    emerald: 'bg-emerald-50 border-emerald-200 text-emerald-900',
    teal: 'bg-teal-50 border-teal-200 text-teal-900',
    amber: 'bg-amber-50 border-amber-200 text-amber-900',
    sky: 'bg-sky-50 border-sky-200 text-sky-900',
    slate: 'bg-slate-50 border-slate-200 text-slate-900',
  };
  return (
    <div className={`p-3.5 rounded-2xl border ${cls[tone] || cls.slate}`}>
      <div className="text-[11px] font-bold opacity-75">{label}</div>
      <div className="text-xl font-black mt-0.5">{value}</div>
      <div className="text-[10px] opacity-70 mt-0.5">{sub}</div>
    </div>
  );
}

function LttInputModal({
  type,
  tahun,
  petugas,
  onClose,
  onSaved,
}: {
  type: 'LTT' | 'UBINAN' | 'HARGA';
  tahun: number;
  petugas: string;
  onClose: () => void;
  onSaved: () => void;
}) {
  const [saving, setSaving] = useState(false);
  const [desa, setDesa] = useState('Kediren');
  const [poktanNama, setPoktanNama] = useState('');
  const [komoditas, setKomoditas] = useState(type === 'HARGA' ? 'Gabah Kering Panen (GKP)' : 'Padi');
  const [varietas, setVarietas] = useState('Inpari 32');
  const [musimTanam, setMusimTanam] = useState('MT 1');
  const [bulan, setBulan] = useState(new Date().getMonth() + 1);
  const [luasTanamHa, setLuasTanamHa] = useState('12.5');
  const [luasPanenHa, setLuasPanenHa] = useState('0');
  const [targetLttHa, setTargetLttHa] = useState('25');
  const [estimasiPanenTanggal, setEstimasiPanenTanggal] = useState('');

  // Ubinan fields
  const [petaniNama, setPetaniNama] = useState('');
  const [beratUbinanKg, setBeratUbinanKg] = useState('4.2');
  const [luasHamparanHa, setLuasHamparanHa] = useState('1.5');
  const [umurHst, setUmurHst] = useState('105');

  // Harga fields
  const [hargaPetaniRp, setHargaPetaniRp] = useState('6700');
  const [hppBulogRp, setHppBulogRp] = useState('6500');
  const [catatan, setCatatan] = useState('');

  const liveUbinan = useMemo(() => {
    const kg = Math.max(0, Number(beratUbinanKg) || 0);
    const kuHa = Number(((kg / 6.25) * 100).toFixed(2));
    const gkp = Number((kuHa / 10).toFixed(2));
    const gkg = Number((gkp * 0.84).toFixed(2));
    const total = Number((gkp * (Number(luasHamparanHa) || 0)).toFixed(2));
    return { kuHa, gkp, gkg, total };
  }, [beratUbinanKg, luasHamparanHa]);

  const submit = async () => {
    setSaving(true);
    try {
      const payload =
        type === 'LTT'
          ? {
              type: 'LTT',
              tahun,
              bulan,
              musimTanam,
              desa,
              poktanNama,
              komoditas,
              varietas,
              luasTanamHa: Number(luasTanamHa) || 0,
              luasPanenHa: Number(luasPanenHa) || 0,
              targetLttHa: Number(targetLttHa) || 0,
              estimasiPanenTanggal,
              petugas,
              catatan,
            }
          : type === 'UBINAN'
          ? {
              type: 'UBINAN',
              tahun,
              musimTanam,
              desa,
              poktanNama,
              petaniNama,
              komoditas,
              varietas,
              umurTanamanHst: Number(umurHst) || 105,
              panjangM: 2.5,
              lebarM: 2.5,
              beratUbinanKg: Number(beratUbinanKg) || 0,
              luasHamparanHa: Number(luasHamparanHa) || 0,
              petugas,
              catatan,
            }
          : {
              type: 'HARGA',
              desa,
              komoditas,
              hargaPetaniRp: Number(hargaPetaniRp) || 0,
              hppBulogRp: Number(hppBulogRp) || 0,
              petugas,
              catatan,
            };

      const res = await fetch('/api/ltt-ubinan', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      });
      const j = await res.json();
      if (!j.success) throw new Error(j.error || 'Gagal menyimpan');
      showSuccess('Berhasil Disimpan', j.message);
      onSaved();
    } catch (e: any) {
      showError('Gagal Menyimpan', e.message);
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="fixed inset-0 z-[1000] bg-slate-900/50 flex items-center justify-center p-3" onClick={onClose}>
      <div className="bg-white rounded-3xl w-full max-w-lg max-h-[92vh] overflow-y-auto" onClick={(e) => e.stopPropagation()}>
        <div className="p-4 border-b border-slate-100 flex items-center justify-between">
          <h2 className="font-extrabold text-sm text-slate-900">
            {type === 'LTT'
              ? 'Input Laporan LTT & Luas Panen'
              : type === 'UBINAN'
              ? 'Input Sampel Ubinan BPS (2,5 × 2,5 m)'
              : 'Update Info Harga Gabah & HPP Bulog'}
          </h2>
          <button onClick={onClose} className="p-1 rounded-lg hover:bg-slate-100">
            <X size={18} />
          </button>
        </div>

        <div className="p-4 space-y-3 text-xs">
          <div className="grid grid-cols-2 gap-2">
            <div>
              <label className="font-bold text-slate-600 block mb-1">Desa *</label>
              <select value={desa} onChange={(e) => setDesa(e.target.value)} className={inputCls}>
                {DESA_LEMBEYAN.map((d) => (
                  <option key={d} value={d}>
                    Desa {d}
                  </option>
                ))}
              </select>
            </div>
            <div>
              <label className="font-bold text-slate-600 block mb-1">Komoditas</label>
              {type === 'HARGA' ? (
                <select value={komoditas} onChange={(e) => setKomoditas(e.target.value)} className={inputCls}>
                  <option>Gabah Kering Panen (GKP)</option>
                  <option>Gabah Kering Giling (GKG)</option>
                  <option>Beras Medium</option>
                  <option>Jagung Pipilan Kering</option>
                  <option>Kedelai Lokal</option>
                </select>
              ) : (
                <select value={komoditas} onChange={(e) => setKomoditas(e.target.value)} className={inputCls}>
                  <option>Padi</option>
                  <option>Jagung</option>
                  <option>Kedelai</option>
                  <option>Tebu</option>
                </select>
              )}
            </div>
          </div>

          {type === 'LTT' && (
            <>
              <div className="grid grid-cols-3 gap-2">
                <div>
                  <label className="font-bold text-slate-600 block mb-1">Bulan</label>
                  <select value={bulan} onChange={(e) => setBulan(Number(e.target.value))} className={inputCls}>
                    {BULAN_LIST.map((b, i) => (
                      <option key={b} value={i + 1}>
                        {b}
                      </option>
                    ))}
                  </select>
                </div>
                <div>
                  <label className="font-bold text-slate-600 block mb-1">Musim Tanam</label>
                  <select value={musimTanam} onChange={(e) => setMusimTanam(e.target.value)} className={inputCls}>
                    <option>MT 1</option>
                    <option>MT 2</option>
                    <option>MT 3</option>
                  </select>
                </div>
                <div>
                  <label className="font-bold text-slate-600 block mb-1">Varietas</label>
                  <input value={varietas} onChange={(e) => setVarietas(e.target.value)} className={inputCls} />
                </div>
              </div>
              <input placeholder="Nama Poktan / Hamparan (opsional)" value={poktanNama} onChange={(e) => setPoktanNama(e.target.value)} className={inputCls} />
              <div className="grid grid-cols-3 gap-2">
                <div>
                  <label className="font-bold text-slate-600 block mb-1">LTT Tanam (Ha)</label>
                  <input type="number" step="0.01" value={luasTanamHa} onChange={(e) => setLuasTanamHa(e.target.value)} className={inputCls} />
                </div>
                <div>
                  <label className="font-bold text-slate-600 block mb-1">Luas Panen (Ha)</label>
                  <input type="number" step="0.01" value={luasPanenHa} onChange={(e) => setLuasPanenHa(e.target.value)} className={inputCls} />
                </div>
                <div>
                  <label className="font-bold text-slate-600 block mb-1">Target LTT (Ha)</label>
                  <input type="number" step="0.01" value={targetLttHa} onChange={(e) => setTargetLttHa(e.target.value)} className={inputCls} />
                </div>
              </div>
              <div>
                <label className="font-bold text-slate-600 block mb-1">Perkiraan Tanggal Panen (opsional)</label>
                <input type="date" value={estimasiPanenTanggal} onChange={(e) => setEstimasiPanenTanggal(e.target.value)} className={inputCls} />
              </div>
            </>
          )}

          {type === 'UBINAN' && (
            <>
              <div className="grid grid-cols-2 gap-2">
                <input placeholder="Nama Petani Sampel *" value={petaniNama} onChange={(e) => setPetaniNama(e.target.value)} className={inputCls} />
                <input placeholder="Nama Poktan" value={poktanNama} onChange={(e) => setPoktanNama(e.target.value)} className={inputCls} />
              </div>
              <div className="grid grid-cols-3 gap-2">
                <div>
                  <label className="font-bold text-slate-600 block mb-1">Berat Ubinan (kg) *</label>
                  <input type="number" step="0.05" value={beratUbinanKg} onChange={(e) => setBeratUbinanKg(e.target.value)} className={inputCls} />
                </div>
                <div>
                  <label className="font-bold text-slate-600 block mb-1">Luas Hamparan (Ha)</label>
                  <input type="number" step="0.05" value={luasHamparanHa} onChange={(e) => setLuasHamparanHa(e.target.value)} className={inputCls} />
                </div>
                <div>
                  <label className="font-bold text-slate-600 block mb-1">Umur (HST)</label>
                  <input type="number" value={umurHst} onChange={(e) => setUmurHst(e.target.value)} className={inputCls} />
                </div>
              </div>
              <div className="p-3 rounded-2xl bg-emerald-50 border border-emerald-200 space-y-1">
                <div className="font-extrabold text-emerald-900">Kalkulasi Otomatis Standar BPS (2,5 × 2,5 m = 6,25 m²)</div>
                <div className="grid grid-cols-2 gap-2 text-[11px] pt-1">
                  <div>Provitas GKP: <strong className="text-emerald-800">{liveUbinan.gkp} Ton/Ha</strong> ({liveUbinan.kuHa} Ku/Ha)</div>
                  <div>Provitas GKG (84%): <strong className="text-sky-800">{liveUbinan.gkg} Ton/Ha</strong></div>
                  <div className="col-span-2">Estimasi Produksi Hamparan: <strong className="text-amber-800">{liveUbinan.total} Ton GKP</strong></div>
                </div>
              </div>
            </>
          )}

          {type === 'HARGA' && (
            <div className="grid grid-cols-2 gap-2">
              <div>
                <label className="font-bold text-slate-600 block mb-1">Harga Tingkat Petani (Rp/kg) *</label>
                <input type="number" value={hargaPetaniRp} onChange={(e) => setHargaPetaniRp(e.target.value)} className={inputCls} />
              </div>
              <div>
                <label className="font-bold text-slate-600 block mb-1">Acuan HPP Bulog (Rp/kg)</label>
                <input type="number" value={hppBulogRp} onChange={(e) => setHppBulogRp(e.target.value)} className={inputCls} />
              </div>
            </div>
          )}

          <textarea rows={2} placeholder="Catatan lapangan (opsional)..." value={catatan} onChange={(e) => setCatatan(e.target.value)} className={inputCls} />

          <button
            disabled={saving}
            onClick={submit}
            className="w-full py-2.5 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white font-bold disabled:opacity-50"
          >
            {saving ? 'Menyimpan...' : 'Simpan Data'}
          </button>
        </div>
      </div>
    </div>
  );
}
