import 'seller_extra_pages.dart';

import 'package:flutter/material.dart';

import 'rmm_catalog.dart';
import 'seller_feed.dart';
import 'seller_product_dialog.dart';

class SellerProductsScreen extends StatefulWidget {
  const SellerProductsScreen({
    super.key,
    this.addProductRequest = 0,
    this.lowStockRequest = 0,
    required this.feed,
  });

  /// Bertambah setiap kali tombol Tambah Produk dari Home ditekan.
  final int addProductRequest;
  final int lowStockRequest;
  final SellerFeed feed;

  @override
  State<SellerProductsScreen> createState() => _SellerProductsScreenState();
}

class _SellerProductsScreenState extends State<SellerProductsScreen> {
  static const Color navy = Color(0xFF00336F);
  static const Color blue = Color(0xFF174A91);
  static const Color red = Color(0xFFDD2E36);
  static const Color background = Color(0xFFF9F9FF);

  final TextEditingController searchController = TextEditingController();
  bool lowOnly = false;
  bool saving = false;
  bool formOpen = false;
  bool get loading =>
      widget.feed.loadingProducts && !widget.feed.inventoryReady;
  String? get loadError =>
      widget.feed.inventoryReady ? null : widget.feed.inventoryError;

  @override
  void didUpdateWidget(covariant SellerProductsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!categories.contains(selectedCategory)) selectedCategory = 'Semua';
    if (widget.lowStockRequest != oldWidget.lowStockRequest) {
      setState(() {
        lowOnly = true;
        selectedCategory = 'Semua';
        searchController.clear();
      });
    }
    if (widget.addProductRequest != oldWidget.addProductRequest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          if (loading || saving) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Katalog sedang dimuat. Tekan + Produk setelah selesai.',
                ),
              ),
            );
          } else {
            _openProductForm();
          }
        }
      });
    }
  }

  Future<void> _loadProducts() => widget.feed.refreshInventory();

  Future<void> _write(Future<void> Function() action, String success) async {
    if (saving || loading || loadError != null) return;
    setState(() => saving = true);
    try {
      await action();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(success)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal menyimpan: $e')));
      }
    } finally {
      if (mounted) {
        await _loadProducts();
        if (mounted) setState(() => saving = false);
      }
    }
  }

  String selectedCategory = 'Semua';
  List<String> get categories => widget.feed.categories;
  List<Map<String, dynamic>> get products => widget.feed.products;

  String rupiah(int value) {
    final text = value.toString();
    final result = StringBuffer();

    for (int i = 0; i < text.length; i++) {
      result.write(text[i]);
      final remaining = text.length - i - 1;
      if (remaining > 0 && remaining % 3 == 0) {
        result.write('.');
      }
    }

    return 'Rp ${result.toString()}';
  }

  List<Map<String, dynamic>> get filteredProducts {
    return products.where((product) {
      final matchesCategory =
          selectedCategory == 'Semua' ||
          product['category'] == selectedCategory;

      final matchesSearch = product['name'].toString().toLowerCase().contains(
        searchController.text.toLowerCase(),
      );

      return matchesCategory &&
          matchesSearch &&
          (!lowOnly || ((product['stock'] as num?)?.toInt() ?? 0) <= 5);
    }).toList();
  }

  int get totalAssets {
    return products.fold<int>(
      0,
      (total, product) =>
          total + (product['price'] as int) * (product['stock'] as int),
    );
  }

  int get activeCount =>
      products.where((product) => product['active'] == true).length;

  int get criticalCount =>
      products.where((product) => product['stock'] <= 5).length;

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<void> changeStock(Map<String, dynamic> product, int amount) async {
    final stock = ((product['stock'] as int) + amount).clamp(0, 999999).toInt();
    await _write(
      () => RmmCatalog.updateProduct(product, {'stock': stock}),
      'Stok diperbarui.',
    );
  }

  Future<void> _openProductForm({Map<String, dynamic>? product}) async {
    if (loading ||
        saving ||
        formOpen ||
        loadError != null ||
        categories.length < 2) {
      return;
    }
    formOpen = true;
    final feed = widget.feed;
    final isEditing = product != null;
    try {
      final result = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => SellerProductDialog(
          product: product,
          categories: List<String>.of(categories),
          onSave: (data, photo) async {
            if (!feed.active) throw StateError('Sesi berakhir. Masuk kembali.');
            await RmmCatalog.saveProduct(
              data,
              original: product,
              photo: photo,
              sellerId: feed.accountId,
            );
          },
        ),
      );
      if (!mounted || result != true || !feed.active) return;
      if (!isEditing) {
        setState(() {
          selectedCategory = 'Semua';
          lowOnly = false;
          searchController.clear();
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEditing
                ? 'Produk berhasil diperbarui.'
                : 'Produk berhasil ditambahkan.',
          ),
        ),
      );
      await feed.refreshInventory();
    } finally {
      formOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  if (!loading && !saving && !formOpen) await _loadProducts();
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    Row(
                      children: [
                        Expanded(child: _buildSearch()),
                        IconButton(
                          onPressed: loading || saving ? null : _loadProducts,
                          icon: const Icon(Icons.refresh),
                          tooltip: 'Muat ulang',
                        ),
                      ],
                    ),
                    if (loading || saving) const LinearProgressIndicator(),
                    if (widget.feed.inventoryError != null)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          widget.feed.inventoryError!,
                          style: const TextStyle(color: red),
                        ),
                      ),
                    const SizedBox(height: 16),
                    _buildSummary(),
                    const SizedBox(height: 20),
                    _buildCategories(),
                    const SizedBox(height: 16),
                    if (lowOnly)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: OutlinedButton.icon(
                          onPressed: () => setState(() => lowOnly = false),
                          icon: const Icon(Icons.close),
                          label: const Text(
                            'Menampilkan stok menipis saja — tampilkan semua',
                          ),
                        ),
                      ),
                    if (loadError == null)
                      ...filteredProducts.map(
                        (product) => Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _buildProductCard(product),
                        ),
                      ),
                    if (!loading &&
                        loadError == null &&
                        filteredProducts.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(
                          child: Text(
                            'Belum ada produk. Tambahkan produk warung.',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: const Color(0xFFE4E8F0)),
            ),
            child: Column(
              children: [
                Expanded(child: Container(color: const Color(0xFF174A91))),
                const SizedBox(height: 2),
                Expanded(child: Container(color: const Color(0xFFDD2E36))),
                const SizedBox(height: 2),
                Expanded(child: Container(color: const Color(0xFFFFDF95))),
                const SizedBox(height: 2),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  color: const Color(0xFF131C2A),
                  child: const Text(
                    'RMM',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 7,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'RADAR MADURA',
                  style: TextStyle(
                    color: navy,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  widget.feed.store == null || widget.feed.statusError != null
                      ? 'Cek status warung'
                      : widget.feed.store!.open
                      ? '● Warung buka'
                      : '● Warung tutup',
                  style: TextStyle(
                    color:
                        widget.feed.store?.open == true &&
                            widget.feed.statusError == null
                        ? Colors.green.shade800
                        : Colors.grey.shade700,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Notifikasi',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SellerNotificationsPage(feed: widget.feed),
              ),
            ),
            icon: ListenableBuilder(
              listenable: widget.feed.inbox,
              builder: (_, _) => Badge.count(
                count: widget.feed.inbox.unread,
                isLabelVisible: widget.feed.inbox.unread > 0,
                child: const Icon(Icons.notifications_none, color: navy),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearch() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: searchController,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Cari nama produk...',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFF8992A3)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        ElevatedButton.icon(
          onPressed: loading || saving || loadError != null
              ? null
              : () => _openProductForm(),
          icon: const Icon(Icons.add),
          label: const Text('Produk'),
          style: ElevatedButton.styleFrom(
            backgroundColor: blue,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummary() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.inventory_2, color: blue, size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Katalog Etalase',
                      style: TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    Text(
                      '$activeCount Produk Aktif',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    'Estimasi Aset',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  Text(
                    rupiah(totalAssets),
                    style: const TextStyle(
                      color: navy,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFEEEE),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.crisis_alert, color: red, size: 25),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$criticalCount Barang Kritis\nSegera lakukan restock barang!',
                    style: const TextStyle(
                      color: red,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      lowOnly = true;
                      selectedCategory = 'Semua';
                      searchController.clear();
                    });
                  },
                  child: const Text('Cek Kritis'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategories() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: categories.map((category) {
          final selected = selectedCategory == category;

          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(category),
              selected: selected,
              selectedColor: blue,
              backgroundColor: Colors.white,
              labelStyle: TextStyle(
                color: selected ? Colors.white : Colors.black87,
                fontWeight: FontWeight.w600,
              ),
              onSelected: (_) {
                setState(() {
                  lowOnly = false;
                  selectedCategory = category;
                });
              },
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildProductCard(Map<String, dynamic> product) {
    final int stock = product['stock'];
    final bool critical = stock <= 3;
    final bool low = stock > 3 && stock <= 5;

    return Opacity(
      opacity: product['active'] ? 1 : 0.55,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(17),
          border: critical
              ? const Border(right: BorderSide(color: red, width: 6))
              : null,
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE6EDFA),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.network(
                        product['imageUrl'] ?? '',
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            const Icon(
                              Icons.shopping_basket,
                              color: blue,
                              size: 32,
                            ),
                        loadingBuilder: (context, child, progress) {
                          if (progress == null) return child;
                          return const Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product['name'],
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          rupiah(product['price']),
                          style: const TextStyle(
                            color: blue,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          critical
                              ? '⚠ Sisa $stock ${product['unit']}!'
                              : low
                              ? 'Stok Menipis: $stock'
                              : 'Stok Aman: $stock ${product['unit']}',
                          style: TextStyle(
                            color: critical
                                ? red
                                : low
                                ? Colors.orange.shade800
                                : Colors.blueGrey,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () {},
                    icon: const Icon(Icons.more_vert),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: const BoxDecoration(
                color: Color(0xFFF4F6FC),
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(17),
                ),
              ),
              child: Row(
                children: [
                  Switch(
                    value: product['active'],
                    activeThumbColor: blue,
                    onChanged: loading || saving
                        ? null
                        : (value) => _write(
                            () => RmmCatalog.updateProduct(product, {
                              'is_available': value,
                            }),
                            'Status produk diperbarui.',
                          ),
                  ),
                  const Text(
                    'Aktif',
                    style: TextStyle(color: blue, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: loading || saving
                        ? null
                        : () => changeStock(product, -1),
                    icon: const Icon(Icons.remove),
                  ),
                  Text(
                    '$stock',
                    style: TextStyle(
                      color: critical ? red : navy,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: loading || saving
                        ? null
                        : () => changeStock(product, 1),
                    icon: const Icon(Icons.add, color: blue),
                  ),
                  TextButton.icon(
                    onPressed: loading || saving
                        ? null
                        : () => _openProductForm(product: product),
                    icon: const Icon(Icons.edit, size: 15),
                    label: const Text('Edit'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
