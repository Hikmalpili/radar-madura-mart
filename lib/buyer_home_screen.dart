import 'rmm_warung.dart';

import 'package:flutter/material.dart';

import 'buyer_pages.dart';
import 'buyer_account_store.dart';
import 'rmm_realtime.dart';

const Color radarNavy = Color(0xFF00336F);
const Color radarRed = Color(0xFFB90B21);
const Color radarBackground = Color.fromRGBO(249, 249, 255, 1);
const Color radarText = Color(0xFF131C2A);
const Color radarMuted = Color(0xFF737782);

class BuyerHomeScreen extends StatefulWidget {
  const BuyerHomeScreen({super.key});

  @override
  State<BuyerHomeScreen> createState() => _BuyerHomeScreenState();
}

class _BuyerHomeScreenState extends State<BuyerHomeScreen> {
  int selectedTab = 0;
  int get cartCount => BuyerLocalStore.totalQuantity;
  final TextEditingController searchController = TextEditingController();

  List<Map<String, dynamic>> products = [];
  bool loading = true;
  int _catalogGeneration = 0;
  String? loadError;
  RmmInbox? _inbox;
  RmmShop? get picked => BuyerLocalStore.shops[BuyerLocalStore.selectedStore];
  RmmRealtime? _live;
  int? _visibleSection;
  String? _session;

  @override
  void initState() {
    super.initState();
    final account = BuyerAccountStore.activeAccountId;
    _session = account;
    BuyerLocalStore.setCatalog([]);
    BuyerLocalStore.catalogRevision.addListener(_syncCatalog);
    _loadCatalog();
    if (account != null) {
      _inbox = RmmInbox(
        account,
        onNew: (notice) {
          if (_active && _visibleSection != 5) showMessage(notice.summary);
        },
      )..addListener(_onInbox);
      _inbox!.refresh();
      _live = RmmRealtime(accountId: account, seller: false, onChange: _onLive)
        ..start();
    }
  }

  bool get _active =>
      mounted &&
      _session != null &&
      BuyerAccountStore.activeAccountId == _session;

  Future<void> _onLive(Set<RmmChange> changes) async {
    if (!_active) return;
    await Future.wait([
      if (changes.contains(RmmChange.catalog)) _loadCatalog(quiet: true),
      if (changes.contains(RmmChange.orders)) _loadOrders(),
    ]);
  }

  void _onInbox() {
    if (_active) setState(() {});
  }

  Future<void> _loadOrders() async {
    await Future.wait([
      BuyerLocalStore.refreshStatuses(),
      if (_inbox != null) _inbox!.refresh(),
    ]);
    if (_active && _inbox?.failed == true) {
      throw StateError('Notifikasi gagal dimuat.');
    }
  }

  void _syncCatalog() {
    if (!_active) return;
    setState(() {
      products = BuyerLocalStore.catalog;
      loadError = null;
      categories.removeRange(3, categories.length);
      for (final name in BuyerLocalStore.categoryNames.values) {
        if (!categories.any((c) => c['name'] == name)) {
          categories.add({
            'name': name,
            'icon': Icons.shopping_basket_outlined,
            'color': const Color(0xFFFFF0D0),
          });
        }
      }
    });
  }

  Future<void> _loadCatalog({bool quiet = false}) async {
    if (!_active) return;
    final generation = ++_catalogGeneration;
    if (!quiet) {
      setState(() {
        loading = true;
        loadError = null;
      });
    }
    try {
      await BuyerLocalStore.refreshCatalog();
    } catch (e) {
      if (_active && generation == _catalogGeneration) {
        if (!quiet || products.isEmpty) {
          setState(() => loadError = 'Gagal memuat katalog: $e');
        }
        if (quiet) rethrow;
      }
    } finally {
      if (_active && generation == _catalogGeneration && loading) {
        setState(() => loading = false);
      }
    }
  }

