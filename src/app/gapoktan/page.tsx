'use client';

import React, { useCallback, useEffect, useMemo, useState } from 'react';
import {
  Landmark,
  Plus,
  RefreshCw,
  Settings2,
  Wallet,
  FileText,
  Users,
  CheckCircle2,
  XCircle,
  Banknote,
  Printer,
  Trash2,
  AlertTriangle,
  X,
  Save,
  Calculator,
  ArrowDownRight,
  ArrowUpRight,
} from 'lucide-react';
import { useAuth } from '@/lib/auth-context';
import { formatRupiah } from '@/lib/calculations';
import { showSuccess, showError, showConfirm, showPrompt } from '@/lib/sweetalert';

// ---------- Tipe ----------
type Aturan = any;
interface Gapoktan {
  id: string;
  nama: string;
  desa: string;
  kecamatan: string;
  ketua: string;
  sekretaris: string;
  bendahara: string;
  manajerLkma: string;
  kontak: string;
  noSk: string;
  tahunPuap: number | null;
  modalAwal: number;
  status: string;
  poktan: Array<{ id: string; nama: string; ketua: string; jumlahAnggota: number }>;
  jumlahPetani: number;
  aturan: Aturan;
  aturanVersi: number;
  aturanBelumDiatur: boolean;
  ringkasan: {
    saldoKas: number;
    totalDisalurkan: number;
    danaBeredar: number;
    pendapatanJasa: number;
    pinjamanAktif: number;
    pinjamanBermasalah: number;
    pengajuanProses: number;
  };
}

const STATUS_STYLE: Record<string, string> = {
  DIAJUKAN: 'bg-slate-100 text-slate-700',
  DIREKOMENDASI: 'bg-sky-100 text-sky-800',
  DISETUJUI: 'bg-teal-100 text-teal-800',
  DICAIRKAN_SEBAGIAN: 'bg-amber-100 text-amber-800',
  DICAIRKAN: 'bg-emerald-100 text-emerald-800',
  LUNAS: 'bg-emerald-600 text-white',
  MENUNGGAK: 'bg-orange-100 text-orange-800',
  MACET: 'bg-rose-100 text-rose-800',
  DITOLAK: 'bg-rose-50 text-rose-600',
};

const LABEL = {
  skema: { BUNGA: 'Pinjaman berjasa', BAGI_HASIL: 'Bagi hasil (syariah)', YARNEN: 'Yarnen (bayar setelah panen)' },
  basis: { PER_BULAN: '% per bulan', PER_MUSIM: '% per musim', FLAT_TOTAL: '% flat total' },
  pola: { BULANAN: 'Angsuran bulanan', SEKALI_PANEN: 'Sekali lunas saat panen', FLEKSIBEL: 'Fleksibel' },
  jalur: { LANGSUNG: 'Langsung ke petani', KOLEKTIF_POKTAN: 'Kolektif via Poktan' },
  bentuk: { TUNAI: 'Tunai', TRANSFER: 'Transfer', SAPRODI: 'Non-tunai saprodi' },
  agunan: { TANPA: 'Tanpa agunan', SPPT: 'SPPT', KTP_KK: 'KTP + KK', BPKB: 'BPKB', LAINNYA: 'Lainnya' },
} as const;

const inputCls = 'w-full px-3 py-2 border border-slate-200 rounded-xl text-sm focus:ring-2 focus:ring-emerald-500 outline-none';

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

function printReceipt(title: string, rows: Array<[string, string]>, footer: string) {
  const w = window.open('', '_blank', 'width=420,height=640');
  if (!w) return;
  const body = rows.map(([k, v]) => `<tr><td>${k}</td><td style="text-align:right"><b>${v}</b></td></tr>`).join('');
  w.document.write(`<html><head><title>${title}</title><style>
    body{font-family:monospace;padding:16px;max-width:360px;margin:auto}
    h3{text-align:center;margin:4px 0}table{width:100%;font-size:12px;border-collapse:collapse}
    td{padding:3px 0;border-bottom:1px dashed #ccc}.c{text-align:center;font-size:11px}
  </style></head><body><h3>${title}</h3><table>${body}</table><p class="c">${footer}</p>
  <p class="c">Dicetak: ${new Date().toLocaleString('id-ID')}</p><script>window.print()</script></body></html>`);
  w.document.close();
}

