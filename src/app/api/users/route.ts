import { NextResponse } from 'next/server';
import { prisma } from '@/lib/prisma';
import {
  getDefaultNipForRole,
  generateAutoSignatureSvg,
  generateOfficialStampSvg,
} from '@/lib/signature-utils';
import {
  getDefaultPermissionsForRole,
  getUserPermissionsMap,
  saveUserPermissions,
  deleteUserPermissions,
} from '@/lib/user-permissions';
import { hashPassword, isDefaultWeakPassword, isPasswordHashed } from '@/lib/password';
import { recordAuditLog } from '@/lib/audit';

export async function GET(req: Request) {
  try {
    const { searchParams } = new URL(req.url);
    const role = searchParams.get('role');
    const id = searchParams.get('id');

    const whereClause: any = id
      ? { id }
      : {
          role: { not: 'PETANI' },
        };
    if (!id && role && role !== 'SEMUA') {
      whereClause.role = role;
    }

    const [users, permMap] = await Promise.all([
      prisma.user.findMany({
        where: whereClause,
        orderBy: { createdAt: 'desc' },
      }),
      getUserPermissionsMap(),
    ]);

    const enrichedUsers = users.map((u) => {
      const hasCustom = Array.isArray(permMap[u.id]);
      const permissions = hasCustom
        ? permMap[u.id]
        : getDefaultPermissionsForRole(u.role);
      return {
        ...u,
        password: '', // Jangan pernah ekspos hash atau sandi mentah ke response API
        isPasswordHashed: isPasswordHashed(u.password),
        isDefaultPassword: isDefaultWeakPassword(u.password),
        nip: u.nip || getDefaultNipForRole(u.role, u.username),
        signatureUrl: u.signatureUrl || generateAutoSignatureSvg(u.name),
        stampUrl: u.stampUrl || generateOfficialStampSvg(u.role, u.kiosName || u.wilayah || ''),
        permissions,
        isCustomPermissions: hasCustom,
      };
    });

    return NextResponse.json({ success: true, data: enrichedUsers });
  } catch (error: any) {
    return NextResponse.json({ success: false, error: error.message }, { status: 500 });
  }
}

export async function POST(req: Request) {
  try {
    const body = await req.json();
    const { username, name, role, phone, email, wilayah, kiosName, poktanId, nip, password, permissions } = body;

    if (!username || !name || !role) {
      return NextResponse.json(
        { success: false, error: 'Username, Nama Lengkap, dan Peran (Role) wajib diisi!' },
        { status: 400 }
      );
    }

    if (role === 'PETANI') {
      return NextResponse.json(
        { success: false, error: 'Data Petani tidak dibuat sebagai akun user login. Petani bersifat cek data mandiri.' },
        { status: 400 }
      );
    }

    const existing = await prisma.user.findUnique({
      where: { username: username.trim() },
    });

    if (existing) {
      return NextResponse.json(
        { success: false, error: `Username "${username}" sudah digunakan oleh akun lain.` },
        { status: 400 }
      );
    }

    const resolvedNip = nip?.trim() || getDefaultNipForRole(role, username);

    const created = await prisma.user.create({
      data: {
        username: username.trim(),
        name: name.trim(),
        role,
        nip: resolvedNip,
        phone: phone || null,
        email: email || null,
        wilayah: wilayah || 'Kecamatan Lembeyan',
        kiosName: kiosName || null,
        poktanId: poktanId || null,
        password: hashPassword(password && password.trim() ? password.trim() : '123456'),
      },
    });

    await recordAuditLog({
      actor: body.actor || 'Admin BPP',
      actorRole: 'ADMIN_DINAS',
      action: 'Menambahkan Akun Petugas Baru',
      category: 'USER',
      targetId: created.id,
      targetLabel: created.username,
      detail: `Akun ${created.name} (@${created.username}) sebagai ${created.role} berhasil dibuat dengan sandi terenkripsi.`,
      severity: 'INFO',
      href: '/users',
    });

    // Inisialisasi stok pupuk jika membuat akun Kios baru dan stok belum ada
    if (role === 'KIOS' && kiosName) {
      const cleanKName = kiosName.trim();
      const existingStok = await prisma.stokKios.findFirst({
        where: { namaKios: cleanKName },
      });
      if (!existingStok) {
        await prisma.stokKios.createMany({
          data: [
            {
              namaKios: cleanKName,
              jenisPupuk: 'Urea Bersubsidi (Pupuk Indonesia)',
              stokAwalKg: 15000,
              stokMasukKg: 0,
              stokTersalurKg: 0,
              stokSisaKg: 15000,
            },
            {
              namaKios: cleanKName,
              jenisPupuk: 'NPK Phonska Bersubsidi',
              stokAwalKg: 10000,
              stokMasukKg: 0,
              stokTersalurKg: 0,
              stokSisaKg: 10000,
            },
            {
              namaKios: cleanKName,
              jenisPupuk: 'Pupuk Organik Petroganik',
              stokAwalKg: 5000,
              stokMasukKg: 0,
              stokTersalurKg: 0,
              stokSisaKg: 5000,
            },
          ],
        });
      }
    }

    let savedPermissions = getDefaultPermissionsForRole(role);
    let isCustomPermissions = false;
    if (Array.isArray(permissions)) {
      savedPermissions = await saveUserPermissions(created.id, permissions, created.username);
      isCustomPermissions = true;
    }

    return NextResponse.json(
      {
        success: true,
        data: {
          ...created,
          permissions: savedPermissions,
          isCustomPermissions,
        },
      },
      { status: 201 }
    );
  } catch (error: any) {
    return NextResponse.json({ success: false, error: error.message }, { status: 500 });
  }
}

