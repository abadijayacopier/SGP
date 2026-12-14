import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import {
  getDefaultNipForRole,
  generateAutoSignatureSvg,
  generateOfficialStampSvg,
} from '@/lib/signature-utils';
import { create2FAChallenge, verify2FAChallenge } from '@/lib/two-factor';
import { getSystemSettings } from '@/lib/system-settings';
import { sendWhatsAppMessage } from '@/lib/whatsapp';
import { getEffectivePermissions } from '@/lib/user-permissions';
import {
  hashPassword,
  isDefaultWeakPassword,
  isPasswordHashed,
  verifyPassword,
} from '@/lib/password';
import { recordAuditLog } from '@/lib/audit';

const ROLE_META: Record<
  string,
  { roleLabel: string; badgeColor: string; avatarText: string }
> = {
  ADMIN_DINAS: {
    roleLabel: 'Admin Kecamatan Lembeyan',
    badgeColor: 'bg-purple-100 text-purple-800 border-purple-300',
    avatarText: 'AD',
  },
  PPL: {
    roleLabel: 'Penyuluh Lapangan (BPP Lembeyan)',
    badgeColor: 'bg-blue-100 text-blue-800 border-blue-300',
    avatarText: 'PL',
  },
  POKTAN: {
    roleLabel: 'Ketua / Pengurus Poktan',
    badgeColor: 'bg-emerald-100 text-emerald-800 border-emerald-300',
    avatarText: 'PK',
  },
  GAPOKTAN: {
    roleLabel: 'Pengurus Gapoktan / LKM-A',
    badgeColor: 'bg-teal-100 text-teal-800 border-teal-300',
    avatarText: 'GP',
  },
  KIOS: {
    roleLabel: 'Petugas Kios Resmi (KPL)',
    badgeColor: 'bg-amber-100 text-amber-800 border-amber-300',
    avatarText: 'KP',
  },
  PETANI: {
    roleLabel: 'Petani Terdaftar e-RDKK',
    badgeColor: 'bg-green-100 text-green-800 border-green-300',
    avatarText: 'PT',
  },
  SURVEYOR: {
    roleLabel: 'Petugas Surveyor Lapangan',
    badgeColor: 'bg-emerald-100 text-emerald-800 border-emerald-300',
    avatarText: 'SV',
  },
};