// ============================================================
export default function GapoktanPage() {
  const { currentUser } = useAuth();
  const role = currentUser.role;
  const isAdmin = role === 'ADMIN_DINAS';
  const isGapoktan = role === 'GAPOKTAN';
  const isPoktan = role === 'POKTAN';
  const canKelola = isAdmin || isGapoktan;
  const canTransaksi = isAdmin || isGapoktan;
  const canAjukan = canTransaksi || isPoktan;
  const actor = currentUser.name;

  const [list, setList] = useState<Gapoktan[]>([]);
  const [poktanOptions, setPoktanOptions] = useState<any[]>([]);
  const [selectedId, setSelectedId] = useState<string>('');
  const [tab, setTab] = useState<'pinjaman' | 'aturan' | 'kas' | 'profil'>('pinjaman');
  const [loading, setLoading] = useState(true);
  const [profilModal, setProfilModal] = useState<null | Partial<Gapoktan> & { poktanIds?: string[] }>(null);

  const scopeDesa = isGapoktan ? (currentUser.wilayah || '').replace(/^desa\s+/i, '').trim() : '';

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const q = new URLSearchParams({ withOptions: '1' });
      if (isGapoktan) q.set('desa', scopeDesa || '__none__');
      const json = await api(`/api/gapoktan?${q}`);
      let data: Gapoktan[] = json.data;
      if (isPoktan && currentUser.poktanId) {
        data = data.filter((g) => g.poktan.some((p) => p.id === currentUser.poktanId));
      }
      setList(data);
      setPoktanOptions(json.poktanOptions || []);
      setSelectedId((prev) => (prev && data.some((g) => g.id === prev) ? prev : data[0]?.id || ''));
    } catch (e: any) {
      showError('Gagal memuat Gapoktan', e.message);
    } finally {
      setLoading(false);
    }
  }, [isGapoktan, isPoktan, scopeDesa, currentUser.poktanId]);

  useEffect(() => {
    load();
  }, [load]);

  const selected = list.find((g) => g.id === selectedId) || null;

  const totals = useMemo(
    () =>
      list.reduce(
        (acc, g) => ({
          saldo: acc.saldo + g.ringkasan.saldoKas,
          beredar: acc.beredar + g.ringkasan.danaBeredar,
          jasa: acc.jasa + g.ringkasan.pendapatanJasa,
          masalah: acc.masalah + g.ringkasan.pinjamanBermasalah,
        }),
        { saldo: 0, beredar: 0, jasa: 0, masalah: 0 }
      ),
    [list]
  );

  return (
    <div className="space-y-5 pb-24">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <div className="w-11 h-11 rounded-2xl bg-teal-700 text-white flex items-center justify-center">
            <Landmark size={22} />
          </div>
          <div>
            <h1 className="text-lg font-extrabold text-slate-900">Gapoktan & Dana PUAP</h1>
            <p className="text-xs text-slate-500">
              {isGapoktan ? `Desa ${scopeDesa || '-'}` : 'Kecamatan Lembeyan'} · aturan & pencairan PUAP per desa
            </p>
          </div>
        </div>
        <div className="flex gap-2">
          <button onClick={load} className="px-3 py-2 rounded-xl bg-slate-100 text-slate-700 text-xs font-bold flex items-center gap-1">
            <RefreshCw size={14} className={loading ? 'animate-spin' : ''} /> Muat ulang
          </button>
          {isAdmin && (
            <button
              onClick={() => setProfilModal({ kecamatan: 'Lembeyan', poktanIds: [] })}
              className="px-3 py-2 rounded-xl bg-emerald-600 text-white text-xs font-bold flex items-center gap-1"
            >
              <Plus size={14} /> Gapoktan baru
            </button>
          )}
        </div>
      </div>

      {isGapoktan && !scopeDesa && (
        <div className="p-4 rounded-2xl bg-amber-50 border border-amber-200 text-amber-800 text-sm">
          Akun Anda belum memiliki desa. Minta Admin mengisi kolom <b>Wilayah</b> akun Anda dengan nama desa.
        </div>
      )}

      {/* Ringkasan kecamatan */}
      {!isGapoktan && !isPoktan && list.length > 0 && (
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
          <Stat label="Total saldo kas PUAP" value={formatRupiah(totals.saldo)} tone="emerald" />
          <Stat label="Dana beredar di petani" value={formatRupiah(totals.beredar)} tone="sky" />
          <Stat label="Pendapatan jasa" value={formatRupiah(totals.jasa)} tone="teal" />
          <Stat label="Pinjaman bermasalah" value={String(totals.masalah)} tone="rose" />
        </div>
      )}

      {/* Daftar Gapoktan */}
      {list.length === 0 && !loading ? (
        <div className="p-8 text-center bg-white border border-dashed border-slate-300 rounded-3xl text-sm text-slate-500">
          Belum ada Gapoktan terdaftar{isAdmin ? '. Klik "Gapoktan baru" untuk menambahkan Gapoktan per desa.' : '.'}
        </div>
      ) : (
        <div className="flex gap-2 overflow-x-auto pb-1">
          {list.map((g) => (
            <button
              key={g.id}
              onClick={() => setSelectedId(g.id)}
              className={`min-w-[220px] text-left p-3 rounded-2xl border transition ${
                g.id === selectedId ? 'bg-teal-700 text-white border-teal-700' : 'bg-white border-slate-200 hover:border-teal-400'
              }`}
            >
              <div className="text-[11px] opacity-80">Desa {g.desa}</div>
              <div className="font-bold text-sm truncate">{g.nama}</div>
              <div className="text-xs mt-1">Saldo {formatRupiah(g.ringkasan.saldoKas)}</div>
              <div className="text-[11px] opacity-80">
                {g.poktan.length} Poktan · {g.ringkasan.pinjamanAktif} pinjaman aktif
                {g.ringkasan.pinjamanBermasalah > 0 ? ` · ${g.ringkasan.pinjamanBermasalah} bermasalah` : ''}
              </div>
            </button>
          ))}
        </div>
      )}

      {selected && (
        <div className="bg-white rounded-3xl border border-slate-200 overflow-hidden">
          <div className="p-4 border-b border-slate-100 grid grid-cols-2 md:grid-cols-4 gap-3">
            <Stat label="Saldo kas bergulir" value={formatRupiah(selected.ringkasan.saldoKas)} tone="emerald" small />
            <Stat label="Dana beredar" value={formatRupiah(selected.ringkasan.danaBeredar)} tone="sky" small />
            <Stat label="Pendapatan jasa" value={formatRupiah(selected.ringkasan.pendapatanJasa)} tone="teal" small />
            <Stat label="Pengajuan diproses" value={String(selected.ringkasan.pengajuanProses)} tone="amber" small />
          </div>
          {selected.aturanBelumDiatur && (
            <div className="mx-4 mt-4 p-3 rounded-xl bg-amber-50 border border-amber-200 text-amber-800 text-xs flex gap-2">
              <AlertTriangle size={16} /> Aturan PUAP desa ini belum disimpan. Pengajuan baru belum bisa dibuat sebelum aturan diatur.
            </div>
          )}
          <div className="flex gap-1 px-4 pt-4 overflow-x-auto">
            {[
              { id: 'pinjaman', label: 'Pengajuan & Pinjaman', icon: FileText },
              { id: 'aturan', label: 'Aturan PUAP Desa', icon: Settings2 },
              { id: 'kas', label: 'Buku Kas Bergulir', icon: Wallet },
              { id: 'profil', label: 'Profil & Poktan', icon: Users },
            ].map((t) => (
              <button
                key={t.id}
                onClick={() => setTab(t.id as any)}
                className={`px-3 py-2 rounded-xl text-xs font-bold flex items-center gap-1 whitespace-nowrap ${
                  tab === t.id ? 'bg-emerald-600 text-white' : 'bg-slate-100 text-slate-600'
                }`}
              >
                <t.icon size={14} /> {t.label}
              </button>
            ))}
          </div>
          <div className="p-4">
            {tab === 'pinjaman' && (
              <PinjamanTab
                gapoktan={selected}
                actor={actor}
                canAjukan={canAjukan}
                canTransaksi={canTransaksi}
                isPoktan={isPoktan}
                poktanScope={isPoktan ? currentUser.poktanId || '' : ''}
                onChanged={load}
              />
            )}
            {tab === 'aturan' && <AturanTab gapoktan={selected} canEdit={canKelola} actor={actor} onSaved={load} />}
            {tab === 'kas' && <KasTab gapoktan={selected} canEdit={canTransaksi} actor={actor} onChanged={load} />}
            {tab === 'profil' && (
              <ProfilTab
                gapoktan={selected}
                canEdit={canKelola}
                canDelete={isAdmin}
                onEdit={() => setProfilModal({ ...selected, poktanIds: selected.poktan.map((p) => p.id) })}
                onDeleted={load}
              />
            )}
          </div>
        </div>
      )}

      {profilModal && (
        <ProfilModal
          initial={profilModal}
          poktanOptions={poktanOptions}
          lockDesa={isGapoktan}
          actor={actor}
          onClose={() => setProfilModal(null)}
          onSaved={(id) => {
            setProfilModal(null);
            setSelectedId(id);
            load();
          }}
        />
      )}
    </div>
  );
}

function Stat({ label, value, tone, small }: { label: string; value: string; tone: string; small?: boolean }) {
  const tones: Record<string, string> = {
    emerald: 'text-emerald-700 bg-emerald-50',
    sky: 'text-sky-700 bg-sky-50',
    teal: 'text-teal-700 bg-teal-50',
    rose: 'text-rose-700 bg-rose-50',
    amber: 'text-amber-700 bg-amber-50',
  };
  return (
    <div className={`rounded-2xl p-3 ${tones[tone]}`}>
      <div className="text-[11px] font-semibold opacity-80">{label}</div>
      <div className={`${small ? 'text-sm' : 'text-base'} font-extrabold`}>{value}</div>
    </div>
  );
}

