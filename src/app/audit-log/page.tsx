'use client';

import React, { useCallback, useEffect, useState } from 'react';
import Link from 'next/link';
import {
  ShieldAlert,
  ShieldCheck,
  Search,
  Download,
  RefreshCw,
  KeyRound,
  History,
  ExternalLink,
} from 'lucide-react';
import { showError } from '@/lib/sweetalert';

const CATEGORIES = [
  'SEMUA',
  'AUTH',
  'USER',
  'ERDKK',
  'LAHAN',
  'STOK_KIOS',
  'KAS_POKTAN',
  'LTT_UBINAN',
  'OPT',
  'GAPOKTAN',
];

const SEV_STYLE: Record<string, string> = {
  INFO: 'bg-sky-50 text-sky-800 border-sky-200',
  WARNING: 'bg-amber-50 text-amber-800 border-amber-200',
  CRITICAL: 'bg-rose-100 text-rose-800 border-rose-300',
};

export default function AuditLogPage() {
  const [logs, setLogs] = useState<any[]>([]);
  const [securityAudit, setSecurityAudit] = useState<any>(null);
  const [category, setCategory] = useState('SEMUA');
  const [search, setSearch] = useState('');
  const [loading, setLoading] = useState(true);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const q = new URLSearchParams({ category, search, limit: '150' });
      const res = await fetch(`/api/audit-log?${q}`, { cache: 'no-store' });
      const j = await res.json();
      if (!j.success) throw new Error(j.error || 'Gagal memuat audit log');
      setLogs(j.data || []);
      setSecurityAudit(j.securityAudit || null);
    } catch (e: any) {
      showError('Gagal Memuat Audit Trail', e.message);
    } finally {
      setLoading(false);
    }
  }, [category, search]);

  useEffect(() => {
    load();
  }, [load]);

  return (
    <div className="space-y-5 pb-24">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <div className="w-11 h-11 rounded-2xl bg-slate-900 text-white flex items-center justify-center">
            <History size={22} />
          </div>
          <div>
            <h1 className="text-lg font-extrabold text-slate-900">Audit Trail & Keamanan Akun</h1>
            <p className="text-xs text-slate-500">
              Rekam jejak aktivitas penting permanen (Neon PostgreSQL) & status enkripsi kata sandi scrypt petugas BPP
            </p>
          </div>
        </div>
        <div className="flex flex-wrap gap-2">
          <button
            onClick={load}
            className="px-3 py-2 rounded-xl bg-slate-100 hover:bg-slate-200 text-slate-700 text-xs font-bold inline-flex items-center gap-1"
          >
            <RefreshCw size={14} className={loading ? 'animate-spin' : ''} /> Muat Ulang
          </button>
          <a
            href={`/api/audit-log?category=${category}&search=${encodeURIComponent(search)}&format=csv`}
            className="px-3 py-2 rounded-xl bg-emerald-700 hover:bg-emerald-800 text-white text-xs font-bold inline-flex items-center gap-1"
          >
            <Download size={14} /> Ekspor CSV Inspektorat
          </a>
        </div>
      </div>

      {/* Kartu Ringkasan Keamanan Password Petugas */}
      {securityAudit && (
        <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
          <div className="p-4 rounded-2xl bg-emerald-50 border border-emerald-200 flex items-center gap-3">
            <ShieldCheck className="w-8 h-8 text-emerald-700 shrink-0" />
            <div>
              <div className="text-[11px] font-bold text-emerald-800">Enkripsi Password Scrypt</div>
              <div className="text-xl font-black text-emerald-950">
                {securityAudit.hashedCount} / {securityAudit.totalPetugas} Akun
              </div>
              <div className="text-[10px] text-emerald-700">Akun lama otomatis dienkripsi saat login berikutnya</div>
            </div>
          </div>

          <div
            className={`p-4 rounded-2xl border flex items-center gap-3 ${
              securityAudit.weakDefaultCount > 0
                ? 'bg-amber-50 border-amber-200'
                : 'bg-emerald-50 border-emerald-200'
            }`}
          >
            <ShieldAlert
              className={`w-8 h-8 shrink-0 ${
                securityAudit.weakDefaultCount > 0 ? 'text-amber-700' : 'text-emerald-700'
              }`}
            />
            <div>
              <div className="text-[11px] font-bold text-slate-700">Masih Menggunakan Sandi Default</div>
              <div className="text-xl font-black text-slate-900">{securityAudit.weakDefaultCount} Akun</div>
              <div className="text-[10px] text-slate-600">
                Disarankan segera diganti lewat menu{' '}
                <Link href="/users" className="underline font-bold text-emerald-800">
                  Manajemen User
                </Link>
              </div>
            </div>
          </div>

          <div className="p-4 rounded-2xl bg-sky-50 border border-sky-200 flex items-center gap-3">
            <KeyRound className="w-8 h-8 text-sky-700 shrink-0" />
            <div>
              <div className="text-[11px] font-bold text-sky-800">Total Jejak Audit Tersimpan</div>
              <div className="text-xl font-black text-sky-950">{logs.length} Entri</div>
              <div className="text-[10px] text-sky-700">Mencakup login, stok kios, buku kas, LTT & user</div>
            </div>
          </div>
        </div>
      )}

      {/* Filter & Tabel Audit Log */}
      <div className="bg-white p-4 rounded-3xl border border-slate-200 space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex gap-1.5 overflow-x-auto pb-1">
            {CATEGORIES.map((c) => (
              <button
                key={c}
                onClick={() => setCategory(c)}
                className={`px-2.5 py-1.5 rounded-xl text-[11px] font-bold whitespace-nowrap ${
                  category === c ? 'bg-slate-900 text-white' : 'bg-slate-100 text-slate-600 hover:bg-slate-200'
                }`}
              >
                {c.replace('_', ' ')}
              </button>
            ))}
          </div>

          <div className="relative min-w-[230px]">
            <Search size={14} className="absolute left-3 top-2.5 text-slate-400" />
            <input
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="Cari pelaku, aksi, rincian..."
              className="w-full pl-8 pr-3 py-2 border border-slate-200 rounded-xl text-xs focus:ring-2 focus:ring-emerald-500 outline-none"
            />
          </div>
        </div>

        <div className="overflow-x-auto">
          <table className="w-full text-xs">
            <thead className="text-left text-slate-500 border-b border-slate-100">
              <tr>
                <th className="p-2.5">Waktu</th>
                <th className="p-2.5">Pelaku & Peran</th>
                <th className="p-2.5">Kategori</th>
                <th className="p-2.5">Aksi & Rincian</th>
                <th className="p-2.5 text-right">Tautan</th>
              </tr>
            </thead>
            <tbody>
              {logs.map((l) => (
                <tr key={l.id} className="border-t border-slate-100 hover:bg-slate-50">
                  <td className="p-2.5 whitespace-nowrap font-mono text-[11px] text-slate-500">
                    {new Date(l.createdAt).toLocaleString('id-ID')}
                  </td>
                  <td className="p-2.5">
                    <div className="font-bold text-slate-900">{l.actor}</div>
                    <div className="text-[10px] text-slate-500">{l.actorRole || '-'}</div>
                  </td>
                  <td className="p-2.5">
                    <span className={`px-2 py-0.5 rounded-full border text-[10px] font-bold ${SEV_STYLE[l.severity] || SEV_STYLE.INFO}`}>
                      {l.category}
                    </span>
                  </td>
                  <td className="p-2.5">
                    <div className="font-bold text-slate-800">{l.action}</div>
                    <div className="text-[11px] text-slate-600">{l.detail}</div>
                  </td>
                  <td className="p-2.5 text-right">
                    {l.href && l.href !== '/audit-log' && (
                      <Link
                        href={l.href}
                        className="inline-flex items-center gap-1 px-2 py-1 rounded-lg bg-slate-100 hover:bg-slate-200 text-slate-700 font-bold text-[11px]"
                      >
                        Buka <ExternalLink size={11} />
                      </Link>
                    )}
                  </td>
                </tr>
              ))}
              {logs.length === 0 && (
                <tr>
                  <td colSpan={5} className="p-10 text-center text-slate-400">
                    Belum ada catatan audit pada filter ini.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
}