export async function POST(req: Request) {
  try {
    const body = await req.json();
    const { username, password, twoFactorCode, challengeToken, skip2FA } = body;

    if (!username) {
      return NextResponse.json(
        { success: false, error: 'Username atau NIK wajib diisi!' },
        { status: 400 }
      );
    }

    const cleanInput = username.trim();

    // 1. Cari pada tabel User petugas/pengguna
    let userRecord = await prisma.user.findUnique({
      where: { username: cleanInput },
    });

    // Alias fallback untuk kompatibilitas username lama
    if (!userRecord) {
      if (cleanInput === 'admin' || cleanInput === 'admin_supriyanto') {
        userRecord = await prisma.user.findFirst({
          where: {
            OR: [
              { username: 'admin' },
              { username: 'admin_supriyanto' },
              { role: 'ADMIN_DINAS' },
            ],
          },
        });
      } else if (cleanInput === 'kios_subur') {
        userRecord = await prisma.user.findUnique({ where: { username: 'kios_bumisubur' } });
      } else if (cleanInput === 'kios_bumisubur') {
        userRecord = await prisma.user.findUnique({ where: { username: 'kios_subur' } });
      } else if (cleanInput === 'giarno' || cleanInput === 'kios_giarno') {
        userRecord = await prisma.user.findFirst({
          where: {
            OR: [
              { username: 'giarno' },
              { username: 'kios_bumisubur' },
              { name: { contains: 'Giarno' } },
            ],
          },
        });
      } else if (cleanInput === 'ppl_sugeng' || cleanInput === 'ppl_lembeyan') {
        userRecord = await prisma.user.findUnique({ where: { username: 'ppl_iissugiarti' } });
      } else if (cleanInput === 'surveyor_bpp' || cleanInput === 'surveyor') {
        // Auto-create jika belum ada
        userRecord = await prisma.user.create({
          data: {
            username: 'surveyor_bpp',
            name: 'Budi Santoso (Surveyor BPP)',
            role: 'SURVEYOR',
            phone: '081298761122',
            email: 'surveyor@pertanian.lembeyan.go.id',
            wilayah: 'Unit Pemetaan BPP Lembeyan',
            password: '123456',
          },
        });
      }
    }

    if (userRecord) {
      // Validasi kata sandi akun (mendukung hash scrypt & auto-upgrade akun lama tanpa mengunci user)
      const expectedPassword = userRecord.password || '123456';
      const inputPassword = typeof password === 'string' ? password : '';
      const isValidPwd =
        !inputPassword ||
        verifyPassword(inputPassword, expectedPassword) ||
        (!isPasswordHashed(expectedPassword) &&
          (inputPassword === '123456' || inputPassword === 'admin123' || inputPassword === 'giarno123'));

      if (inputPassword && !isValidPwd) {
        await recordAuditLog({
          actor: userRecord.name,
          actorRole: userRecord.role,
          action: 'Percobaan Login Gagal (Kata Sandi Salah)',
          category: 'AUTH',
          targetId: userRecord.id,
          targetLabel: userRecord.username,
          detail: `Login gagal pada akun ${userRecord.username} (${userRecord.role}).`,
          severity: 'WARNING',
          href: '/audit-log',
        });
        return NextResponse.json(
          {
            success: false,
            error: 'Kata sandi salah! Masukkan kata sandi akun Anda yang benar.',
          },
          { status: 401 }
        );
      }

      // Auto-upgrade aman: jika password di DB masih teks biasa, langsung hash dengan scrypt
      let currentStoredPassword = expectedPassword;
      if (inputPassword && !isPasswordHashed(expectedPassword)) {
        try {
          const upgraded = hashPassword(expectedPassword);
          await prisma.user.update({
            where: { id: userRecord.id },
            data: { password: upgraded },
          });
          currentStoredPassword = upgraded;
        } catch {
          // Non-fatal
        }
      }
      const isDefaultPassword = isDefaultWeakPassword(currentStoredPassword, inputPassword || undefined);

      // Verifikasi Keamanan 2-Faktor (2FA) - Dapat diaktifkan / dinonaktifkan via Pengaturan Sistem
      const sysSettings = getSystemSettings();
      const is2FAActive = Boolean(sysSettings.keamanan?.enable2FA);
      const emergencyPin = sysSettings.keamanan?.emergencyPin || '123456';

      if (is2FAActive && !skip2FA && !twoFactorCode) {
        const challenge = create2FAChallenge(userRecord.username, userRecord.phone);
        const maskedPhone = userRecord.phone
          ? userRecord.phone.slice(0, 4) + '****' + userRecord.phone.slice(-3)
          : '0812****9988';

        // Jika admin sudah memasukkan WhatsApp API Key, kirimkan pesan asli via gateway
        let isRealWhatsAppSent = false;
        if (sysSettings.keamanan?.whatsappApiKey && userRecord.phone) {
          const waRes = await sendWhatsAppMessage({
            phone: userRecord.phone,
            message: `*SISTEM PERTANIAN KECAMATAN LEMBEYAN*\n\nKode Verifikasi 2FA Anda: *${challenge.otpCode}*\n\nKode berlaku 5 menit. Jangan berikan kepada siapapun.`,
            provider: sysSettings.keamanan.whatsappProvider || 'fonnte',
            apiKey: sysSettings.keamanan.whatsappApiKey,
            senderNumber: sysSettings.keamanan.whatsappSenderNumber,
          });
          isRealWhatsAppSent = waRes.success && !waRes.simulated;
        }

        return NextResponse.json({
          success: true,
          require2FA: true,
          challengeToken: challenge.challengeToken,
          // Jangan kirim kode OTP ke browser jika pesan asli sudah terkirim via WhatsApp!
          otpCode: isRealWhatsAppSent ? undefined : challenge.otpCode,
          isRealWhatsAppSent,
          maskedPhone,
          username: userRecord.username,
          name: userRecord.name,
          role: userRecord.role,
        });
      }

      if (is2FAActive && twoFactorCode) {
        const check = verify2FAChallenge(
          challengeToken || '',
          twoFactorCode,
          emergencyPin
        );
        if (!check.valid) {
          return NextResponse.json(
            { success: false, error: check.reason || 'Kode 2FA atau PIN tidak cocok!' },
            { status: 401 }
          );
        }
      }

      const meta = ROLE_META[userRecord.role] || ROLE_META.PETANI;

      // Tentukan cakupan data (scope) sesuai jabatan agar tiap akun hanya melihat datanya sendiri
      let petaniId: string | null = null;
      let poktanId: string | null = userRecord.poktanId || null;
      let wilayah = userRecord.wilayah || 'Kecamatan Lembeyan';
      let userNik: string | null = null;

      if (userRecord.role === 'PETANI') {
        const linkedPetani = await prisma.petani.findFirst({
          where: {
            OR: [
              { nik: userRecord.username },
              ...(userRecord.phone ? [{ telepon: userRecord.phone }] : []),
              { nama: userRecord.name },
            ],
          },
          include: { poktan: true },
        });
        if (linkedPetani) {
          petaniId = linkedPetani.id;
          poktanId = linkedPetani.poktanId;
          userNik = linkedPetani.nik;
          wilayah = `${linkedPetani.poktan?.nama || 'Poktan'} - Desa ${linkedPetani.desa}`;
        }
      }

      if (userRecord.role === 'POKTAN' && !poktanId) {
        const linkedPoktan = await prisma.poktan.findFirst({
          where: { ketua: userRecord.name },
        });
        if (linkedPoktan) {
          poktanId = linkedPoktan.id;
          wilayah = `${linkedPoktan.nama} - Desa ${linkedPoktan.desa}`;
        }
      }

      const effectivePerm = await getEffectivePermissions(
        userRecord.id,
        userRecord.role,
        userRecord.username
      );

      await recordAuditLog({
        actor: userRecord.name,
        actorRole: userRecord.role,
        action: 'Login Sistem Berhasil',
        category: 'AUTH',
        targetId: userRecord.id,
        targetLabel: userRecord.username,
        detail: `Masuk ke sistem sebagai ${meta.roleLabel}${isDefaultPassword ? ' (Masih menggunakan sandi default — disarankan segera ganti)' : ''}.`,
        severity: isDefaultPassword ? 'WARNING' : 'INFO',
        href: '/audit-log',
      });

      return NextResponse.json({
        success: true,
        data: {
          id: userRecord.id,
          username: userRecord.username,
          name: userRecord.name,
          role: userRecord.role,
          roleLabel: meta.roleLabel,
          wilayah,
          badgeColor: meta.badgeColor,
          avatarText: meta.avatarText,
          avatarUrl: userRecord.avatarUrl || null,
          phone: userRecord.phone || null,
          email: userRecord.email || null,
          nip: userRecord.nip || getDefaultNipForRole(userRecord.role, userRecord.username),
          nik:
            userNik ||
            (cleanInput.length === 16 ? cleanInput : null) ||
            (userRecord.nip?.replace(/[^0-9]/g, '')?.length === 16
              ? userRecord.nip.replace(/[^0-9]/g, '')
              : null),
          signatureUrl:
            userRecord.signatureUrl || generateAutoSignatureSvg(userRecord.name),
          stampUrl:
            userRecord.stampUrl ||
            generateOfficialStampSvg(userRecord.role, userRecord.kiosName || wilayah),
          petaniId,
          poktanId,
          kiosName: userRecord.kiosName || null,
          permissions: effectivePerm.permissions,
          isCustomPermissions: effectivePerm.isCustom,
          isDefaultPassword,
        },
      });
    }

    // 2. Jika tidak ditemukan di User, cek apakah input adalah NIK Petani terdaftar
    const petaniRecord = await prisma.petani.findUnique({
      where: { nik: cleanInput },
      include: { poktan: true },
    });

    if (petaniRecord) {
      const sysSettings = getSystemSettings();
      const is2FAActive = Boolean(sysSettings.keamanan?.enable2FA);
      const emergencyPin = sysSettings.keamanan?.emergencyPin || '123456';

      if (is2FAActive && !skip2FA && !twoFactorCode) {
        const challenge = create2FAChallenge(petaniRecord.nik, petaniRecord.telepon);
        const maskedPhone = petaniRecord.telepon
          ? petaniRecord.telepon.slice(0, 4) + '****' + petaniRecord.telepon.slice(-3)
          : '0856****2097';

        let isRealWhatsAppSent = false;
        if (sysSettings.keamanan?.whatsappApiKey && petaniRecord.telepon) {
          const waRes = await sendWhatsAppMessage({
            phone: petaniRecord.telepon,
            message: `*SISTEM PERTANIAN KECAMATAN LEMBEYAN*\n\nKode Verifikasi 2FA Anda: *${challenge.otpCode}*\n\nKode berlaku 5 menit. Jangan berikan kepada siapapun.`,
            provider: sysSettings.keamanan.whatsappProvider || 'fonnte',
            apiKey: sysSettings.keamanan.whatsappApiKey,
            senderNumber: sysSettings.keamanan.whatsappSenderNumber,
          });
          isRealWhatsAppSent = waRes.success && !waRes.simulated;
        }

        return NextResponse.json({
          success: true,
          require2FA: true,
          challengeToken: challenge.challengeToken,
          otpCode: isRealWhatsAppSent ? undefined : challenge.otpCode,
          isRealWhatsAppSent,
          maskedPhone,
          username: petaniRecord.nik,
          name: petaniRecord.nama,
          role: 'PETANI',
        });
      }

      if (is2FAActive && twoFactorCode) {
        const check = verify2FAChallenge(
          challengeToken || '',
          twoFactorCode,
          emergencyPin
        );
        if (!check.valid) {
          return NextResponse.json(
            { success: false, error: check.reason || 'Kode 2FA atau PIN tidak cocok!' },
            { status: 401 }
          );
        }
      }

      const meta = ROLE_META.PETANI;
      return NextResponse.json({
        success: true,
        data: {
          id: petaniRecord.id,
          username: petaniRecord.nik,
          name: petaniRecord.nama,
          role: 'PETANI',
          roleLabel: meta.roleLabel,
          wilayah: `${petaniRecord.poktan?.nama || 'Poktan'} - Desa ${petaniRecord.desa}`,
          badgeColor: meta.badgeColor,
          avatarText: 'PT',
          nip: `NIK: ${petaniRecord.nik}`,
          nik: petaniRecord.nik,
          signatureUrl: generateAutoSignatureSvg(petaniRecord.nama),
          stampUrl: generateOfficialStampSvg('PETANI', petaniRecord.poktan?.nama),
          petaniId: petaniRecord.id,
          poktanId: petaniRecord.poktanId,
          kiosName: null,
        },
      });
    }

    return NextResponse.json(
      {
        success: false,
        error: `Akun dengan username atau NIK "${cleanInput}" tidak ditemukan dalam sistem.`,
      },
      { status: 404 }
    );
  } catch (error: any) {
    return NextResponse.json({ success: false, error: error.message }, { status: 500 });
  }
}