export async function PATCH(req: Request) {
  try {
    const body = await req.json();
    const {
      id,
      username,
      name,
      role,
      phone,
      email,
      wilayah,
      kiosName,
      poktanId,
      nip,
      password,
      permissions,
      resetPermissionsToDefault,
    } = body;

    if (!id) {
      return NextResponse.json({ success: false, error: 'ID User wajib disertakan' }, { status: 400 });
    }

    const existingUser = await prisma.user.findUnique({ where: { id } });
    if (!existingUser) {
      return NextResponse.json({ success: false, error: 'User tidak ditemukan' }, { status: 404 });
    }

    // Jika request hanya mengatur hak akses per petugas (tanpa mengubah profil)
    const isPermissionsOnlyUpdate =
      (Array.isArray(permissions) || resetPermissionsToDefault === true) &&
      username === undefined &&
      name === undefined &&
      role === undefined &&
      password === undefined;

    if (isPermissionsOnlyUpdate) {
      let effectivePermissions: string[];
      let isCustom = false;
      if (resetPermissionsToDefault === true) {
        await deleteUserPermissions(id);
        effectivePermissions = getDefaultPermissionsForRole(existingUser.role);
      } else {
        effectivePermissions = await saveUserPermissions(id, permissions, existingUser.username);
        isCustom = true;
      }
      return NextResponse.json({
        success: true,
        data: {
          ...existingUser,
          password: '',
          permissions: effectivePermissions,
          isCustomPermissions: isCustom,
        },
        message: 'Hak akses petugas berhasil diperbarui!',
      });
    }

    const oldName = existingUser.name;
    const cleanUsername = username ? username.trim() : existingUser.username;

    if (cleanUsername && cleanUsername !== existingUser.username) {
      const duplicate = await prisma.user.findUnique({ where: { username: cleanUsername } });
      if (duplicate && duplicate.id !== id) {
        return NextResponse.json(
          { success: false, error: `Username "${cleanUsername}" sudah digunakan oleh akun lain!` },
          { status: 400 }
        );
      }
    }

    const updated = await prisma.user.update({
      where: { id },
      data: {
        ...(cleanUsername ? { username: cleanUsername } : {}),
        ...(name !== undefined ? { name } : {}),
        ...(role !== undefined ? { role } : {}),
        ...(nip !== undefined ? { nip: nip ? nip.trim() : null } : {}),
        ...(phone !== undefined ? { phone: phone || null } : {}),
        ...(email !== undefined ? { email: email || null } : {}),
        ...(wilayah !== undefined ? { wilayah: wilayah || null } : {}),
        ...(kiosName !== undefined ? { kiosName: kiosName || null } : {}),
        ...(poktanId !== undefined ? { poktanId: poktanId || null } : {}),
        ...(password && password.trim() ? { password: hashPassword(password.trim()) } : {}),
      },
    });

    await recordAuditLog({
      actor: body.actor || 'Admin BPP',
      actorRole: 'ADMIN_DINAS',
      action: password && password.trim() ? 'Mengubah Profil & Reset Sandi Petugas' : 'Mengubah Profil/Hak Akses Petugas',
      category: 'USER',
      targetId: updated.id,
      targetLabel: updated.username,
      detail: `Memperbarui akun ${updated.name} (@${updated.username}, peran ${updated.role}).`,
      severity: password && password.trim() ? 'WARNING' : 'INFO',
      href: '/users',
    });

    if (resetPermissionsToDefault === true) {
      await deleteUserPermissions(id);
    } else if (Array.isArray(permissions)) {
      await saveUserPermissions(id, permissions, updated.username);
    }

    // Sinkronkan nama baru ke dokumen verifikasi / poktan / kios / petani terkait
    if (name) {
      if (updated.role === 'PPL') {
        await prisma.pengajuanLahan.updateMany({
          where: {
            OR: [{ status: 'DIVERIFIKASI_PPL' }, { diverifikasiOleh: { not: null } }],
          },
          data: { diverifikasiOleh: `${name} (PPL Kec. Lembeyan)` },
        });
      } else if (updated.role === 'ADMIN_DINAS') {
        await prisma.pengajuanLahan.updateMany({
          where: {
            OR: [{ status: 'DISETUJUI_DINAS' }, { disetujuiOleh: { not: null } }],
          },
          data: { disetujuiOleh: `${name} (Admin Kec. Lembeyan)` },
        });
      } else if (updated.role === 'POKTAN' && oldName) {
        await prisma.poktan.updateMany({
          where: { ketua: { contains: oldName } },
          data: { ketua: name },
        });
      } else if (updated.role === 'KIOS') {
        const oldKiosName = existingUser.kiosName;
        const newKiosName = updated.kiosName || 'CV. BUMI SUBUR';
        if (oldKiosName && newKiosName && oldKiosName !== newKiosName) {
          await prisma.stokKios.updateMany({
            where: { namaKios: oldKiosName },
            data: { namaKios: newKiosName },
          });
          await prisma.mutasiStokKios.updateMany({
            where: { namaKios: oldKiosName },
            data: { namaKios: newKiosName },
          });
          await prisma.penyaluranPupuk.updateMany({
            where: { namaKios: oldKiosName },
            data: { namaKios: newKiosName },
          });
        }
        await prisma.penyaluranPupuk.updateMany({
          where: { namaKios: newKiosName },
          data: { petugasKios: name },
        });
        await prisma.mutasiStokKios.updateMany({
          where: { namaKios: newKiosName },
          data: { petugas: name },
        });
      } else if (updated.role === 'PETANI' && oldName) {
        await prisma.petani.updateMany({
          where: { OR: [{ nik: updated.username }, { nama: oldName }] },
          data: { nama: name },
        });
      }
    }

    const permMap = await getUserPermissionsMap();
    const hasCustom = Array.isArray(permMap[updated.id]);
    const effectivePermissions = hasCustom
      ? permMap[updated.id]
      : getDefaultPermissionsForRole(updated.role);

    return NextResponse.json({
      success: true,
      data: {
        ...updated,
        permissions: effectivePermissions,
        isCustomPermissions: hasCustom,
      },
    });
  } catch (error: any) {
    return NextResponse.json({ success: false, error: error.message }, { status: 500 });
  }
}

export async function DELETE(req: Request) {
  try {
    const { searchParams } = new URL(req.url);
    const id = searchParams.get('id');

    if (!id) {
      return NextResponse.json({ success: false, error: 'ID User tidak ditemukan' }, { status: 400 });
    }

    const target = await prisma.user.findUnique({ where: { id } });
    if (!target) {
      return NextResponse.json({ success: false, error: 'User tidak ditemukan' }, { status: 404 });
    }

    if (target.username === 'admin') {
      return NextResponse.json(
        { success: false, error: 'Akun Administrator Utama (admin) tidak dapat dihapus!' },
        { status: 400 }
      );
    }

    await deleteUserPermissions(id);
    await prisma.user.delete({ where: { id } });
    return NextResponse.json({ success: true, message: 'Akun pengguna berhasil dihapus' });
  } catch (error: any) {
    return NextResponse.json({ success: false, error: error.message }, { status: 500 });
  }
}