// ============================================================
// Tab Pengajuan & Pinjaman
// ============================================================
function PinjamanTab({
  gapoktan,
  actor,
  canAjukan,
  canTransaksi,
  isPoktan,
  poktanScope,
  onChanged,
}: {
  gapoktan: Gapoktan;
  actor: string;
  canAjukan: boolean;
  canTransaksi: boolean;
  isPoktan: boolean;
  poktanScope: string;
  onChanged: () => void;
}) {
  const [rows, setRows] = useState<any[]>([]);
  const [status, setStatus] = useState('SEMUA');
  const [formOpen, setFormOpen] = useState(false);
  const [detail, setDetail] = useState<any | null>(null);

  const load = useCallback(async () => {
    try {
      const q = new URLSearchParams({ gapoktanId: gapoktan.id, status });
      if (poktanScope) q.set('poktanId', poktanScope);
      const json = await api(`/api/gapoktan/puap?${q}`);
      setRows(json.data);
    } catch (e: any) {
      showError('Gagal memuat pinjaman', e.message);
    }
  }, [gapoktan.id, status, poktanScope]);

  useEffect(() => {
    load();
  }, [load]);

  const openDetail = async (id: string) => {
    try {
      const json = await api(`/api/gapoktan/puap?id=${id}`);
      setDetail(json.data);
    } catch (e: any) {
      showError('Gagal memuat detail', e.message);
    }
  };

  const refresh = async (id?: string) => {
    await load();
    onChanged();
    if (id) openDetail(id);
  };

  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <select value={status} onChange={(e) => setStatus(e.target.value)} className={`${inputCls} max-w-[220px]`}>
          {['SEMUA', 'DIAJUKAN', 'DIREKOMENDASI', 'DISETUJUI', 'DICAIRKAN_SEBAGIAN', 'DICAIRKAN', 'MENUNGGAK', 'MACET', 'LUNAS', 'DITOLAK'].map(
            (s) => (
              <option key={s} value={s}>
                {s.replace('_', ' ')}
              </option>
            )
          )}
        </select>
        {canAjukan && !gapoktan.aturanBelumDiatur && (
          <button onClick={() => setFormOpen(true)} className="px-3 py-2 rounded-xl bg-emerald-600 text-white text-xs font-bold flex items-center gap-1">
            <Plus size={14} /> Ajukan pinjaman PUAP
          </button>
        )}
      </div>

      <div className="overflow-x-auto">
        <table className="w-full text-xs">
          <thead className="text-slate-500 text-left">
            <tr>
              <th className="p-2">No. berkas</th>
              <th className="p-2">Penerima</th>
              <th className="p-2">Jalur</th>
              <th className="p-2 text-right">Disetujui</th>
              <th className="p-2 text-right">Sisa kewajiban</th>
              <th className="p-2">Jatuh tempo</th>
              <th className="p-2">Status</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.id} onClick={() => openDetail(r.id)} className="border-t border-slate-100 hover:bg-slate-50 cursor-pointer">
                <td className="p-2 font-mono">{r.noBerkas}</td>
                <td className="p-2">
                  <div className="font-semibold text-slate-800">{r.petaniNama}</div>
                  <div className="text-slate-500">{r.poktanNama}</div>
                </td>
                <td className="p-2">{LABEL.jalur[r.jalur as keyof typeof LABEL.jalur] || r.jalur}</td>
                <td className="p-2 text-right">{formatRupiah(r.nominalDisetujui || r.nominalDiajukan)}</td>
                <td className="p-2 text-right">{r.totalKewajiban ? formatRupiah(r.sisaKewajiban) : '-'}</td>
                <td className="p-2">{r.jatuhTempo || '-'}</td>
                <td className="p-2">
                  <span className={`px-2 py-0.5 rounded-full font-bold ${STATUS_STYLE[r.status] || ''}`}>{r.status.replace('_', ' ')}</span>
                </td>
              </tr>
            ))}
            {rows.length === 0 && (
              <tr>
                <td colSpan={7} className="p-6 text-center text-slate-400">
                  Belum ada data pinjaman PUAP.
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>

      {formOpen && (
        <PengajuanModal
          gapoktan={gapoktan}
          actor={actor}
          poktanScope={poktanScope}
          onClose={() => setFormOpen(false)}
          onSaved={() => {
            setFormOpen(false);
            refresh();
          }}
        />
      )}
      {detail && (
        <DetailModal
          data={detail}
          gapoktan={gapoktan}
          actor={actor}
          canTransaksi={canTransaksi}
          canRekomendasi={canTransaksi || isPoktan}
          onClose={() => setDetail(null)}
          onChanged={(id) => refresh(id)}
          onDeleted={() => {
            setDetail(null);
            refresh();
          }}
        />
      )}
    </div>
  );
}

function PengajuanModal({
  gapoktan,
  actor,
  poktanScope,
  onClose,
  onSaved,
}: {
  gapoktan: Gapoktan;
  actor: string;
  poktanScope: string;
  onClose: () => void;
  onSaved: () => void;
}) {
  const aturan = gapoktan.aturan;
  const poktanList = poktanScope ? gapoktan.poktan.filter((p) => p.id === poktanScope) : gapoktan.poktan;
  const [jalur, setJalur] = useState<string>(aturan.jalurPencairan[0]);
  const [poktanId, setPoktanId] = useState(poktanList[0]?.id || '');
  const [petaniList, setPetaniList] = useState<any[]>([]);
  const [petaniId, setPetaniId] = useState('');
  const [nominal, setNominal] = useState<number>(aturan.plafonMin || 0);
  const [tenor, setTenor] = useState<number>(aturan.tenorDefault);
  const [tujuan, setTujuan] = useState('');
  const [agunan, setAgunan] = useState('');
  const [fotoKtp, setFotoKtp] = useState('');
  const [sim, setSim] = useState<any>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!poktanId) return;
    api(`/api/petani?poktanId=${poktanId}`)
      .then((j) => setPetaniList(j.data || []))
      .catch(() => setPetaniList([]));
  }, [poktanId]);

  useEffect(() => {
    if (!(nominal > 0)) return setSim(null);
    const t = setTimeout(() => {
      api(`/api/gapoktan/aturan?gapoktanId=${gapoktan.id}&nominal=${nominal}&tenor=${tenor}`)
        .then((j) => setSim(j.data.simulasi))
        .catch(() => setSim(null));
    }, 300);
    return () => clearTimeout(t);
  }, [nominal, tenor, gapoktan.id]);

  const submit = async () => {
    setSaving(true);
    try {
      await api('/api/gapoktan/puap', 'POST', {
        gapoktanId: gapoktan.id,
        jalur,
        poktanId,
        petaniId,
        nominal,
        tenorBulan: tenor,
        tujuan,
        agunan,
        fotoKtp,
        oleh: actor,
      });
      showSuccess('Pengajuan tersimpan', 'Pengajuan PUAP berhasil dikirim.');
      onSaved();
    } catch (e: any) {
      showError('Gagal mengajukan', e.message);
    } finally {
      setSaving(false);
    }
  };

  return (
    <Modal title={`Ajukan Pinjaman PUAP · ${gapoktan.nama}`} onClose={onClose}>
      <div className="space-y-3 text-sm">
        <Field label="Jalur pencairan">
          <select value={jalur} onChange={(e) => setJalur(e.target.value)} className={inputCls}>
            {aturan.jalurPencairan.map((j: string) => (
              <option key={j} value={j}>
                {LABEL.jalur[j as keyof typeof LABEL.jalur]}
              </option>
            ))}
          </select>
        </Field>
        <Field label="Poktan">
          <select value={poktanId} onChange={(e) => setPoktanId(e.target.value)} className={inputCls}>
            {poktanList.map((p) => (
              <option key={p.id} value={p.id}>
                {p.nama} (Ketua: {p.ketua})
              </option>
            ))}
          </select>
        </Field>
        {jalur === 'LANGSUNG' && (
          <Field label="Petani penerima">
            <select value={petaniId} onChange={(e) => setPetaniId(e.target.value)} className={inputCls}>
              <option value="">— Pilih petani —</option>
              {petaniList.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.nama} · {p.nik}
                </option>
              ))}
            </select>
          </Field>
        )}
        <div className="grid grid-cols-2 gap-3">
          <Field label={`Nominal (plafon ${formatRupiah(aturan.plafonMin)} – ${formatRupiah(aturan.plafonMaks)})`}>
            <input type="number" value={nominal} onChange={(e) => setNominal(Number(e.target.value))} className={inputCls} />
          </Field>
          <Field label={`Tenor (bulan, maks ${aturan.tenorMaks})`}>
            <input type="number" min={1} max={aturan.tenorMaks} value={tenor} onChange={(e) => setTenor(Number(e.target.value))} className={inputCls} />
          </Field>
        </div>
        <Field label="Tujuan usaha tani">
          <input value={tujuan} onChange={(e) => setTujuan(e.target.value)} placeholder="Contoh: modal olah tanah & benih MT 1" className={inputCls} />
        </Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label={`Agunan (aturan: ${LABEL.agunan[aturan.agunan as keyof typeof LABEL.agunan]})`}>
            <input value={agunan} onChange={(e) => setAgunan(e.target.value)} placeholder="Keterangan agunan" className={inputCls} />
          </Field>
          <Field label="Foto KTP (opsional)">
            <input type="file" accept="image/*" onChange={async (e) => e.target.files?.[0] && setFotoKtp(await compressImage(e.target.files[0]))} className="text-xs" />
          </Field>
        </div>
        {sim && (
          <div className="p-3 rounded-2xl bg-emerald-50 border border-emerald-200 text-xs space-y-1">
            <div className="font-bold text-emerald-800 flex items-center gap-1">
              <Calculator size={14} /> Simulasi sesuai aturan Desa {gapoktan.desa}
            </div>
            <div>
              Jasa/bagi hasil: <b>{formatRupiah(sim.jasa)}</b> · Biaya admin: <b>{formatRupiah(sim.biayaAdmin)}</b>
            </div>
            <div>
              Total kewajiban: <b>{formatRupiah(sim.totalKewajiban)}</b> · {LABEL.pola[aturan.polaAngsuran as keyof typeof LABEL.pola]}
            </div>
            <div className="text-slate-600">
              {sim.jadwal.length > 1
                ? `${sim.jadwal.length}× angsuran ± ${formatRupiah(sim.jadwal[0].nominal)}`
                : `Dibayar sekali ± ${sim.tenorBulan} bulan setelah pencairan`}
            </div>
          </div>
        )}
        <button disabled={saving} onClick={submit} className="w-full py-2.5 rounded-xl bg-emerald-600 text-white font-bold disabled:opacity-50">
          {saving ? 'Menyimpan…' : 'Kirim pengajuan'}
        </button>
      </div>
    </Modal>
  );
}

