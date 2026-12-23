import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'buyer_home_screen.dart' as buyer;
import 'seller_home_screen.dart';
import 'seller_auth_screen.dart';
import 'seller_local_store.dart';
import 'buyer_auth_screen.dart';
import 'buyer_account_store.dart';
import 'buyer_pages.dart' show BuyerLocalStore;

import 'admin_screen.dart';
import 'rmm_admin.dart';
import 'rmm_ajukan_warung.dart';

// RMM admin v1. Satu konfigurasi publik, dua sesi terpisah.
const _rmmProjectUrl = 'https://libpepmirbdcvsvihvmi.supabase.co';
const _rmmPublishableKey = 'sb_publishable_Dg1Z5P9l0X-QIPNIoyIT8Q_-073MlMI';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: _rmmProjectUrl,
    publishableKey: _rmmPublishableKey,
  );

  runApp(const RadarMaduraApp());
  unawaited(_testSupabaseConnection());
}

// Read-only connectivity test. Does not change local app data.
Future<void> _testSupabaseConnection() async {
  try {
    final rows = await Supabase.instance.client
        .from('categories')
        .select('name')
        .order('name')
        .timeout(const Duration(seconds: 15));

    debugPrint('RMM SUPABASE: Connected. ${rows.length} kategori terbaca.');
    for (final row in rows) {
      debugPrint('RMM KATEGORI: ${row['name']}');
    }
  } catch (error) {
    debugPrint('RMM SUPABASE: Tes koneksi gagal: $error');
  }
}

class RadarMaduraApp extends StatelessWidget {
  const RadarMaduraApp({super.key});

  static const Color navy = Color(0xFF00336F);
  static const Color darkBlue = Color(0xFF174A91);
  static const Color red = Color(0xFFB90B21);
  static const Color yellow = Color(0xFFFFDF95);
  static const Color background = Color(0xFFF9F9FF);
  static const Color textDark = Color(0xFF131C2A);
  static const Color textSecondary = Color(0xFF737782);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RADAR MADURA MART',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: background,
        colorScheme: ColorScheme.fromSeed(
          seedColor: navy,
          primary: navy,
          secondary: red,
        ),
        fontFamily: 'sans-serif',
      ),
      home: const RoleSelectionScreen(),
    );
  }
}

// ============================================================
// ROLE SELECTION
// ============================================================

enum UserRole { buyer, seller }

class RoleSelectionScreen extends StatefulWidget {
  const RoleSelectionScreen({super.key});

  @override
  State<RoleSelectionScreen> createState() => _RoleSelectionScreenState();
}

class _RoleSelectionScreenState extends State<RoleSelectionScreen> {
  UserRole? selectedRole;

