import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';

class HargaKomoditasScreen extends StatelessWidget {
  const HargaKomoditasScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> komoditasList = [
      {
        'nama': 'Gabah Kering Panen (GKP)',
        'harga': 'Rp 6.850 / kg',
        'perubahan': '+ Rp 50',
        'status': 'Naik',
        'warna': AppColors.success,
        'icon': Icons.grain,
        'catatan': 'Harga rata-rata tingkat petani wilayah Lembeyan',
      },
      {
        'nama': 'Gabah Kering Giling (GKG)',
        'harga': 'Rp 7.600 / kg',
        'perubahan': 'Stabil',
        'status': 'Stabil',
        'warna': AppColors.accentAmber,
        'icon': Icons.agriculture,
        'catatan': 'Siap giling kadar air 14% di penggilingan padi',
      },
      {
        'nama': 'Beras Medium Lokal',
        'harga': 'Rp 13.500 / kg',
        'perubahan': '- Rp 100',
        'status': 'Turun',
        'warna': AppColors.danger,
        'icon': Icons.inventory_2_outlined,
        'catatan': 'Harga pasar eceran Lembeyan & Kawedanan',
      },
      {
        'nama': 'Jagung Pipil Kering',
        'harga': 'Rp 5.400 / kg',
        'perubahan': '+ Rp 150',
        'status': 'Naik',
        'warna': AppColors.success,
        'icon': Icons.eco,
        'catatan': 'Permintaan pakan ternak tinggi',
      },
      {
        'nama': 'Kedelai Lokal (Anjasmoro)',
        'harga': 'Rp 10.800 / kg',
        'perubahan': 'Stabil',
        'status': 'Stabil',
        'warna': AppColors.accentAmber,
        'icon': Icons.spa,
        'catatan': 'Kualitas bagus bahan baku tahu tempe Magetan',
      },
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Info Harga Pasar Komoditas', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Banner Tanggal & Wilayah
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF047857), Color(0xFF10B981)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Row(
              children: [
                Icon(Icons.trending_up, color: Colors.white, size: 32),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pasar Komoditas BPP Lembeyan',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Update harian tingkat pedagang & penggilingan padi Magetan',
                        style: TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
          const Text('Daftar Komoditas Pertanian', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textMain)),
          const SizedBox(height: 10),

          ...komoditasList.map((k) => Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(6),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primarySurface,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(k['icon'] as IconData, color: AppColors.primaryDark, size: 22),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(k['nama'] as String, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textMain)),
                          const SizedBox(height: 2),
                          Text(k['catatan'] as String, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(k['harga'] as String, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.primaryDark)),
                        const SizedBox(height: 2),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: (k['warna'] as Color).withAlpha(30),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            k['perubahan'] as String,
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: k['warna'] as Color),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              )),

          const SizedBox(height: 16),
          // Tips Pemasaran
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.accentAmberBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.accentAmber.withAlpha(100)),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lightbulb_outline, color: AppColors.accentAmber, size: 22),
                SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Tips Penjualan Gabah Lembeyan', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.accentAmber)),
                      SizedBox(height: 4),
                      Text(
                        'Pastikan kadar air gabah kering panen diukur dengan grain moisture meter sebelum transaksi agar harga tidak dipotong oleh tengkulak.',
                        style: TextStyle(fontSize: 11, color: AppColors.textMain),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