  // Tiga kategori utama memakai ikon lama; kategori lain ditambahkan dari database.
  final List<Map<String, dynamic>> categories = [
    {
      'name': 'Sembako',
      'icon': Icons.rice_bowl_rounded,
      'color': Color(0xFFFFF0D0),
    },
    {
      'name': 'Minuman',
      'icon': Icons.local_drink_rounded,
      'color': Color(0xFFDDF1FF),
    },
    {
      'name': 'Rokok',
      'icon': Icons.smoking_rooms_rounded,
      'color': Color(0xFFEDE0D4),
    },
  ];

  Future<void> _chooseNearbyStore() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ValueListenableBuilder<int>(
          valueListenable: BuyerLocalStore.catalogRevision,
          builder: (_, _, _) => SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Pilih Warung',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Warung buka diurutkan dari yang terdekat. Jarak dihitung garis lurus dari pin alamat kirim.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    leading: const Icon(Icons.storefront),
                    title: const Text('Semua Warung'),
                    onTap: () => Navigator.pop(ctx, '__all__'),
                  ),
                  for (final shop in BuyerLocalStore.shops.values)
                    ListTile(
                      leading: Icon(
                        Icons.store_outlined,
                        color: shop.open ? radarNavy : radarMuted,
                      ),
                      title: Text(shop.name),
                      subtitle: Text(
                        shop.open
                            ? 'Buka • ${products.where((p) => p['storeId'] == shop.id).length} produk\n${shop.delivery}'
                            : 'Tutup • Belum menerima pesanan${shop.quoted ? '\n${shop.delivery}' : ''}',
                      ),
                      enabled: shop.open,
                      trailing: BuyerLocalStore.selectedStore == shop.id
                          ? const Icon(Icons.check_circle, color: radarNavy)
                          : null,
                      onTap: shop.open
                          ? () => Navigator.pop(ctx, shop.id)
                          : null,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (choice == null) return;
    await BuyerLocalStore.chooseStore(choice == '__all__' ? null : choice);
    if (mounted) setState(() {});
  }

  List<Map<String, dynamic>> get shownProducts =>
      BuyerLocalStore.selectedStore == null
      ? products
      : products
            .where((p) => p['storeId'] == BuyerLocalStore.selectedStore)
            .toList();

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

