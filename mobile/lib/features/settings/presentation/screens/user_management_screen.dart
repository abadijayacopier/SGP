import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/auth_session_service.dart';

/// Halaman Manajemen User & Hak Akses BPP Kecamatan Lembeyan
/// 100% Real-Time Neon PostgreSQL (GET / POST / PATCH / DELETE /api/users)
class UserManagementScreen extends StatefulWidget {
  const UserManagementScreen({super.key});

  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  String _selectedRole = 'SEMUA';
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _poktanList = [];

  static const List<Map<String, String>> _roleFilters = [
    {'value': 'SEMUA', 'label': 'Semua'},
    {'value': 'ADMIN_DINAS', 'label': 'Admin Dinas'},
    {'value': 'PPL', 'label': 'Penyuluh (PPL)'},
    {'value': 'POKTAN', 'label': 'Poktan'},
    {'value': 'KIOS', 'label': 'Kios KPL'},
  ];

  bool get _isAdmin => AuthSessionService.instance.currentUser?.role == UserRole.admin;

  @override
  void initState() {
    super.initState();
    _fetchAll();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchAll() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final params = <String, dynamic>{};
      if (_selectedRole != 'SEMUA') params['role'] = _selectedRole;

      final responses = await Future.wait([
        ApiClient.instance.get('/users', queryParameters: params),
        ApiClient.instance.get('/poktan'),
      ]);

      final usersRaw = responses[0].data;
      final List uList = usersRaw is List
          ? usersRaw
          : (usersRaw is Map && usersRaw['data'] is List ? usersRaw['data'] : []);

      final poktanRaw = responses[1].data;
      final List pList = poktanRaw is List
          ? poktanRaw
          : (poktanRaw is Map && poktanRaw['data'] is List ? poktanRaw['data'] : []);

      if (mounted) {
        setState(() {
          _users = uList.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          _poktanList = pList.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Gagal mengambil daftar pengguna dari database Neon PostgreSQL.';
        });
      }
    }
  }

  List<Map<String, dynamic>> get _filteredUsers {
    if (_searchQuery.trim().isEmpty) return _users;
    final q = _searchQuery.trim().toLowerCase();
    return _users.where((u) {
      final name = (u['name']?.toString() ?? '').toLowerCase();
      final username = (u['username']?.toString() ?? '').toLowerCase();
      final wilayah = (u['wilayah']?.toString() ?? '').toLowerCase();
      final kios = (u['kiosName']?.toString() ?? '').toLowerCase();
      return name.contains(q) || username.contains(q) || wilayah.contains(q) || kios.contains(q);
    }).toList();
  }

  Color _roleColor(String role) {
    switch (role.toUpperCase()) {
      case 'ADMIN_DINAS':
        return AppColors.primaryDark;
      case 'PPL':
        return AppColors.accentBlue;
      case 'POKTAN':
        return const Color(0xFF0F766E);
      case 'KIOS':
        return AppColors.accentAmber;
      default:
        return AppColors.textMuted;
    }
  }

  String _roleLabel(String role) {
    switch (role.toUpperCase()) {
      case 'ADMIN_DINAS':
        return 'Admin Dinas / BPP';
      case 'PPL':
        return 'Penyuluh (PPL)';
      case 'POKTAN':
        return 'Pengurus Poktan';
      case 'KIOS':
        return 'Kios Pupuk (KPL)';
      default:
        return role;
    }
  }

  void _openUserForm({Map<String, dynamic>? existing}) {
    final isEdit = existing != null;
    final usernameCtrl = TextEditingController(text: existing?['username']?.toString() ?? '');
    final nameCtrl = TextEditingController(text: existing?['name']?.toString() ?? '');
    final passwordCtrl = TextEditingController();
    final phoneCtrl = TextEditingController(text: existing?['phone']?.toString() ?? '');
    final nipCtrl = TextEditingController(text: existing?['nip']?.toString() ?? '');
    final wilayahCtrl = TextEditingController(text: existing?['wilayah']?.toString() ?? 'Kecamatan Lembeyan');
    final kiosCtrl = TextEditingController(text: existing?['kiosName']?.toString() ?? '');
    String selectedRole = existing?['role']?.toString() ?? 'PPL';
    if (!['ADMIN_DINAS', 'PPL', 'POKTAN', 'KIOS'].contains(selectedRole)) {
      selectedRole = 'PPL';
    }
    String? selectedPoktanId = existing?['poktanId']?.toString();
    if (selectedPoktanId != null && !_poktanList.any((p) => p['id']?.toString() == selectedPoktanId)) {
      selectedPoktanId = null;
    }

    bool obscurePass = true;
    bool submitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isEdit ? 'Edit & Reset Sandi Pengguna' : 'Tambah Akun Petugas Baru',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5, color: AppColors.textMain),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isEdit
                        ? 'Perubahan tersimpan langsung ke database Neon PostgreSQL.'
                        : 'Akun baru langsung aktif untuk login di Web & Aplikasi Android.',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 16),

                  DropdownButtonFormField<String>(
                    value: selectedRole,
                    decoration: _inputDeco('Peran / Hak Akses (Role)'),
                    items: const [
                      DropdownMenuItem(value: 'ADMIN_DINAS', child: Text('Admin Dinas / Koordinator BPP')),
                      DropdownMenuItem(value: 'PPL', child: Text('Penyuluh Lapangan (PPL)')),
                      DropdownMenuItem(value: 'POKTAN', child: Text('Pengurus Kelompok Tani (Poktan)')),
                      DropdownMenuItem(value: 'KIOS', child: Text('Kios Pupuk Lengkap (KPL)')),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => selectedRole = v);
                    },
                  ),
                  const SizedBox(height: 12),

                  TextField(
                    controller: usernameCtrl,
                    enabled: existing?['username']?.toString() != 'admin',
                    decoration: _inputDeco('Username Login (tanpa spasi)', hint: 'contoh: ppl_kediren'),
                  ),
                  const SizedBox(height: 12),

                  TextField(
                    controller: nameCtrl,
                    decoration: _inputDeco('Nama Lengkap & Gelar', hint: 'contoh: Budi Santoso, S.P'),
                  ),
                  const SizedBox(height: 12),

                  TextField(
                    controller: passwordCtrl,
                    obscureText: obscurePass,
                    decoration: _inputDeco(
                      isEdit ? 'Kata Sandi Baru (Kosongkan jika tidak diubah)' : 'Kata Sandi Login',
                      hint: isEdit ? 'Isi hanya untuk reset password' : 'Default 123456 jika dikosongkan',
                      suffix: IconButton(
                        icon: Icon(obscurePass ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20),
                        onPressed: () => setModalState(() => obscurePass = !obscurePass),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  if (selectedRole == 'KIOS') ...[
                    TextField(
                      controller: kiosCtrl,
                      decoration: _inputDeco('Nama Kios Resmi (KPL)', hint: 'contoh: CV. BUMI SUBUR'),
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (selectedRole == 'POKTAN' && _poktanList.isNotEmpty) ...[
                    DropdownButtonFormField<String?>(
                      value: selectedPoktanId,
                      isExpanded: true,
                      decoration: _inputDeco('Kelompok Tani (Poktan)'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('— Pilih Poktan (Opsional) —')),
                        ..._poktanList.map((p) => DropdownMenuItem<String?>(
                              value: p['id']?.toString(),
                              child: Text('${p['nama']} (${p['desa'] ?? '-'})', overflow: TextOverflow.ellipsis),
                            )),
                      ],
                      onChanged: (v) => setModalState(() => selectedPoktanId = v),
                    ),
                    const SizedBox(height: 12),
                  ],

                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: _inputDeco('No. HP / WA', hint: '08xxx'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: nipCtrl,
                          decoration: _inputDeco('NIP / ID (Opsional)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  TextField(
                    controller: wilayahCtrl,
                    decoration: _inputDeco('Wilayah Tugas / Desa', hint: 'Kecamatan Lembeyan'),
                  ),
                  const SizedBox(height: 18),

                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: submitting
                          ? null
                          : () async {
                              final uName = usernameCtrl.text.trim();
                              final fullName = nameCtrl.text.trim();
                              if (uName.isEmpty || fullName.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Username dan Nama Lengkap wajib diisi.'),
                                    backgroundColor: AppColors.danger,
                                  ),
                                );
                                return;
                              }

                              setModalState(() => submitting = true);
                              try {
                                final payload = <String, dynamic>{
                                  if (isEdit) 'id': existing['id'],
                                  'username': uName,
                                  'name': fullName,
                                  'role': selectedRole,
                                  'phone': phoneCtrl.text.trim(),
                                  'nip': nipCtrl.text.trim(),
                                  'wilayah': wilayahCtrl.text.trim().isEmpty
                                      ? 'Kecamatan Lembeyan'
                                      : wilayahCtrl.text.trim(),
                                  'kiosName': selectedRole == 'KIOS' ? kiosCtrl.text.trim() : null,
                                  'poktanId': selectedRole == 'POKTAN' ? selectedPoktanId : null,
                                  if (passwordCtrl.text.trim().isNotEmpty) 'password': passwordCtrl.text.trim(),
                                };

                                final res = isEdit
                                    ? await ApiClient.instance.patch('/users', data: payload)
                                    : await ApiClient.instance.post('/users', data: payload);

                                if (res.data?['success'] == true) {
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  await _fetchAll();
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(isEdit
                                            ? 'Data akun "$fullName" berhasil diperbarui.'
                                            : 'Akun "$fullName" (@$uName) berhasil ditambahkan ke Neon!'),
                                        backgroundColor: AppColors.primary,
                                      ),
                                    );
                                  }
                                } else {
                                  throw Exception(res.data?['error'] ?? 'Gagal menyimpan akun.');
                                }
                              } on DioException catch (e) {
                                final msg = e.response?.data is Map
                                    ? (e.response?.data['error'] ?? e.message)
                                    : e.message;
                                setModalState(() => submitting = false);
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('$msg'), backgroundColor: AppColors.danger),
                                  );
                                }
                              } catch (e) {
                                setModalState(() => submitting = false);
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('$e'), backgroundColor: AppColors.danger),
                                  );
                                }
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryDark,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.save_rounded),
                      label: Text(
                        submitting
                            ? 'Menyimpan...'
                            : (isEdit ? 'Simpan Perubahan' : 'Buat Akun Pengguna'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmDeleteUser(Map<String, dynamic> user) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Hapus Akun Pengguna?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Text(
          'Hapus akun "${user['name']}" (@${user['username']}) dari database Neon PostgreSQL? Tindakan ini tidak dapat dibatalkan.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus Permanen'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final res = await ApiClient.instance.delete('/users', queryParameters: {'id': user['id']});
      if (res.data?['success'] == true) {
        await _fetchAll();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(res.data?['message'] ?? 'Akun dihapus.'), backgroundColor: AppColors.primary),
          );
        }
      }
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? (e.response?.data['error'] ?? e.message) : e.message;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$msg'), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  InputDecoration _inputDeco(String label, {String? hint, Widget? suffix}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixIcon: suffix,
      isDense: true,
      filled: true,
      fillColor: AppColors.background,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.primary, width: 1.5)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleUsers = _filteredUsers;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Manajemen User & Akses', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _fetchAll),
        ],
      ),
      floatingActionButton: _isAdmin
          ? FloatingActionButton.extended(
              onPressed: () => _openUserForm(),
              backgroundColor: AppColors.primaryDark,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Tambah User', style: TextStyle(fontWeight: FontWeight.bold)),
            )
          : null,
      body: Column(
        children: [
          if (!_isAdmin)
            Container(
              width: double.infinity,
              color: AppColors.accentAmberBg,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: const Row(
                children: [
                  Icon(Icons.lock_outline, color: AppColors.accentAmber, size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Mode Lihat: Hanya Admin Dinas BPP yang dapat menambah, mengubah, atau menghapus akun petugas.',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.textMain),
                    ),
                  ),
                ],
              ),
            ),

          // Search + Role Filter Chips
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              children: [
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Cari nama, username, wilayah, atau kios...',
                    hintStyle: const TextStyle(fontSize: 13),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.background,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _roleFilters.map((opt) {
                      final active = _selectedRole == opt['value'];
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            opt['label']!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: active ? Colors.white : AppColors.textMain,
                            ),
                          ),
                          selected: active,
                          selectedColor: AppColors.primary,
                          backgroundColor: AppColors.background,
                          onSelected: (_) {
                            setState(() => _selectedRole = opt['value']!);
                            _fetchAll();
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
                : _errorMessage != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.cloud_off, size: 48, color: AppColors.textMuted),
                              const SizedBox(height: 10),
                              Text(_errorMessage!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted)),
                              const SizedBox(height: 14),
                              ElevatedButton(
                                onPressed: _fetchAll,
                                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                                child: const Text('Coba Lagi'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : visibleUsers.isEmpty
                        ? const Center(
                            child: Text('Tidak ada akun petugas yang cocok.', style: TextStyle(color: AppColors.textMuted)),
                          )
                        : RefreshIndicator(
                            onRefresh: _fetchAll,
                            child: ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
                              itemCount: visibleUsers.length,
                              itemBuilder: (ctx, i) {
                                final u = visibleUsers[i];
                                final role = u['role']?.toString() ?? 'PPL';
                                final color = _roleColor(role);
                                final username = u['username']?.toString() ?? '-';
                                final isMainAdmin = username == 'admin';
                                final kiosName = u['kiosName']?.toString();
                                final wilayah = u['wilayah']?.toString();
                                final phone = u['phone']?.toString();

                                return Card(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  elevation: 0,
                                  color: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    side: const BorderSide(color: AppColors.border),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            CircleAvatar(
                                              radius: 20,
                                              backgroundColor: color.withAlpha(28),
                                              child: Text(
                                                (u['name']?.toString().isNotEmpty == true)
                                                    ? u['name'].toString().substring(0, 1).toUpperCase()
                                                    : 'U',
                                                style: TextStyle(fontWeight: FontWeight.bold, color: color),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    u['name']?.toString() ?? '-',
                                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textMain),
                                                  ),
                                                  Text(
                                                    '@$username',
                                                    style: const TextStyle(fontSize: 11.5, color: AppColors.primaryDark, fontWeight: FontWeight.w600),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                              decoration: BoxDecoration(
                                                color: color.withAlpha(25),
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                _roleLabel(role),
                                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 10),
                                        Wrap(
                                          spacing: 12,
                                          runSpacing: 4,
                                          children: [
                                            if (kiosName != null && kiosName.isNotEmpty)
                                              _infoChip(Icons.storefront_outlined, kiosName),
                                            if (wilayah != null && wilayah.isNotEmpty)
                                              _infoChip(Icons.location_on_outlined, wilayah),
                                            if (phone != null && phone.isNotEmpty)
                                              _infoChip(Icons.phone_outlined, phone),
                                          ],
                                        ),
                                        if (_isAdmin) ...[
                                          const Divider(height: 18),
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.end,
                                            children: [
                                              OutlinedButton.icon(
                                                onPressed: () => _openUserForm(existing: u),
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor: AppColors.primaryDark,
                                                  side: const BorderSide(color: AppColors.primaryBorder),
                                                  visualDensity: VisualDensity.compact,
                                                ),
                                                icon: const Icon(Icons.edit_outlined, size: 16),
                                                label: const Text('Edit / Sandi', style: TextStyle(fontSize: 12)),
                                              ),
                                              const SizedBox(width: 8),
                                              if (isMainAdmin)
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                  decoration: BoxDecoration(
                                                    color: AppColors.background,
                                                    borderRadius: BorderRadius.circular(8),
                                                    border: Border.all(color: AppColors.border),
                                                  ),
                                                  child: const Row(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Icon(Icons.shield_outlined, size: 14, color: AppColors.textMuted),
                                                      SizedBox(width: 4),
                                                      Text('Akun Utama', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                                                    ],
                                                  ),
                                                )
                                              else
                                                OutlinedButton.icon(
                                                  onPressed: () => _confirmDeleteUser(u),
                                                  style: OutlinedButton.styleFrom(
                                                    foregroundColor: AppColors.danger,
                                                    side: BorderSide(color: AppColors.danger.withAlpha(120)),
                                                    visualDensity: VisualDensity.compact,
                                                  ),
                                                  icon: const Icon(Icons.delete_outline, size: 16),
                                                  label: const Text('Hapus', style: TextStyle(fontSize: 12)),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }

  Widget _infoChip(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: AppColors.textMuted),
        const SizedBox(width: 4),
        Text(text, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
      ],
    );
  }
}