  void continueToLogin() {
    if (selectedRole == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih peran kamu terlebih dahulu.')),
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DemoLoginScreen(role: selectedRole!)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: RadarMaduraApp.navy,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: const Icon(
                      Icons.storefront_rounded,
                      color: Colors.white,
                      size: 27,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'RADAR MADURA',
                          style: TextStyle(
                            color: RadarMaduraApp.navy,
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'MART',
                          style: TextStyle(
                            color: RadarMaduraApp.red,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 40),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: RadarMaduraApp.navy.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: const Text(
                  '👋 SELAMAT DATANG',
                  style: TextStyle(
                    color: RadarMaduraApp.navy,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Mulai dari\nperan kamu.',
                style: TextStyle(
                  color: RadarMaduraApp.textDark,
                  fontSize: 35,
                  height: 1.15,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Belanja kebutuhan harian atau kelola warung '
                'dengan lebih mudah bersama RADAR MADURA MART.',
                style: TextStyle(
                  color: RadarMaduraApp.textSecondary,
                  fontSize: 14,
                  height: 1.7,
                ),
              ),
              const SizedBox(height: 30),
              const Text(
                'KAMU INGIN BERGABUNG SEBAGAI?',
                style: TextStyle(
                  color: RadarMaduraApp.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 16),
              RoleCard(
                title: 'Saya Pembeli',
                subtitle: 'Temukan kebutuhan harian dari warung terdekat.',
                icon: Icons.shopping_basket_rounded,
                accentColor: RadarMaduraApp.navy,
                badge: 'BELANJA MUDAH',
                isSelected: selectedRole == UserRole.buyer,
                onTap: () {
                  setState(() => selectedRole = UserRole.buyer);
                },
              ),
              const SizedBox(height: 14),
              RoleCard(
                title: 'Saya Pemilik Warung',
                subtitle: 'Kelola produk, pesanan, stok, dan penjualan.',
                icon: Icons.storefront_rounded,
                accentColor: RadarMaduraApp.red,
                badge: 'MITRA WARUNG',
                isSelected: selectedRole == UserRole.seller,
                onTap: () {
                  setState(() => selectedRole = UserRole.seller);
                },
              ),
              const SizedBox(height: 26),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton(
                  onPressed: continueToLogin,
                  style: FilledButton.styleFrom(
                    backgroundColor: RadarMaduraApp.navy,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Lanjutkan',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      SizedBox(width: 10),
                      Icon(Icons.arrow_forward_rounded),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Center(
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => AdminScreen(
                        api: AdminServer(_rmmProjectUrl, _rmmPublishableKey),
                      ),
                    ),
                  ),
                  icon: const Icon(
                    Icons.admin_panel_settings_outlined,
                    size: 19,
                  ),
                  label: const Text('Masuk sebagai admin'),
                ),
              ),
              const SizedBox(height: 8),
              const Center(
                child: Text(
                  'Mudah, praktis, dan dekat denganmu',
                  style: TextStyle(
                    color: RadarMaduraApp.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RoleCard extends StatelessWidget {
  const RoleCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.badge,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final String badge;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? accentColor : const Color(0xFFE0E5EC),
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, color: accentColor, size: 28),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      badge,
                      style: TextStyle(
                        color: accentColor,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      style: const TextStyle(
                        color: RadarMaduraApp.textDark,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: RadarMaduraApp.textSecondary,
                        fontSize: 11,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                isSelected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                color: isSelected ? accentColor : const Color(0xFFB8C0CC),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// DEMO LOGIN
// ============================================================

class DemoLoginScreen extends StatefulWidget {
  const DemoLoginScreen({super.key, required this.role});
  final UserRole role;
  @override
  State<DemoLoginScreen> createState() => _DemoLoginScreenState();
}

class _DemoLoginScreenState extends State<DemoLoginScreen> {
  bool loading = true;
  bool loggedIn = false;
  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final ok = widget.role == UserRole.buyer
        ? await BuyerAccountStore.restoreSession()
        : await SellerLocalStore.restoreSession();
    if (ok && widget.role == UserRole.buyer) {
      final account = await BuyerAccountStore.current();
      BuyerLocalStore.name = account?['name'] ?? 'Sobat Madura';
      BuyerLocalStore.phone = account?['phone'] ?? '';
      BuyerLocalStore.address = await BuyerAccountStore.getAddress();
      await BuyerLocalStore.loadAccountData();
    }
    if (mounted)
      setState(() {
        loading = false;
        loggedIn = ok;
      });
  }

  @override
  Widget build(BuildContext context) {
    if (loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (loggedIn)
      return widget.role == UserRole.buyer
          ? const buyer.BuyerHomeScreen()
          : const SellerHomeScreen();
    if (widget.role == UserRole.buyer) {
      return BuyerAuthScreen(
        onSuccess: () {
          if (mounted) setState(() => loggedIn = true);
        },
      );
    }
    return SellerAuthScreen(
      // RMM pengajuan akun v1.
      onApply: () => Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => AjukanWarungScreen(
            kirim: LayananAjuan(
              () => SupabaseClient(_rmmProjectUrl, _rmmPublishableKey),
            ).kirim,
          ),
        ),
      ),
      onSuccess: () {
        if (mounted) setState(() => loggedIn = true);
      },
    );
  }
}

// ============================================================
// BUYER HOME
// ============================================================

class BuyerProduct {
  const BuyerProduct({
    required this.name,
    required this.store,
    required this.price,
    required this.badge,
    required this.icon,
  });

  final String name;
  final String store;
  final int price;
  final String badge;
  final IconData icon;
}

class BuyerHomeScreen extends StatefulWidget {
  const BuyerHomeScreen({super.key});

  @override
  State<BuyerHomeScreen> createState() => _BuyerHomeScreenState();
}

class _BuyerHomeScreenState extends State<BuyerHomeScreen> {
  int selectedTab = 0;
  int cartCount = 0;

  final TextEditingController searchController = TextEditingController();

  final List<BuyerProduct> products = const [
    BuyerProduct(
      name: 'Beras Premium 5 kg',
      store: 'Warung Berkah',
      price: 72000,
      badge: 'Pilihan Warung',
      icon: Icons.rice_bowl_rounded,
    ),
    BuyerProduct(
      name: 'Minyak Goreng SunCo 2L',
      store: 'Warung Mayzi',
      price: 37000,
      badge: 'Sisa 18 Pouch',
      icon: Icons.water_drop_rounded,
    ),
    BuyerProduct(
      name: 'Telur Ayam Negeri Fresh (1 kg)',
      store: 'Berkah Jaya',
      price: 28000,
      badge: 'Harga Hari Ini',
      icon: Icons.egg_alt_rounded,
    ),
    BuyerProduct(
      name: 'Air Galon Le Minerale 15L',
      store: 'Warung Mayzi',
      price: 20000,
      badge: 'Tukar Galon',
      icon: Icons.local_drink_rounded,
    ),
    BuyerProduct(
      name: 'Indomie Goreng Spesial 85g',
      store: 'Warung Al-Ikhlas',
      price: 3100,
      badge: 'Diskon Rp 400',
      icon: Icons.ramen_dining_rounded,
    ),
    BuyerProduct(
      name: 'Kopi Kapal Api Spesial Mix',
      store: 'Warung Mayzi',
      price: 15000,
      badge: '1 Renteng',
      icon: Icons.coffee_rounded,
    ),
  ];

  final List<Map<String, dynamic>> categories = const [
    {
      'name': 'Sembako',
      'icon': Icons.rice_bowl_rounded,
      'color': Color(0xFFFFF0D0),
    },
    {
      'name': 'Minyak',
      'icon': Icons.water_drop_rounded,
      'color': Color(0xFFFFE5D9),
    },
    {
      'name': 'Telur',
      'icon': Icons.egg_alt_rounded,
      'color': Color(0xFFFFF2C2),
    },
    {
      'name': 'Minuman',
      'icon': Icons.local_drink_rounded,
      'color': Color(0xFFDDF1FF),
    },
    {
      'name': 'Mi Instan',
      'icon': Icons.ramen_dining_rounded,
      'color': Color(0xFFFFE0E0),
    },
    {'name': 'Kopi', 'icon': Icons.coffee_rounded, 'color': Color(0xFFEDE0D4)},
  ];

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  String rupiah(int amount) {
    final digits = amount.toString();
    final result = StringBuffer();

    for (int i = 0; i < digits.length; i++) {
      result.write(digits[i]);
      final remaining = digits.length - i - 1;
      if (remaining > 0 && remaining % 3 == 0) {
        result.write('.');
      }
    }

    return 'Rp $result';
  }

  void message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void selectTab(int index) {
    setState(() => selectedTab = index);

    if (index != 0) {
      const labels = ['Beranda', 'Cari', 'Pesanan', 'Keranjang', 'Profil'];
      message('Menu ${labels[index]} belum diimplementasikan.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RadarMaduraApp.background,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: buildHeader()),
            SliverToBoxAdapter(child: buildGreeting()),
            SliverToBoxAdapter(child: buildSearch()),
            SliverToBoxAdapter(child: buildPromo()),
            SliverToBoxAdapter(child: buildCategories()),
            SliverToBoxAdapter(child: buildProductHeading()),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 150),
              sliver: SliverGrid(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => buildProductCard(products[index]),
                  childCount: products.length,
                ),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  mainAxisExtent: 270,
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        height: 68,
        backgroundColor: Colors.white,
        selectedIndex: selectedTab,
        onDestinationSelected: selectTab,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.store_rounded),
            label: 'Beranda',
          ),
          NavigationDestination(
            icon: Icon(Icons.search_rounded),
            label: 'Cari',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_rounded),
            label: 'Pesanan',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_bag_outlined),
            label: 'Keranjang',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_circle_outlined),
            label: 'Profil',
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: cartCount > 0
          ? Padding(
              padding: const EdgeInsets.only(bottom: 68),
              child: FloatingActionButton.extended(
                backgroundColor: RadarMaduraApp.navy,
                foregroundColor: Colors.white,
                onPressed: () => message(
                  'Keranjang berisi $cartCount barang. '
                  'Halaman keranjang akan dibuat berikutnya.',
                ),
                icon: const Icon(Icons.shopping_bag_rounded),
                label: Text('$cartCount barang di keranjang'),
              ),
            )
          : null,
    );
  }

  Widget buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: RadarMaduraApp.navy,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.storefront_rounded,
              color: RadarMaduraApp.yellow,
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'RADAR MADURA',
                  style: TextStyle(
                    color: RadarMaduraApp.navy,
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  'MART • 24 Jam',
                  style: TextStyle(
                    color: RadarMaduraApp.red,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => message('Notifikasi belum tersedia.'),
            icon: const Icon(Icons.notifications_none_rounded),
          ),
          Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                onPressed: () => selectTab(3),
                icon: const Icon(Icons.shopping_cart_outlined),
              ),
              if (cartCount > 0)
                Positioned(
                  top: 3,
                  right: 0,
                  child: CircleAvatar(
                    radius: 9,
                    backgroundColor: RadarMaduraApp.red,
                    child: Text(
                      '$cartCount',
                      style: const TextStyle(color: Colors.white, fontSize: 10),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget buildGreeting() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Halo, Sobat Madura 👋',
            style: TextStyle(
              color: RadarMaduraApp.navy,
              fontSize: 21,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Mau belanja sembako apa hari ini di RADAR MART?',
            style: TextStyle(color: RadarMaduraApp.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 15),
          Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => message('Pemilihan alamat akan dibuat berikutnya.'),
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.location_on_rounded, color: RadarMaduraApp.navy),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'LOKASI KIRIM',
                            style: TextStyle(
                              color: RadarMaduraApp.textSecondary,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Pilih alamat pengiriman',
                            style: TextStyle(
                              color: RadarMaduraApp.textDark,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      'Ubah  ›',
                      style: TextStyle(
                        color: RadarMaduraApp.navy,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildSearch() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: searchController,
              onSubmitted: (value) {
                if (value.trim().isNotEmpty) {
                  message('Pencarian "$value" akan dikembangkan berikutnya.');
                }
              },
              decoration: InputDecoration(
                hintText: 'Cari beras, telur, galon, mi...',
                hintStyle: const TextStyle(fontSize: 12),
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(13),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 48,
            width: 48,
            child: FilledButton(
              onPressed: () => message('Scan barcode belum tersedia.'),
              style: FilledButton.styleFrom(
                backgroundColor: RadarMaduraApp.navy,
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              child: const Icon(Icons.qr_code_scanner_rounded),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildPromo() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [
              RadarMaduraApp.navy,
              RadarMaduraApp.darkBlue,
              Color(0xFF001A40),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _badge('🚚 KILAT 15 MENIT', RadarMaduraApp.red, false),
                _badge('Diskon 10%', RadarMaduraApp.yellow, true),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Belanja Dekat, Antar Cepat Warung Tretan!',
              style: TextStyle(
                color: Colors.white,
                fontSize: 19,
                height: 1.25,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Belanja kebutuhan harian dari warung terdekat.',
              style: TextStyle(
                color: Color(0xFFD7E2FF),
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            const Row(
              children: [
                Icon(Icons.bolt_rounded, color: RadarMaduraApp.yellow),
                SizedBox(width: 6),
                Text(
                  'Praktis • Dekat • Hemat',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String label, Color color, bool darkText) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: darkText ? const Color(0xFF251A00) : Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget buildCategories() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(
                child: Text(
                  'Kategori Belanja',
                  style: TextStyle(
                    color: RadarMaduraApp.textDark,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'Lengkap 24 Jam',
                style: TextStyle(
                  color: RadarMaduraApp.navy,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: categories.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              mainAxisExtent: 94,
            ),
            itemBuilder: (context, index) {
              final category = categories[index];
              return InkWell(
                borderRadius: BorderRadius.circular(15),
                onTap: () => message('Kategori ${category['name']} dipilih.'),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 45,
                        height: 45,
                        decoration: BoxDecoration(
                          color: category['color'] as Color,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(
                          category['icon'] as IconData,
                          color: RadarMaduraApp.navy,
                          size: 25,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        category['name'] as String,
                        style: const TextStyle(
                          color: RadarMaduraApp.textDark,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget buildProductHeading() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Rekomendasi Warung',
              style: TextStyle(
                color: RadarMaduraApp.textDark,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Text(
            'Lihat semua  ›',
            style: TextStyle(
              color: RadarMaduraApp.navy,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget buildProductCard(BuyerProduct product) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.035),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              Container(
                height: 105,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: const Color(0xFFF0F3FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(product.icon, size: 42, color: RadarMaduraApp.navy),
              ),
              Positioned(
                top: 7,
                left: 7,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF0C2),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    product.badge,
                    style: const TextStyle(
                      color: Color(0xFF654600),
                      fontSize: 8,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            product.store,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: RadarMaduraApp.textSecondary,
              fontSize: 10,
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: Text(
              product.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: RadarMaduraApp.textDark,
                fontSize: 12,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            rupiah(product.price),
            style: const TextStyle(
              color: RadarMaduraApp.navy,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 34,
            child: FilledButton.icon(
              onPressed: () {
                setState(() => cartCount++);
                message('${product.name} ditambahkan ke keranjang.');
              },
              style: FilledButton.styleFrom(
                backgroundColor: RadarMaduraApp.navy,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              icon: const Icon(Icons.add_shopping_cart, size: 15),
              label: const Text(
                '+ Keranjang',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