  @override
  void dispose() {
    _inbox?.dispose();
    _live?.close();
    BuyerLocalStore.catalogRevision.removeListener(_syncCatalog);
    searchController.dispose();
    super.dispose();
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: radarBackground,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            await Future.wait([
              _loadCatalog(),
              if (_inbox != null) _inbox!.refresh(),
            ]);
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: buildHeader()),
              SliverToBoxAdapter(child: buildGreeting()),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: OutlinedButton.icon(
                    onPressed: _chooseNearbyStore,
                    icon: const Icon(Icons.store_mall_directory_outlined),
                    label: Text(
                      BuyerLocalStore.selectedStore == null
                          ? 'Pilih Warung'
                          : '${picked?.name ?? 'Warung'} • ${picked?.status ?? '…'} • Ganti',
                    ),
                  ),
                ),
              ),
              if (picked != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 5,
                    ),
                    child: Text(
                      picked!.delivery,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: radarNavy,
                      ),
                    ),
                  ),
                ),
              SliverToBoxAdapter(child: buildPromo()),
              SliverToBoxAdapter(child: buildCategories()),
              SliverToBoxAdapter(child: buildProductHeading()),
              if (loading)
                const SliverToBoxAdapter(child: LinearProgressIndicator()),
              if (loadError != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(loadError!),
                  ),
                ),
              if (!loading && loadError == null && shownProducts.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      BuyerLocalStore.selectedClosed
                          ? 'Warung sedang tutup. Ketuk Ganti untuk memilih warung lain.'
                          : BuyerLocalStore.shops.isNotEmpty &&
                                BuyerLocalStore.shops.values.every(
                                  (s) => !s.open,
                                )
                          ? 'Semua warung sedang tutup.'
                          : 'Belum ada produk aktif di warung ini.',
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 180),
                sliver: SliverGrid(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => buildProductCard(shownProducts[index]),
                    childCount: shownProducts.length,
                  ),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    mainAxisExtent: 278,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: buildBottomNavigation(),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: cartCount > 0
          ? Padding(
              padding: const EdgeInsets.only(bottom: 66),
              child: Material(
                color: radarNavy,
                borderRadius: BorderRadius.circular(18),
                elevation: 8,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _openBuyerPage(3),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.shopping_bag, color: Colors.white),
                        const SizedBox(width: 10),
                        Text(
                          '$cartCount barang di keranjang',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Icon(Icons.arrow_forward, color: Colors.white),
                      ],
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
      color: radarBackground,
      child: Row(
        children: [
          _buildRadarLogo(),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'RADAR MADURA',
                  style: TextStyle(
                    color: radarNavy,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  'MART  •  Belanja Lokal',
                  style: TextStyle(
                    color: radarRed,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => _openBuyerPage(5),
            tooltip: 'Notifikasi',
            icon: Badge.count(
              count: _inbox?.unread ?? 0,
              isLabelVisible: (_inbox?.unread ?? 0) > 0,
              backgroundColor: radarRed,
              child: const Icon(Icons.notifications_none_rounded),
            ),
          ),
        ],
      ),
    );
  }

  // Logo RMM dibuat langsung dengan Flutter agar tidak bergantung pada
  // path aset gambar yang mungkin belum terdaftar di pubspec.yaml.
  Widget _buildRadarLogo() {
    return Container(
      width: 46,
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: const Color(0xFFE2E5EC)),
      ),
      child: Column(
        children: [
          Container(height: 6, color: const Color(0xFF174A91)),
          const SizedBox(height: 2),
          Container(height: 6, color: const Color(0xFFD62832)),
          const SizedBox(height: 2),
          Container(height: 6, color: const Color(0xFFFFDF95)),
          const Spacer(),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 2),
            color: const Color(0xFF101827),
            child: const Text(
              'RMM',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 7,
                height: 1,
                fontWeight: FontWeight.w900,
                letterSpacing: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildGreeting() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Halo, ${BuyerLocalStore.name} 👋',
            style: TextStyle(
              color: radarNavy,
              fontSize: 21,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Mau belanja sembako apa hari ini?',
            style: TextStyle(color: radarMuted, fontSize: 12),
          ),
          const SizedBox(height: 16),
          Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(builder: (_) => const BuyerAddressScreen()),
                );
                if (mounted) setState(() {});
              },
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.location_on_rounded, color: radarNavy),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'LOKASI KIRIM',
                            style: TextStyle(
                              color: radarMuted,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            BuyerLocalStore.address.trim().isEmpty
                                ? 'Pilih alamat pengiriman'
                                : BuyerLocalStore.address,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: radarText,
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
                        color: radarNavy,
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
      child: TextField(
        controller: searchController,
        onSubmitted: (value) {
          if (value.trim().isNotEmpty) {
            setState(() => selectedTab = 1);
            showMessage('Pencarian "$value" akan dikembangkan berikutnya.');
          }
        },
        decoration: InputDecoration(
          hintText: 'Cari beras, telur, galon, mi...',
          hintStyle: const TextStyle(fontSize: 12),
          prefixIcon: const Icon(Icons.search, color: radarMuted),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: BorderSide.none,
          ),
        ),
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
            colors: [radarNavy, Color(0xFF174A91), Color(0xFF001A40)],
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
              children: [
                _promoBadge('🚚 KILAT 15 MENIT', radarRed),
                _promoBadge(
                  'Diskon 10%',
                  const Color(0xFFFFDF95),
                  darkText: true,
                ),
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
            const SizedBox(height: 7),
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
                Icon(Icons.bolt_rounded, color: Color(0xFFFFDF95)),
                SizedBox(width: 5),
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

  Widget _promoBadge(String label, Color color, {bool darkText = false}) {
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
                    color: radarText,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'Katalog Warung',
                style: TextStyle(
                  color: radarNavy,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          GridView.builder(
            itemCount: categories.length,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              mainAxisExtent: 94,
            ),
            itemBuilder: (context, index) {
              final category = categories[index];
              return InkWell(
                borderRadius: BorderRadius.circular(15),
                onTap: () => _openBuyerPage(
                  1,
                  categoryFilter: category['name'] as String,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: category['color'] as Color,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(
                          category['icon'] as IconData,
                          color: radarNavy,
                          size: 25,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        category['name'] as String,
                        style: const TextStyle(
                          color: radarText,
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
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Rekomendasi Warung',
              style: TextStyle(
                color: radarText,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          IconButton(
            onPressed: loading ? null : _loadCatalog,
            icon: const Icon(Icons.refresh),
            tooltip: 'Muat ulang katalog',
          ),
          InkWell(
            onTap: () => _openBuyerPage(1),
            child: const Text(
              'Lihat semua  ›',
              style: TextStyle(
                color: radarNavy,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildProductCard(Map<String, dynamic> product) {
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
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  product['image'] as String,
                  height: 112,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => Container(
                    height: 112,
                    width: double.infinity,
                    color: const Color(0xFFF0F3FF),
                    child: const Center(
                      child: Icon(
                        Icons.shopping_basket_rounded,
                        size: 38,
                        color: radarNavy,
                      ),
                    ),
                  ),
                ),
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
                    product['badge'] as String,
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
            [
              product['store'] as String,
              if (BuyerLocalStore.shops[product['storeId']]?.distance
                  case final int metres)
                rmmDistance(metres),
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: radarMuted, fontSize: 10),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: Text(
              product['name'] as String,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: radarText,
                fontSize: 12,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            rupiah(product['price'] as int),
            style: const TextStyle(
              color: radarNavy,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            'Stok: ${product['stock']}',
            style: const TextStyle(fontSize: 10, color: radarMuted),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 34,
            child: FilledButton.icon(
              onPressed:
                  loading || loadError != null || (product['stock'] as int) <= 0
                  ? null
                  : () async {
                      final added = await chooseBuyerQuantity(context, product);
                      if (!mounted) return;
                      if (added) {
                        setState(() {});
                        showMessage(
                          'Jumlah ${product['name']} tersimpan di keranjang.',
                        );
                      }
                    },
              style: FilledButton.styleFrom(
                backgroundColor: radarNavy,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              icon: const Icon(Icons.add_shopping_cart, size: 15),
              label: const Text(
                'Pilih jumlah',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openBuyerPage(int index, {String? categoryFilter}) async {
    if (index == 0) return;
    _visibleSection = index;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BuyerSectionScreen(
          index: index,
          categoryFilter: categoryFilter,
          inbox: _inbox,
        ),
      ),
    );
    _visibleSection = null;
    if (_active) await _loadCatalog();
  }

  Widget buildBottomNavigation() {
    const labels = ['Beranda', 'Cari', 'Pesanan', 'Keranjang', 'Profil'];
    const icons = [
      Icons.store_rounded,
      Icons.search_rounded,
      Icons.receipt_long_rounded,
      Icons.shopping_bag_outlined,
      Icons.account_circle_outlined,
    ];

    return NavigationBar(
      height: 68,
      backgroundColor: Colors.white,
      indicatorColor: const Color(0xFFD7E2FF),
      selectedIndex: selectedTab,
      onDestinationSelected: (index) {
        if (index == 0) {
          setState(() => selectedTab = 0);
          _loadCatalog();
        } else {
          _openBuyerPage(index);
        }
      },
      destinations: List.generate(
        labels.length,
        (index) => NavigationDestination(
          icon: Icon(icons[index]),
          label: labels[index],
        ),
      ),
    );
  }
}