function DetailModal({
  data,
  gapoktan,
  actor,
  canTransaksi,
  canRekomendasi,
  onClose,
  onChanged,
  onDeleted,
}: {
  data: any;
  gapoktan: Gapoktan;
  actor: string;
  canTransaksi: boolean;
  canRekomendasi: boolean;
  onClose: () => void;
  onChanged: (id: string) => void;
  onDeleted: () => void;
}) {
  const aturan = data.aturan || gapoktan.aturan;
  const sisaCair = data.nominalDisetujui - data.totalDicairkan;
  const [cair, setCair] = useState({ nominal: sisaCair, metode: aturan.bentukPencairan[0], rincianSaprodi: '', fotoSerah: '', catatan: '' });
  const [bayar, setBayar] = useState({ nominal: 0, denda: 0, metode: 'TUNAI', catatan: '' });
  const [busy, setBusy] = useState(false);

  const run = async (fn: () => Promise<any>, ok: string) => {
    setBusy(true);
    try {
      const res = await fn();
      showSuccess(ok);
      return res;
    } catch (e: any) {
      showError('Gagal', e.message);
    } finally {
      setBusy(false);
    }
  };

  const aksi = async (body: any, ok: string) => {
    const res = await run(() => api('/api/gapoktan/puap', 'PATCH', { id: data.id, oleh: actor, ...body }), ok);
    if (res) onChanged(data.id);
  };

  const setujui = async () => {
    const n = await showPrompt({ title: 'Nominal disetujui', inputValue: String(data.nominalDiajukan), confirmButtonText: 'Setujui' });
    if (n === null) return;
    aksi({ aksi: 'SETUJUI', nominalDisetujui: Number(n) || data.nominalDiajukan, tenorBulan: data.tenorBulan }, 'Pinjaman disetujui');
  };

  const tolak = async () => {
    const alasan = await showPrompt({ title: 'Alasan penolakan', confirmButtonText: 'Tolak' });
    if (alasan === null) return;
    aksi({ aksi: 'TOLAK', catatan: alasan }, 'Pengajuan ditolak');
  };

  const cetakCair = (c: any) =>
    printReceipt(
      `KUITANSI PENCAIRAN PUAP`,
      [
        ['Gapoktan', `${gapoktan.nama} (${gapoktan.desa})`],
        ['No. berkas', data.noBerkas],
        ['Penerima', data.petaniNama],
        ['Termin', String(c.termin_ke)],
        ['Bentuk', `${c.metode}${c.rincian_saprodi ? ' – ' + c.rincian_saprodi : ''}`],
        ['Nominal', formatRupiah(c.nominal)],
        ['Biaya admin', formatRupiah(c.biaya_admin)],
        ['Tanggal', c.tanggal],
        ['Petugas', c.petugas],
      ],
      'Penerima, ____________     Bendahara, ____________'
    );

  const cetakAngsuran = (a: any) =>
    printReceipt(
      `KUITANSI ANGSURAN PUAP`,
      [
        ['No. kuitansi', a.no_kuitansi],
        ['Gapoktan', `${gapoktan.nama} (${gapoktan.desa})`],
        ['No. berkas', data.noBerkas],
        ['Penyetor', data.petaniNama],
        ['Pokok', formatRupiah(a.pokok)],
        ['Jasa/bagi hasil', formatRupiah(a.jasa)],
        ['Denda', formatRupiah(a.denda)],
        ['Total', formatRupiah(a.total)],
        ['Tanggal', a.tanggal],
        ['Penerima', a.penerima],
      ],
      'Terima kasih. Simpan kuitansi ini sebagai bukti setoran.'
    );

  const isActiveLoan = ['DICAIRKAN', 'DICAIRKAN_SEBAGIAN', 'MENUNGGAK', 'MACET'].includes(data.status);

  return (
    <Modal title={`${data.noBerkas} · ${data.petaniNama}`} onClose={onClose} wide>
      <div className="space-y-4 text-xs">
        <div className="flex flex-wrap gap-2 items-center">
          <span className={`px-2 py-0.5 rounded-full font-bold ${STATUS_STYLE[data.status]}`}>{data.status.replace('_', ' ')}</span>
          <span className="text-slate-500">{data.poktanNama}</span>
          <span className="text-slate-500">· {LABEL.jalur[data.jalur as keyof typeof LABEL.jalur]}</span>
        </div>
        <div className="grid grid-cols-2 md:grid-cols-4 gap-2">
          <Info k="Diajukan" v={formatRupiah(data.nominalDiajukan)} />
          <Info k="Disetujui" v={data.nominalDisetujui ? formatRupiah(data.nominalDisetujui) : '-'} />
          <Info k="Dicairkan" v={formatRupiah(data.totalDicairkan)} />
          <Info k="Total kewajiban" v={data.totalKewajiban ? formatRupiah(data.totalKewajiban) : '-'} />
          <Info k="Sudah dibayar" v={formatRupiah(data.totalDibayar)} />
          <Info k="Sisa kewajiban" v={formatRupiah(data.sisaKewajiban)} />
          <Info k="Tenor" v={`${data.tenorBulan} bulan`} />
          <Info k="Jatuh tempo" v={data.jatuhTempo || '-'} />
        </div>
        {data.tujuan && <p className="text-slate-600">Tujuan: {data.tujuan}</p>}
        {data.aturan && (
          <p className="text-slate-500">
            Aturan terkunci: {LABEL.skema[aturan.skema as keyof typeof LABEL.skema]}, {aturan.tarifPersen}
            {LABEL.basis[aturan.basisTarif as keyof typeof LABEL.basis]}, {LABEL.pola[aturan.polaAngsuran as keyof typeof LABEL.pola]}
          </p>
        )}

        {/* Aksi alur kerja */}
        <div className="flex flex-wrap gap-2">
          {data.status === 'DIAJUKAN' && canRekomendasi && (
            <button disabled={busy} onClick={() => aksi({ aksi: 'REKOMENDASI' }, 'Direkomendasikan')} className="px-3 py-2 rounded-xl bg-sky-600 text-white font-bold">
              Rekomendasi Ketua Poktan
            </button>
          )}
          {['DIAJUKAN', 'DIREKOMENDASI'].includes(data.status) && canTransaksi && (
            <button disabled={busy} onClick={setujui} className="px-3 py-2 rounded-xl bg-teal-700 text-white font-bold flex items-center gap-1">
              <CheckCircle2 size={14} /> Setujui Gapoktan
            </button>
          )}
          {['DIAJUKAN', 'DIREKOMENDASI', 'DISETUJUI'].includes(data.status) && canTransaksi && (
            <button disabled={busy} onClick={tolak} className="px-3 py-2 rounded-xl bg-rose-600 text-white font-bold flex items-center gap-1">
              <XCircle size={14} /> Tolak
            </button>
          )}
          {isActiveLoan && canTransaksi && (
            <>
              {data.status !== 'MENUNGGAK' && (
                <button onClick={() => aksi({ aksi: 'TANDAI', status: 'MENUNGGAK' }, 'Ditandai menunggak')} className="px-3 py-2 rounded-xl bg-orange-100 text-orange-800 font-bold">
                  Tandai menunggak
                </button>
              )}
              {data.status !== 'MACET' && (
                <button onClick={() => aksi({ aksi: 'TANDAI', status: 'MACET' }, 'Ditandai macet')} className="px-3 py-2 rounded-xl bg-rose-100 text-rose-800 font-bold">
                  Tandai macet
                </button>
              )}
              {['MENUNGGAK', 'MACET'].includes(data.status) && (
                <button onClick={() => aksi({ aksi: 'TANDAI', status: 'NORMAL' }, 'Status dinormalkan')} className="px-3 py-2 rounded-xl bg-slate-100 text-slate-700 font-bold">
                  Kembalikan normal
                </button>
              )}
            </>
          )}
          {data.totalDicairkan === 0 && canTransaksi && (
            <button
              onClick={async () => {
                if (!(await showConfirm({ title: 'Hapus pengajuan ini?', icon: 'warning' }))) return;
                const r = await run(() => api(`/api/gapoktan/puap?id=${data.id}`, 'DELETE'), 'Pengajuan dihapus');
                if (r) onDeleted();
              }}
              className="px-3 py-2 rounded-xl bg-slate-100 text-rose-600 font-bold flex items-center gap-1"
            >
              <Trash2 size={14} /> Hapus
            </button>
          )}
        </div>

        {/* Pencairan */}
        {['DISETUJUI', 'DICAIRKAN_SEBAGIAN'].includes(data.status) && canTransaksi && (
          <div className="p-3 rounded-2xl border border-emerald-200 bg-emerald-50 space-y-2">
            <div className="font-bold text-emerald-800 flex items-center gap-1">
              <Banknote size={14} /> Pencairan termin ke-{data.pencairan.length + 1}
              {aturan.izinkanTermin ? ` (maks ${aturan.maksTermin} termin)` : ' (sekali cair penuh)'}
            </div>
            <div className="grid grid-cols-2 gap-2">
              <input
                type="number"
                value={cair.nominal}
                disabled={!aturan.izinkanTermin}
                onChange={(e) => setCair({ ...cair, nominal: Number(e.target.value) })}
                className={inputCls}
              />
              <select value={cair.metode} onChange={(e) => setCair({ ...cair, metode: e.target.value })} className={inputCls}>
                {aturan.bentukPencairan.map((b: string) => (
                  <option key={b} value={b}>
                    {LABEL.bentuk[b as keyof typeof LABEL.bentuk]}
                  </option>
                ))}
              </select>
            </div>
            {cair.metode === 'SAPRODI' && (
              <input
                value={cair.rincianSaprodi}
                onChange={(e) => setCair({ ...cair, rincianSaprodi: e.target.value })}
                placeholder="Rincian barang: mis. Benih Inpari 32 25 kg, Pupuk NPK non-subsidi 2 sak"
                className={inputCls}
              />
            )}
            <div className="flex items-center gap-2">
              <span>Foto serah terima{aturan.wajibFotoSerahTerima ? ' (wajib)' : ''}:</span>
              <input type="file" accept="image/*" onChange={async (e) => e.target.files?.[0] && setCair({ ...cair, fotoSerah: await compressImage(e.target.files[0]) })} />
            </div>
            <button
              disabled={busy}
              onClick={() => aksi({ aksi: 'CAIRKAN', ...cair }, 'Dana berhasil dicairkan')}
              className="px-3 py-2 rounded-xl bg-emerald-600 text-white font-bold"
            >
              Cairkan {formatRupiah(cair.nominal)}
            </button>
          </div>
        )}

        {/* Angsuran */}
        {isActiveLoan && canTransaksi && data.sisaKewajiban > 0 && (
          <div className="p-3 rounded-2xl border border-sky-200 bg-sky-50 space-y-2">
            <div className="font-bold text-sky-800">Catat angsuran / pelunasan</div>
            <div className="grid grid-cols-3 gap-2">
              <input type="number" placeholder="Setoran" value={bayar.nominal || ''} onChange={(e) => setBayar({ ...bayar, nominal: Number(e.target.value) })} className={inputCls} />
              <input
                type="number"
                placeholder={`Denda (${aturan.dendaPersenPerBulan}%/bln)`}
                value={bayar.denda || ''}
                onChange={(e) => setBayar({ ...bayar, denda: Number(e.target.value) })}
                className={inputCls}
              />
              <select value={bayar.metode} onChange={(e) => setBayar({ ...bayar, metode: e.target.value })} className={inputCls}>
                <option value="TUNAI">Tunai</option>
                <option value="TRANSFER">Transfer</option>
                <option value="GABAH">Natura (gabah)</option>
              </select>
            </div>
            <div className="flex gap-2">
              <button onClick={() => setBayar({ ...bayar, nominal: data.sisaKewajiban })} className="px-3 py-2 rounded-xl bg-white border text-sky-700 font-bold">
                Lunasi {formatRupiah(data.sisaKewajiban)}
              </button>
              <button
                disabled={busy}
                onClick={async () => {
                  const r = await run(
                    () => api('/api/gapoktan/puap/angsuran', 'POST', { pinjamanId: data.id, ...bayar, penerima: actor }),
                    'Angsuran tercatat'
                  );
                  if (r) {
                    setBayar({ nominal: 0, denda: 0, metode: 'TUNAI', catatan: '' });
                    onChanged(data.id);
                  }
                }}
                className="px-3 py-2 rounded-xl bg-sky-600 text-white font-bold"
              >
                Simpan setoran
              </button>
            </div>
          </div>
        )}

        {data.jadwal?.length > 0 && (
          <Section title="Jadwal kewajiban">
            {data.jadwal.map((j: any) => (
              <div key={j.ke} className="flex justify-between py-1 border-b border-dashed border-slate-200">
                <span>
                  Ke-{j.ke} · {j.jatuhTempo}
                </span>
                <b>{formatRupiah(j.nominal)}</b>
              </div>
            ))}
          </Section>
        )}

        {data.pencairan?.length > 0 && (
          <Section title="Riwayat pencairan">
            {data.pencairan.map((c: any) => (
              <div key={c.id} className="flex justify-between items-center py-1 border-b border-dashed border-slate-200">
                <span>
                  Termin {c.termin_ke} · {c.tanggal} · {c.metode}
                  {c.rincian_saprodi ? ` (${c.rincian_saprodi})` : ''}
                </span>
                <span className="flex items-center gap-2">
                  <b>{formatRupiah(c.nominal)}</b>
                  <button onClick={() => cetakCair(c)} className="text-slate-500 hover:text-emerald-700">
                    <Printer size={14} />
                  </button>
                </span>
              </div>
            ))}
          </Section>
        )}

        {data.angsuran?.length > 0 && (
          <Section title="Riwayat angsuran">
            {data.angsuran.map((a: any) => (
              <div key={a.id} className="flex justify-between items-center py-1 border-b border-dashed border-slate-200">
                <span>
                  {a.no_kuitansi} · {a.tanggal} · pokok {formatRupiah(a.pokok)} + jasa {formatRupiah(a.jasa)}
                  {a.denda ? ` + denda ${formatRupiah(a.denda)}` : ''}
                </span>
                <span className="flex items-center gap-2">
                  <b>{formatRupiah(a.total)}</b>
                  <button onClick={() => cetakAngsuran(a)} className="text-slate-500 hover:text-emerald-700">
                    <Printer size={14} />
                  </button>
                  {canTransaksi && (
                    <button
                      onClick={async () => {
                        if (!(await showConfirm({ title: `Batalkan ${a.no_kuitansi}?`, text: 'Kas akan dikoreksi otomatis.', icon: 'warning' }))) return;
                        const r = await run(() => api(`/api/gapoktan/puap/angsuran?id=${a.id}`, 'DELETE'), 'Angsuran dibatalkan');
                        if (r) onChanged(data.id);
                      }}
                      className="text-rose-500"
                    >
                      <Trash2 size={14} />
                    </button>
                  )}
                </span>
              </div>
            ))}
          </Section>
        )}

        {data.riwayat?.length > 0 && (
          <Section title="Riwayat proses">
            {data.riwayat.map((r: any, i: number) => (
              <div key={i} className="py-1 text-slate-600">
                {new Date(r.waktu).toLocaleString('id-ID')} — <b>{r.aksi.replace(/_/g, ' ')}</b>
                {r.oleh ? ` oleh ${r.oleh}` : ''}
                {r.catatan ? ` · ${r.catatan}` : ''}
              </div>
            ))}
          </Section>
        )}
      </div>
    </Modal>
  );
}

