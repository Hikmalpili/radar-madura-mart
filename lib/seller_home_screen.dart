import 'seller_report.dart';

import 'package:flutter/material.dart';

import 'seller_products_screen.dart';
import 'seller_kasir_screen.dart';
import 'seller_extra_pages.dart';
import 'seller_local_store.dart';
import 'seller_auth_screen.dart';
import 'seller_feed.dart';

class SellerHomeScreen extends StatefulWidget {
  const SellerHomeScreen({super.key});

  @override
  State<SellerHomeScreen> createState() => _SellerHomeScreenState();
}

class _SellerHomeScreenState extends State<SellerHomeScreen> {
  bool _checkingSession = true;
  int selectedIndex = 0;
  int addProductRequest = 0;
  int lowStockRequest = 0;
  SellerFeed? _feed;
  SellerFeed get feed => _feed!;
  List<Map<String, dynamic>> get incomingOrders => feed.orders;
  Map<String, String> get shop => feed.shop;
  bool get refreshing => feed.refreshing;
  String? get refreshError => feed.error;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final ok = await SellerLocalStore.restoreSession();
    if (!mounted) return;
    if (ok) {
      _loginComplete();
    } else {
      setState(() => _checkingSession = false);
    }
  }

  void _loginComplete() {
    if (!mounted) return;
    final account = SellerLocalStore.activeAccountId;
    if (account == null) {
      setState(() => _checkingSession = false);
      return;
    }
    _feed?.dispose();
    setState(() {
      _checkingSession = false;
      selectedIndex = 0;
      _feed = SellerFeed(
        account,
        onNew: (n) {
          if (!mounted || _feed?.accountId != account) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(n.summary),
              duration: const Duration(seconds: 4),
            ),
          );
        },
      )..addListener(_redraw);
    });
    feed.start();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  Future<void> _logout() async {
    try {
      await SellerLocalStore.signOut();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Logout gagal: $e')));
      }
      return;
    }
    if (!mounted) return;
    _feed?.dispose();
    setState(() {
      _feed = null;
      selectedIndex = 0;
    });
  }

  @override
  void dispose() {
    _feed?.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (mounted) await _feed?.refresh();
  }

  void _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    _refresh();
  }

  void _select(int index) {
    setState(() {
      selectedIndex = index;
    });
    _refresh();
  }

  void _showOrder(Map<String, dynamic> order) =>
      _open(SellerOrderDetailPage(order: order, feed: feed));
  void _showLowStock() => _open(SellerLowStockPage(feed: feed));
  void _showNotifications() => _open(SellerNotificationsPage(feed: feed));
  void _showSales() => _open(SellerSalesPage(feed: feed, showBack: true));
  void _showTransactions() =>
      _open(SellerSalesPage(feed: feed, showBack: true, history: true));
  int get _lowCount => feed.lowStock.length;

  static const Color navy = Color(0xFF174A91);
  static const Color red = Color(0xFFD62832);
  static const Color background = Color(0xFFF4F6F9);

  @override
  Widget build(BuildContext context) {
    if (_checkingSession) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_feed == null) return SellerAuthScreen(onSuccess: _loginComplete);
    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        child: IndexedStack(
          index: selectedIndex,
          children: [
            _buildDashboard(),
            SellerProductsScreen(
              addProductRequest: addProductRequest,
              lowStockRequest: lowStockRequest,
              feed: feed,
            ),
            SellerOrdersPage(feed: feed),
            SellerSalesPage(feed: feed, visible: selectedIndex == 3),
            SellerShopPage(feed: feed, onLogout: _logout),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomNavigation(),
    );
  }

  Widget _buildDashboard() {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (refreshing)
            const SliverToBoxAdapter(child: LinearProgressIndicator()),
          if (refreshError != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(refreshError!, style: const TextStyle(color: red)),
              ),
            ),
          SliverToBoxAdapter(child: _buildHeader()),
          SliverToBoxAdapter(child: _buildGreeting()),
          SliverToBoxAdapter(child: _buildSalesSummary()),
          SliverToBoxAdapter(child: _buildSectionTitle('Menu Utama')),
          SliverToBoxAdapter(child: _buildQuickActions()),
          SliverToBoxAdapter(
            child: _buildSectionTitle(
              'Pesanan Terbaru',
              action: 'Lihat Semua',
              onAction: () => _select(2),
            ),
          ),
          SliverToBoxAdapter(child: _buildOrders()),
          SliverToBoxAdapter(child: _buildLowStock()),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      child: Row(
        children: [
          // Logo RADAR MADURA MART: tiga garis warna dan label RMM.
          Container(
            width: 44,
            height: 44,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              children: [
                Container(height: 7, color: const Color(0xFF174A91)),
                const SizedBox(height: 2),
                Container(height: 6, color: const Color(0xFFD62832)),
                const SizedBox(height: 2),
                Container(height: 6, color: const Color(0xFFF5C542)),
                const SizedBox(height: 2),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    color: const Color(0xFF202938),
                    alignment: Alignment.center,
                    child: const Text(
                      'RMM',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 8,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 11),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'RADAR MADURA',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: navy,
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ),
                    SizedBox(width: 5),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(0xFFFFEEEE),
                        borderRadius: BorderRadius.all(Radius.circular(5)),
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        child: Text(
                          'MART',
                          style: TextStyle(
                            color: red,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 3),
                Text(
                  'Mitra Warung Madura',
                  style: TextStyle(color: Colors.grey, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: refreshing ? null : _refresh,
            tooltip: 'Muat ulang dashboard',
            icon: const Icon(Icons.refresh, color: navy),
          ),
          const SizedBox(width: 9),
          InkWell(
            onTap: _showNotifications,
            child: ListenableBuilder(
              listenable: feed.inbox,
              builder: (context, _) => Badge.count(
                count: feed.inbox.unread,
                isLabelVisible: feed.inbox.unread > 0,
                backgroundColor: red,
                child: _headerIcon(Icons.notifications_none_rounded),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerIcon(IconData icon) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: navy, size: 22),
    );
  }

  Widget _buildGreeting() {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 8, 20, 18),
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(
        color: navy,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Selamat Datang, Penjual!',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: InkWell(
                  onTap: () => _select(4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.circle,
                        color: feed.statusError != null || feed.store == null
                            ? Colors.white54
                            : feed.store!.open
                            ? const Color(0xFF6BE7A5)
                            : const Color(0xffffba9c),
                        size: 8,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        feed.statusError != null
                            ? 'Cek status'
                            : (feed.store?.status ?? 'Memuat…'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right,
                        color: Colors.white,
                        size: 15,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            shop['name']?.isNotEmpty == true ? shop['name']! : 'Warung',
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Kelola warung dan pantau penjualanmu hari ini.',
            style: TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _buildSalesSummary() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          Expanded(
            child: _summaryCard(
              title: 'Omzet Hari Ini',
              value: feed.today == null
                  ? '—'
                  : SellerLocalStore.money(feed.today!.turnover),
              onTap: _showSales,
              icon: Icons.payments_rounded,
              color: navy,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _summaryCard(
              title: 'Transaksi Hari Ini',
              value: feed.today?.recorded.length.toString() ?? '—',
              onTap: _showTransactions,
              icon: Icons.receipt_long_rounded,
              color: red,
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 23),
            const SizedBox(height: 13),
            Text(
              title,
              style: const TextStyle(color: Colors.grey, fontSize: 10),
            ),
            const SizedBox(height: 5),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  color: navy,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(
    String title, {
    String? action,
    VoidCallback? onAction,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 13),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: Color(0xFF202B3C),
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (action != null)
            GestureDetector(
              onTap: onAction,
              child: Text(
                action,
                style: const TextStyle(
                  color: navy,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildQuickActions() {
    final actions = [
      {'title': 'Tambah Produk', 'icon': Icons.add_box_rounded, 'color': navy},
      {
        'title': 'Kelola Stok',
        'icon': Icons.inventory_2_rounded,
        'color': Colors.orange,
      },
      {
        'title': 'Pesanan Baru',
        'icon': Icons.shopping_bag_rounded,
        'color': red,
      },
      {
        'title': 'Kasir Toko',
        'icon': Icons.point_of_sale_rounded,
        'color': Colors.green,
      },
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: actions.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          crossAxisSpacing: 10,
          childAspectRatio: 0.78,
        ),
        itemBuilder: (context, index) {
          final item = actions[index];
          final color = item['color'] as Color;

          return GestureDetector(
            onTap: () {
              if (index == 0) {
                // Buka tab Produk sekaligus minta formulir tambah produk terbuka.
                setState(() {
                  selectedIndex = 1;
                  addProductRequest++;
                });
                return;
              }
              if (index == 1) {
                // Kelola Stok membuka halaman Produk.
                _select(1);
                return;
              }
              if (index == 2) {
                _select(2);
                return;
              }
              _open(const SellerKasirScreen());
            },
            child: Column(
              children: [
                Container(
                  width: 57,
                  height: 57,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(item['icon'] as IconData, color: color, size: 26),
                ),
                const SizedBox(height: 8),
                Text(
                  item['title'] as String,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF344054),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildOrders() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: incomingOrders.isEmpty
              ? const [
                  Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Belum ada pesanan. Tarik ke bawah untuk memuat ulang.',
                    ),
                  ),
                ]
              : incomingOrders.map((order) {
                  final color = order['status'] == 'Selesai'
                      ? Colors.green
                      : red;

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: InkWell(
                      onTap: () => _showOrder(order),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: navy.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.shopping_bag_outlined,
                              color: navy,
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${order['buyerName'] ?? '-'}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${order['id']} • ${(order['items'] as List?)?.length ?? 0} produk',
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 10,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  SellerLocalStore.money(
                                    (order['total'] as num).toInt(),
                                  ),
                                  style: const TextStyle(
                                    color: navy,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  order['status'] as String,
                                  style: TextStyle(
                                    color: color,
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Detail  ›',
                                style: TextStyle(
                                  color: navy,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
        ),
      ),
    );
  }

  Widget _buildLowStock() {
    return InkWell(
      onTap: _showLowStock,
      child: Container(
        margin: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF8E5),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: const Color(0xFFFFE6A3)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: Colors.orange,
              size: 27,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Peringatan Stok Menipis',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF8A5A00),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$_lowCount produk dengan stok 5 atau kurang. Lihat daftar.',
                    style: TextStyle(fontSize: 10, color: Colors.black54),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.orange),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNavigation() {
    const labels = ['Beranda', 'Produk', 'Pesanan', 'Laporan', 'Warung'];
    const icons = [
      Icons.home_rounded,
      Icons.inventory_2_outlined,
      Icons.receipt_long_outlined,
      Icons.bar_chart_rounded,
      Icons.store_outlined,
    ];

    return BottomNavigationBar(
      currentIndex: selectedIndex,
      onTap: _select,
      type: BottomNavigationBarType.fixed,
      backgroundColor: Colors.white,
      selectedItemColor: navy,
      unselectedItemColor: Colors.grey,
      selectedFontSize: 10,
      unselectedFontSize: 10,
      showUnselectedLabels: true,
      items: List.generate(
        labels.length,
        (index) => BottomNavigationBarItem(
          icon: Icon(icons[index], size: 22),
          label: labels[index],
        ),
      ),
    );
  }
}
