import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import { hashPassword, verifyPassword } from '@/lib/password';
import { recordAuditLog } from '@/lib/audit';

export async function POST(req: Request) {
  try {
    const body = await req.json();
    const { username, oldPassword, newPassword } = body;

    if (!username || !newPassword) {
      return NextResponse.json(
        { success: false, error: 'Username dan kata sandi baru wajib diisi!' },
        { status: 400 }
      );
    }

    if (newPassword.length < 6) {
      return NextResponse.json(
        { success: false, error: 'Kata sandi baru minimal harus 6 karakter!' },
        { status: 400 }
      );
    }

    const clean = username.trim();
    let user = await prisma.user.findUnique({
      where: { username: clean },
    });

    if (!user) {
      if (clean === 'admin' || clean === 'admin_supriyanto') {
        user = await prisma.user.findFirst({
          where: {
            OR: [
              { username: 'admin' },
              { username: 'admin_supriyanto' },
              { role: 'ADMIN_DINAS' },
            ],
          },
        });
      } else if (clean === 'kios_subur' || clean === 'kios_bumisubur') {
        user = await prisma.user.findFirst({
          where: {
            OR: [
              { username: 'kios_bumisubur' },
              { username: 'kios_subur' },
              { role: 'KIOS' },
            ],
          },
        });
      } else if (clean === 'ppl_sugeng' || clean === 'ppl_lembeyan' || clean === 'ppl_iissugiarti') {
        user = await prisma.user.findFirst({
          where: {
            OR: [
              { username: 'ppl_iissugiarti' },
              { username: 'ppl_sugeng' },
              { username: 'ppl_lembeyan' },
              { role: 'PPL' },
            ],
          },
        });
      } else if (clean === 'surveyor' || clean === 'surveyor_bpp') {
        user = await prisma.user.findFirst({
          where: {
            OR: [
              { username: 'surveyor_bpp' },
              { username: 'surveyor' },
              { role: 'SURVEYOR' },
            ],
          },
        });
      }
    }

    if (!user) {
      // Jika akun login via NIK Petani, cek apakah NIK valid
      const petani = await prisma.petani.findUnique({ where: { nik: username } });
      if (petani) {
        user = await prisma.user.create({
          data: {
            username: petani.nik,
            name: petani.nama,
            role: 'PETANI',
            phone: petani.telepon,
            password: '123456',
            poktanId: petani.poktanId,
            wilayah: `${petani.desa}, Kec. ${petani.kecamatan}`,
          },
        });
      } else {
        return NextResponse.json(
          { success: false, error: 'Pengguna tidak ditemukan dalam sistem' },
          { status: 404 }
        );
      }
    }

    // Periksa kata sandi lama (mendukung scrypt hash maupun teks lama)
    const currentPassword = user.password || '123456';
    if (oldPassword && !verifyPassword(oldPassword, currentPassword)) {
      return NextResponse.json(
        { success: false, error: 'Kata sandi saat ini (lama) tidak sesuai!' },
        { status: 400 }
      );
    }

    // Update kata sandi baru terenkripsi scrypt
    const hashedNewPassword = hashPassword(newPassword);
    await prisma.user.update({
      where: { id: user.id },
      data: { password: hashedNewPassword },
    });

    await recordAuditLog({
      actor: user.name,
      actorRole: user.role,
      action: 'Mengubah Kata Sandi Akun (Terenkripsi Scrypt)',
      category: 'AUTH',
      targetId: user.id,
      targetLabel: user.username,
      detail: `Kata sandi akun ${user.username} berhasil diperbarui dan diamankan dengan enkripsi scrypt.`,
      severity: 'INFO',
      href: '/audit-log',
    });

    return NextResponse.json({
      success: true,
      message: 'Kata sandi berhasil diubah & dienkripsi! Gunakan kata sandi baru untuk login selanjutnya.',
    });
  } catch (error: any) {
    return NextResponse.json({ success: false, error: error.message }, { status: 500 });
  }
}