// ============================================================
// Tab Aturan PUAP
// ============================================================
function AturanTab({ gapoktan, canEdit, actor, onSaved }: { gapoktan: Gapoktan; canEdit: boolean; actor: string; onSaved: () => void }) {
  const [a, setA] = useState<Aturan>(gapoktan.aturan);
  const [preset, setPreset] = useState<any[]>([]);
  const [riwayat, setRiwayat] = useState<any[]>([]);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    setA(gapoktan.aturan);
    api(`/api/gapoktan/aturan?gapoktanId=${gapoktan.id}`)
      .then((j) => {
        setPreset(j.data.preset || []);
        setRiwayat(j.data.riwayat || []);
      })
      .catch(() => {});
  }, [gapoktan.id, gapoktan.aturan]);

  const set = (k: string, v: any) => setA((prev: Aturan) => ({ ...prev, [k]: v }));
  const toggle = (k: string, v: string) =>
    setA((prev: Aturan) => ({ ...prev, [k]: prev[k].includes(v) ? prev[k].filter((x: string) => x !== v) : [...prev[k], v] }));
  const shuTotal = a.shu.modalBergulir + a.shu.pengelola + a.shu.kasPoktan + a.shu.sosial;

  const save = async () => {
    setSaving(true);
    try {
      await api('/api/gapoktan/aturan', 'PUT', { gapoktanId: gapoktan.id, aturan: a, updatedBy: actor });
      showSuccess('Aturan PUAP disimpan', `Berlaku untuk pengajuan baru di Desa ${gapoktan.desa}. Pinjaman lama tetap memakai aturan lama.`);
      onSaved();
    } catch (e: any) {
      showError('Gagal menyimpan', e.message);
    } finally {
      setSaving(false);
    }
  };

  const dis = !canEdit;
  const numInput = (k: string, label: string, step = 1) => (
    <Field label={label}>
      <input type="number" step={step} disabled={dis} value={a[k]} onChange={(e) => set(k, Number(e.target.value))} className={inputCls} />
    </Field>
  );

  return (
    <div className="space-y-4 text-sm">
      <div className="text-xs text-slate-500">
        Versi aturan: {gapoktan.aturanVersi || 'belum disimpan'}. Perubahan hanya berlaku untuk pinjaman yang disetujui setelah disimpan.
      </div>
      {canEdit && preset.length > 0 && (
        <div className="flex flex-wrap gap-2">
          {preset.map((p) => (
            <button key={p.id} onClick={() => setA((prev: Aturan) => ({ ...prev, ...p.aturan }))} className="px-3 py-1.5 rounded-xl bg-teal-50 text-teal-800 text-xs font-semibold border border-teal-200">
              Template: {p.label}
            </button>
          ))}
        </div>
      )}

      <Section title="1. Skema & tarif">
        <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
          <Field label="Skema akad">
            <select disabled={dis} value={a.skema} onChange={(e) => set('skema', e.target.value)} className={inputCls}>
              {Object.entries(LABEL.skema).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </Field>
          {numInput('tarifPersen', a.skema === 'BAGI_HASIL' ? 'Estimasi margin bagi hasil (%)' : 'Tarif jasa (%)', 0.1)}
          <Field label="Basis tarif">
            <select disabled={dis} value={a.basisTarif} onChange={(e) => set('basisTarif', e.target.value)} className={inputCls}>
              {Object.entries(LABEL.basis).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </Field>
          {a.basisTarif === 'PER_MUSIM' && numInput('bulanPerMusim', 'Lama 1 musim (bulan)')}
          {a.skema === 'BAGI_HASIL' && numInput('nisbahPetani', 'Nisbah untuk petani (%)')}
          {numInput('biayaAdminPersen', 'Biaya administrasi (%)', 0.1)}
          {numInput('dendaPersenPerBulan', 'Denda keterlambatan (%/bulan)', 0.1)}
          {numInput('simpananPokok', 'Simpanan pokok (Rp)')}
          {numInput('simpananWajib', 'Simpanan wajib (Rp)')}
        </div>
      </Section>

      <Section title="2. Plafon pinjaman">
        <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
          {numInput('plafonMin', 'Minimum per pengajuan (Rp)')}
          {numInput('plafonMaks', 'Maksimum per pengajuan (Rp)')}
          {numInput('plafonPerHa', 'Plafon per hektar lahan (Rp, 0 = tidak dipakai)')}
        </div>
      </Section>

      <Section title="3. Mekanisme pencairan">
        <div className="space-y-2">
          <div className="flex flex-wrap gap-3">
            {Object.entries(LABEL.jalur).map(([k, v]) => (
              <label key={k} className="flex items-center gap-1">
                <input type="checkbox" disabled={dis} checked={a.jalurPencairan.includes(k)} onChange={() => toggle('jalurPencairan', k)} /> {v}
              </label>
            ))}
          </div>
          <div className="flex flex-wrap gap-3">
            {Object.entries(LABEL.bentuk).map(([k, v]) => (
              <label key={k} className="flex items-center gap-1">
                <input type="checkbox" disabled={dis} checked={a.bentukPencairan.includes(k)} onChange={() => toggle('bentukPencairan', k)} /> {v}
              </label>
            ))}
          </div>
          <div className="flex flex-wrap items-center gap-3">
            <label className="flex items-center gap-1">
              <input type="checkbox" disabled={dis} checked={a.izinkanTermin} onChange={(e) => set('izinkanTermin', e.target.checked)} /> Izinkan pencairan bertahap (termin)
            </label>
            {a.izinkanTermin && (
              <span className="flex items-center gap-1">
                maks
                <input type="number" min={1} max={6} disabled={dis} value={a.maksTermin} onChange={(e) => set('maksTermin', Number(e.target.value))} className={`${inputCls} w-20`} />
                termin
              </span>
            )}
          </div>
        </div>
      </Section>

      <Section title="4. Pola angsuran & tenor">
        <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
          <Field label="Pola angsuran">
            <select disabled={dis} value={a.polaAngsuran} onChange={(e) => set('polaAngsuran', e.target.value)} className={inputCls}>
              {Object.entries(LABEL.pola).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </Field>
          {numInput('tenorDefault', 'Tenor default (bulan)')}
          {numInput('tenorMaks', 'Tenor maksimum (bulan)')}
        </div>
      </Section>

      <Section title="5. Syarat & persetujuan">
        <div className="grid grid-cols-1 md:grid-cols-3 gap-3 items-end">
          <Field label="Agunan">
            <select disabled={dis} value={a.agunan} onChange={(e) => set('agunan', e.target.value)} className={inputCls}>
              {Object.entries(LABEL.agunan).map(([k, v]) => (
                <option key={k} value={k}>
                  {v}
                </option>
              ))}
            </select>
          </Field>
          <label className="flex items-center gap-1">
            <input type="checkbox" disabled={dis} checked={a.wajibRekomendasiPoktan} onChange={(e) => set('wajibRekomendasiPoktan', e.target.checked)} /> Wajib rekomendasi Ketua Poktan
          </label>
          <label className="flex items-center gap-1">
            <input type="checkbox" disabled={dis} checked={a.wajibFotoSerahTerima} onChange={(e) => set('wajibFotoSerahTerima', e.target.checked)} /> Wajib foto serah terima
          </label>
        </div>
      </Section>

      <Section title={`6. Pembagian SHU / jasa PUAP (total ${shuTotal}%)`}>
        <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
          {[
            ['modalBergulir', 'Pemupukan modal bergulir'],
            ['pengelola', 'Honor pengelola LKM-A'],
            ['kasPoktan', 'Kas Poktan'],
            ['sosial', 'Dana sosial desa'],
          ].map(([k, l]) => (
            <Field key={k} label={`${l} (%)`}>
              <input type="number" disabled={dis} value={a.shu[k]} onChange={(e) => set('shu', { ...a.shu, [k]: Number(e.target.value) })} className={inputCls} />
            </Field>
          ))}
        </div>
        {shuTotal !== 100 && <p className="text-rose-600 text-xs mt-1">Total pembagian SHU harus 100%.</p>}
      </Section>

      <Field label="Catatan / ketentuan AD-ART desa">
        <textarea disabled={dis} rows={3} value={a.catatan} onChange={(e) => set('catatan', e.target.value)} className={inputCls} />
      </Field>

      {canEdit && (
        <button disabled={saving} onClick={save} className="px-4 py-2.5 rounded-xl bg-emerald-600 text-white font-bold flex items-center gap-1 disabled:opacity-50">
          <Save size={16} /> {saving ? 'Menyimpan…' : 'Simpan aturan PUAP desa'}
        </button>
      )}

      {riwayat.length > 0 && (
        <Section title="Riwayat perubahan aturan">
          {riwayat.map((r) => (
            <div key={r.id} className="text-xs text-slate-600 py-0.5">
              Versi {r.versi} · {new Date(r.created_at).toLocaleString('id-ID')} {r.updated_by ? `· ${r.updated_by}` : ''}
            </div>
          ))}
        </Section>
      )}
    </div>
  );
}

// ============================================================
// Tab Buku Kas
// ============================================================
function KasTab({ gapoktan, canEdit, actor, onChanged }: { gapoktan: Gapoktan; canEdit: boolean; actor: string; onChanged: () => void }) {
  const [rows, setRows] = useState<any[]>([]);
  const [saldo, setSaldo] = useState(0);
  const [form, setForm] = useState({ jenis: 'KELUAR', kategori: 'OPERASIONAL', nominal: 0, keterangan: '' });

  const load = useCallback(async () => {
    try {
      const j = await api(`/api/gapoktan/kas?gapoktanId=${gapoktan.id}`);
      setRows(j.data);
      setSaldo(j.saldo);
    } catch (e: any) {
      showError('Gagal memuat kas', e.message);
    }
  }, [gapoktan.id]);

  useEffect(() => {
    load();
  }, [load]);

  const add = async () => {
    try {
      await api('/api/gapoktan/kas', 'POST', { gapoktanId: gapoktan.id, ...form, petugas: actor });
      setForm({ ...form, nominal: 0, keterangan: '' });
      load();
      onChanged();
    } catch (e: any) {
      showError('Gagal mencatat kas', e.message);
    }
  };

  return (
    <div className="space-y-3 text-xs">
      <div className="text-sm">
        Saldo kas dana bergulir: <b className="text-emerald-700">{formatRupiah(saldo)}</b>
      </div>
      {canEdit && (
        <div className="grid grid-cols-2 md:grid-cols-5 gap-2 p-3 rounded-2xl bg-slate-50">
          <select value={form.jenis} onChange={(e) => setForm({ ...form, jenis: e.target.value })} className={inputCls}>
            <option value="MASUK">Masuk</option>
            <option value="KELUAR">Keluar</option>
          </select>
          <select value={form.kategori} onChange={(e) => setForm({ ...form, kategori: e.target.value })} className={inputCls}>
            <option value="OPERASIONAL">Operasional LKM-A</option>
            <option value="SHU">Pembagian SHU</option>
            <option value="MODAL_TAMBAHAN">Modal tambahan</option>
            <option value="SIMPANAN">Simpanan anggota</option>
            <option value="LAINNYA">Lainnya</option>
          </select>
          <input type="number" placeholder="Nominal" value={form.nominal || ''} onChange={(e) => setForm({ ...form, nominal: Number(e.target.value) })} className={inputCls} />
          <input placeholder="Keterangan" value={form.keterangan} onChange={(e) => setForm({ ...form, keterangan: e.target.value })} className={inputCls} />
          <button onClick={add} className="rounded-xl bg-emerald-600 text-white font-bold">
            Catat
          </button>
        </div>
      )}
      <table className="w-full">
        <thead className="text-left text-slate-500">
          <tr>
            <th className="p-2">Tanggal</th>
            <th className="p-2">Kategori</th>
            <th className="p-2">Keterangan</th>
            <th className="p-2 text-right">Nominal</th>
            <th></th>
          </tr>
        </thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.id} className="border-t border-slate-100">
              <td className="p-2">{r.tanggal}</td>
              <td className="p-2">{r.kategori.replace('_', ' ')}</td>
              <td className="p-2 text-slate-600">{r.keterangan}</td>
              <td className={`p-2 text-right font-bold ${r.jenis === 'MASUK' ? 'text-emerald-700' : 'text-rose-600'}`}>
                <span className="inline-flex items-center gap-0.5">
                  {r.jenis === 'MASUK' ? <ArrowDownRight size={12} /> : <ArrowUpRight size={12} />}
                  {formatRupiah(r.nominal)}
                </span>
              </td>
              <td className="p-2">
                {canEdit && ['MODAL_TAMBAHAN', 'OPERASIONAL', 'SHU', 'SIMPANAN', 'LAINNYA'].includes(r.kategori) && (
                  <button
                    onClick={async () => {
                      if (!(await showConfirm({ title: 'Hapus entri kas ini?', icon: 'warning' }))) return;
                      try {
                        await api(`/api/gapoktan/kas?id=${r.id}`, 'DELETE');
                        load();
                        onChanged();
                      } catch (e: any) {
                        showError('Gagal', e.message);
                      }
                    }}
                    className="text-rose-500"
                  >
                    <Trash2 size={14} />
                  </button>
                )}
              </td>
            </tr>
          ))}
          {rows.length === 0 && (
            <tr>
              <td colSpan={5} className="p-6 text-center text-slate-400">
                Belum ada mutasi kas.
              </td>
            </tr>
          )}
        </tbody>
      </table>
    </div>
  );
}

// ============================================================
// Tab & modal Profil
// ============================================================
function ProfilTab({
  gapoktan,
  canEdit,
  canDelete,
  onEdit,
  onDeleted,
}: {
  gapoktan: Gapoktan;
  canEdit: boolean;
  canDelete: boolean;
  onEdit: () => void;
  onDeleted: () => void;
}) {
  return (
    <div className="space-y-3 text-xs">
      <div className="grid grid-cols-2 md:grid-cols-4 gap-2">
        <Info k="Nama Gapoktan" v={gapoktan.nama} />
        <Info k="Desa" v={gapoktan.desa} />
        <Info k="Ketua" v={gapoktan.ketua || '-'} />
        <Info k="Sekretaris" v={gapoktan.sekretaris || '-'} />
        <Info k="Bendahara" v={gapoktan.bendahara || '-'} />
        <Info k="Manajer LKM-A" v={gapoktan.manajerLkma || '-'} />
        <Info k="No. SK" v={gapoktan.noSk || '-'} />
        <Info k="Modal awal PUAP" v={formatRupiah(gapoktan.modalAwal)} />
      </div>
      <Section title={`Poktan naungan (${gapoktan.poktan.length}) · ${gapoktan.jumlahPetani} petani`}>
        {gapoktan.poktan.map((p) => (
          <div key={p.id} className="flex justify-between py-1 border-b border-dashed border-slate-200">
            <span>
              {p.nama} · Ketua {p.ketua}
            </span>
            <span>{p.jumlahAnggota} anggota</span>
          </div>
        ))}
        {gapoktan.poktan.length === 0 && <p className="text-slate-400">Belum ada Poktan terhubung.</p>}
      </Section>
      <div className="flex gap-2">
        {canEdit && (
          <button onClick={onEdit} className="px-3 py-2 rounded-xl bg-emerald-600 text-white font-bold">
            Ubah profil & Poktan
          </button>
        )}
        {canDelete && (
          <button
            onClick={async () => {
              if (!(await showConfirm({ title: `Hapus ${gapoktan.nama}?`, icon: 'warning' }))) return;
              try {
                await api(`/api/gapoktan?id=${gapoktan.id}`, 'DELETE');
                showSuccess('Gapoktan dihapus');
                onDeleted();
              } catch (e: any) {
                showError('Gagal menghapus', e.message);
              }
            }}
            className="px-3 py-2 rounded-xl bg-rose-50 text-rose-600 font-bold"
          >
            Hapus Gapoktan
          </button>
        )}
      </div>
    </div>
  );
}

function ProfilModal({
  initial,
  poktanOptions,
  lockDesa,
  actor,
  onClose,
  onSaved,
}: {
  initial: any;
  poktanOptions: any[];
  lockDesa: boolean;
  actor: string;
  onClose: () => void;
  onSaved: (id: string) => void;
}) {
  const [f, setF] = useState<any>({ ...initial, poktanIds: initial.poktanIds || [] });
  const [saving, setSaving] = useState(false);
  const desaList = Array.from(new Set(poktanOptions.map((p) => p.desa))).sort();
  const poktanDesa = poktanOptions.filter((p) => (p.desa || '').toLowerCase() === (f.desa || '').toLowerCase());

  const save = async () => {
    setSaving(true);
    try {
      const j = await api('/api/gapoktan', f.id ? 'PATCH' : 'POST', { ...f, petugas: actor });
      showSuccess('Gapoktan tersimpan');
      onSaved(j.data.id);
    } catch (e: any) {
      showError('Gagal menyimpan', e.message);
    } finally {
      setSaving(false);
    }
  };

  const text = (k: string, label: string) => (
    <Field label={label}>
      <input value={f[k] || ''} onChange={(e) => setF({ ...f, [k]: e.target.value })} className={inputCls} />
    </Field>
  );

  return (
    <Modal title={f.id ? 'Ubah Gapoktan' : 'Gapoktan baru'} onClose={onClose}>
      <div className="space-y-3 text-sm">
        {text('nama', 'Nama Gapoktan *')}
        <Field label="Desa *">
          <select
            disabled={lockDesa}
            value={f.desa || ''}
            onChange={(e) => setF({ ...f, desa: e.target.value, poktanIds: [] })}
            className={inputCls}
          >
            <option value="">— Pilih desa —</option>
            {desaList.map((d) => (
              <option key={d} value={d}>
                {d}
              </option>
            ))}
          </select>
        </Field>
        <div className="grid grid-cols-2 gap-3">
          {text('ketua', 'Ketua')}
          {text('sekretaris', 'Sekretaris')}
          {text('bendahara', 'Bendahara')}
          {text('manajerLkma', 'Manajer LKM-A')}
          {text('kontak', 'Kontak / HP')}
          {text('noSk', 'No. SK pendirian')}
          <Field label="Tahun terima PUAP">
            <input type="number" value={f.tahunPuap || ''} onChange={(e) => setF({ ...f, tahunPuap: e.target.value })} className={inputCls} />
          </Field>
          <Field label="Modal awal PUAP (Rp)">
            <input type="number" value={f.modalAwal || ''} onChange={(e) => setF({ ...f, modalAwal: Number(e.target.value) })} className={inputCls} />
          </Field>
        </div>
        {f.desa && (
          <Field label={`Poktan naungan di Desa ${f.desa}`}>
            <div className="max-h-48 overflow-y-auto border border-slate-200 rounded-xl p-2 space-y-1">
              {poktanDesa.map((p) => {
                const takenElsewhere = p.gapoktanId && p.gapoktanId !== f.id;
                return (
                  <label key={p.id} className={`flex items-center gap-2 text-xs ${takenElsewhere ? 'opacity-50' : ''}`}>
                    <input
                      type="checkbox"
                      disabled={takenElsewhere}
                      checked={f.poktanIds.includes(p.id)}
                      onChange={() =>
                        setF({
                          ...f,
                          poktanIds: f.poktanIds.includes(p.id) ? f.poktanIds.filter((x: string) => x !== p.id) : [...f.poktanIds, p.id],
                        })
                      }
                    />
                    {p.nama} · Ketua {p.ketua} ({p.jumlahAnggota} anggota)
                  </label>
                );
              })}
              {poktanDesa.length === 0 && <p className="text-slate-400 text-xs">Tidak ada Poktan terdaftar di desa ini.</p>}
            </div>
          </Field>
        )}
        <button disabled={saving} onClick={save} className="w-full py-2.5 rounded-xl bg-emerald-600 text-white font-bold disabled:opacity-50">
          {saving ? 'Menyimpan…' : 'Simpan'}
        </button>
      </div>
    </Modal>
  );
}

// ---------- UI kecil ----------
function Modal({ title, onClose, children, wide }: { title: string; onClose: () => void; children: React.ReactNode; wide?: boolean }) {
  return (
    <div className="fixed inset-0 z-[1000] bg-slate-900/50 flex items-end sm:items-center justify-center p-2" onClick={onClose}>
      <div
        className={`bg-white rounded-3xl w-full ${wide ? 'max-w-3xl' : 'max-w-lg'} max-h-[92vh] overflow-y-auto`}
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

function Field({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div>
      <label className="block text-xs font-bold text-slate-600 mb-1">{label}</label>
      {children}
    </div>
  );
}

function Info({ k, v }: { k: string; v: string }) {
  return (
    <div className="p-2 rounded-xl bg-slate-50">
      <div className="text-[10px] text-slate-500">{k}</div>
      <div className="font-bold text-slate-800 text-xs">{v}</div>
    </div>
  );
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div>
      <div className="font-bold text-slate-700 text-xs mb-1">{title}</div>
      <div>{children}</div>
    </div>
  );
}
