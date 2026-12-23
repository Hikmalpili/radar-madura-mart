import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'buyer_account_store.dart';
import 'order_bridge.dart';
import 'rmm_auth.dart';
import 'rmm_catalog.dart';
import 'rmm_pin.dart';
import 'rmm_warung.dart';

const Color buyerNavy = Color(0xFF00336F);
const Color buyerRed = Color(0xFFB90B21);
const Color buyerBackground = Color(0xFFF9F9FF);

/// Keranjang dalam memori; riwayat pesanan dibaca dari Supabase.
class BuyerLocalStore {
  static List<Map<String, dynamic>> catalog = [];
  static final Map<String, Map<String, dynamic>> cart = {};
  static final List<Map<String, dynamic>> orders = [];
  static final List<Map<String, dynamic>> notifications = [];

  static String name = 'Sobat Madura';
  static String phone = '';
  static String address = '';
  static String? selectedStore;
  static Map<String, RmmShop> shops = {};
  static bool get selectedClosed => shops[selectedStore]?.open == false;
  static bool closed(String key) =>
      shops[cart[key]?['product']?['storeId']]?.open == false;
  static bool get cartClosed => cart.keys.any(closed);

  static String get _scope => BuyerAccountStore.activeAccountId ?? 'guest';
  static String get _storeKey =>
      'radar_madura_buyer_selected_store_${_scope}_v1';
  static bool _checkoutBusy = false;
  static bool _quantityBusy = false;
  static final catalogRevision = ValueNotifier<int>(0);
  static final orderRevision = ValueNotifier<int>(0);
  static int _catalogRead = 0;
  static int _orderRead = 0;
  static Map<String, String> categoryNames = {};
  static Map<String, Map<String, dynamic>> _byId = {};

  static Map<String, dynamic>? latest(String id) => _byId[id];

  static String stockNote(String id, int qty, int oldPrice) {
    if (closed(id)) return 'Warung tutup. Tunggu buka atau hapus produk ini.';
    final row = latest(id);
    if (row == null || row['stock'] == 0) {
      return 'Produk tidak tersedia. Hapus dari keranjang.';
    }
    if (row['price'] != oldPrice) {
      return 'Harga berubah. Ketuk Ubah jumlah untuk meninjau harga baru.';
    }
    if (qty > row['stock']) {
      return "Stok tersisa ${row['stock']}. Kurangi jumlah.";
    }
    return '';
  }

  static Future<void> loadAccountData() async {
    orders.clear();
    notifications.clear();
    cart.clear();
    _orderRead++;
    shops = {};
    categoryNames = {};
    setCatalog([]);
    final prefs = await SharedPreferences.getInstance();
    selectedStore = prefs.getString(_storeKey);
    // Older local simulations are retained in storage, not sent to the server.
    try {
      await refreshStatuses();
    } catch (_) {
      /* Retry on order page. */
    }
  }

  static Future<void> refreshStatuses() async {
    final id = BuyerAccountStore.activeAccountId;
    if (id == null) return;
    final read = ++_orderRead;
    final result = await OrderBridge.forBuyer();
    if (BuyerAccountStore.activeAccountId != id || read != _orderRead) return;
    final parsed = result
        .map(
          (order) => <String, dynamic>{
            ...order,
            'date': DateTime.parse(order['date'].toString()).toLocal(),
          },
        )
        .toList();
    orders
      ..clear()
      ..addAll(parsed);
    notifications
      ..clear()
      ..addAll(
        parsed.map(
          (order) => <String, dynamic>{
            'title': 'Status pesanan: ${order['status']}',
            'message': '${order['store']} • ${order['id']}',
            'date': order['date'],
          },
        ),
      );
    orderRevision.value++;
  }

  static Future<void> chooseStore(String? store) async {
    final key = _storeKey;
    selectedStore = store;
    final prefs = await SharedPreferences.getInstance();
    if (store == null) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, store);
    }
  }

  static List<Map<String, dynamic>> get visibleCatalog => selectedStore == null
      ? catalog
      : catalog.where((p) => p['storeId'] == selectedStore).toList();

  static void setCatalog(List<Map<String, dynamic>> products) {
    _catalogRead++;
    catalog = products;
    _byId = {for (final p in products) p['id'].toString(): p};
    catalogRevision.value++;
  }

  static int get totalQuantity =>
      cart.values.fold<int>(0, (sum, item) => sum + (item['qty'] as int));

  static int get subtotal => cart.values.fold<int>(
    0,
    (sum, item) =>
        sum + ((item['product']['price'] as int) * (item['qty'] as int)),
  );

  /// Satu biaya kirim per warung, termasuk saat ada banyak jenis produk.
  static Map<String, String> get cartShops => {
    for (final item in cart.values)
      item['product']['storeId'].toString():
          (item['product']['store'] ?? 'Warung').toString(),
  };

  static bool get needsAddress =>
      address.trim().isEmpty ||
      cartShops.keys.any((id) => shops[id]?.buyerReady == false);

  static int? get shipping {
    if (cart.isEmpty || address.trim().isEmpty) return null;
    int amount = 0;
    for (final id in cartShops.keys) {
      final shop = shops[id];
      if (shop == null || !shop.open || !shop.quoted) return null;
      amount += shop.fee!;
    }
    return amount;
  }

  static int? get payable {
    final charge = shipping;
    return charge == null ? null : subtotal + charge;
  }

  static List<Map<String, dynamic>> get checkoutLines => [
    for (final e in cart.entries)
      {
        'id': e.key,
        'qty': e.value['qty'],
        'price': e.value['product']['price'],
        'fee': shops[e.value['product']['storeId']]?.fee,
        'distance_m': shops[e.value['product']['storeId']]?.distance,
        'quote': shops[e.value['product']['storeId']]?.quote,
      },
  ];
  static String get review => jsonEncode([address, checkoutLines]);

  static Future<void> saveDestination(String value, RmmPoint point) async {
    final id = BuyerAccountStore.activeAccountId;
    if (id == null) throw StateError('Silakan masuk kembali.');
    final saved = await RmmAuth.db.rpc(
      'rmm_save_address_pin_v1',
      params: {'p_address': value, ...point.params},
    );
    if (BuyerAccountStore.activeAccountId != id || saved != value) {
      throw StateError('Periksa kembali alamat tersimpan.');
    }
    address = value;
    // Jangan tampilkan ongkir lama selama memuat ulang atau jika koneksi terputus.
    _catalogRead++;
    shops = {};
    catalogRevision.value++;
    try {
      await (await SharedPreferences.getInstance()).setString(
        'rmm_online_address_${id}_v2',
        value,
      );
    } catch (_) {
      /* Alamat tetap tersimpan di server. */
    }
    if (BuyerAccountStore.activeAccountId != id) return;
    try {
      await refreshCatalog();
    } catch (_) {
      /* Tombol muat ulang tersedia di checkout. */
    }
  }

  static Future<void> refreshCatalog() async {
    final id = BuyerAccountStore.activeAccountId;
    if (id == null) throw StateError('Silakan login kembali.');
    final read = ++_catalogRead;
    final cats = await RmmCatalog.categories();
    final directory = await RmmShop.list();
    final rows = await RmmCatalog.buyerProducts(categoryNames: cats);
    rows.removeWhere((r) => directory[r['storeId']]?.open != true);
    if (BuyerAccountStore.activeAccountId != id || read != _catalogRead) return;
    shops = directory;
    categoryNames = cats;
    final store = selectedStore;
    if (store != null && !directory.containsKey(store)) {
      await chooseStore(null);
    }
    if (BuyerAccountStore.activeAccountId != id || read != _catalogRead) return;
    setCatalog(rows);
  }

  static bool setProductQuantity(Map<String, dynamic> product, int qty) {
    if (_checkoutBusy || qty < 1 || qty > (product['stock'] as int)) {
      return false;
    }
    final key = product['id'].toString();
    cart[key] = {'product': product, 'qty': qty};
    return true;
  }

  static bool addProduct(Map<String, dynamic> product) {
    final key = product['id'].toString();
    final qty = (cart[key]?['qty'] as int?) ?? 0;
    return setProductQuantity(product, qty + 1);
  }

  static void changeQuantity(String key, int delta) {
    if (!cart.containsKey(key)) return;
    final next = (cart[key]!['qty'] as int) + delta;
    if (next <= 0) {
      cart.remove(key);
    } else if (delta < 0 || canIncrease(key)) {
      cart[key]!['qty'] = next;
    }
  }

  static bool canIncrease(String key) {
    final item = cart[key];
    final now = latest(key);
    return item != null &&
        now != null &&
        item['product']['price'] == now['price'] &&
        (item['qty'] as int) < (now['stock'] as int);
  }

  static void removeProduct(String key) => cart.remove(key);

  static Future<void> checkout([String? approved]) async {
    if (_checkoutBusy || _quantityBusy) {
      throw StateError('Selesaikan pilihan jumlah sebelum checkout.');
    }
    if (cart.isEmpty) throw StateError('Keranjang kosong.');
    if (cartClosed) {
      throw StateError('Ada warung yang sedang tutup. Periksa keranjang.');
    }
    if (address.trim().isEmpty) {
      throw StateError('Simpan alamat pengiriman terlebih dahulu.');
    }
    if (payable == null || approved != review) {
      throw StateError(
        'Rincian berubah. Cek ongkir dan total lagi sebelum membayar.',
      );
    }
    final id = BuyerAccountStore.activeAccountId;
    if (id == null) throw StateError('Silakan login kembali.');
    _checkoutBusy = true;
    try {
      await OrderBridge.checkout(checkoutLines, address);
      if (BuyerAccountStore.activeAccountId == id) {
        cart.clear();
        // A committed order is successful even if the next read fails.
        try {
          await refreshStatuses();
        } catch (_) {
          /* Refresh from order page. */
        }
        try {
          await refreshCatalog();
        } catch (_) {
          /* Home retries on return. */
        }
      }
    } finally {
      _checkoutBusy = false;
    }
  }
}

String buyerRupiah(int amount) {
  final digits = amount.toString();
  final result = StringBuffer();
  for (int i = 0; i < digits.length; i++) {
    result.write(digits[i]);
    final remaining = digits.length - i - 1;
    if (remaining > 0 && remaining % 3 == 0) result.write('.');
  }
  return 'Rp $result';
}

/// Choose the total quantity for this product in the cart (not an increment).
Future<bool> chooseBuyerQuantity(
  BuildContext context,
  Map<String, dynamic> product,
) async {
  if (BuyerLocalStore._quantityBusy || BuyerLocalStore._checkoutBusy) {
    return false;
  }
  BuyerLocalStore._quantityBusy = true;
  try {
    final key = product['id'].toString();
    final account = BuyerAccountStore.activeAccountId;
    if (account == null) return false;
    final current = BuyerLocalStore.cart[key]?['qty'] as int? ?? 1;
    if (BuyerLocalStore.cart.containsKey(key)) {
      try {
        await BuyerLocalStore.refreshCatalog();
        if (!context.mounted || BuyerAccountStore.activeAccountId != account) {
          return false;
        }
        final matches = BuyerLocalStore.catalog.where(
          (p) => p['id'].toString() == key,
        );
        if (matches.isEmpty || (matches.first['stock'] as int) < 1) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Produk tidak tersedia. Hapus dari keranjang.'),
            ),
          );
          return false;
        }
        product = matches.first;
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Gagal memeriksa stok: $e')));
        }
        return false;
      }
    }
    final max = (product['stock'] as int).clamp(0, 999999).toInt();
    if (max < 1 ||
        !context.mounted ||
        BuyerLocalStore._checkoutBusy ||
        ModalRoute.of(context)?.isCurrent == false) {
      return false;
    }
    final selected = await showDialog<({int qty, int price})>(
      context: context,
      builder: (_) => _BuyerQuantityDialog(
        product: product,
        initial: current.clamp(1, max).toInt(),
      ),
    );
    if (!context.mounted ||
        selected == null ||
        BuyerAccountStore.activeAccountId != account) {
      return false;
    }
    final live = BuyerLocalStore.latest(key);
    if (live == null ||
        live['price'] != selected.price ||
        selected.qty > (live['stock'] as int)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Stok atau harga berubah. Pilih jumlah lagi.'),
        ),
      );
      return false;
    }
    return BuyerLocalStore.setProductQuantity(live, selected.qty);
  } finally {
    BuyerLocalStore._quantityBusy = false;
  }
}

class _BuyerQuantityDialog extends StatefulWidget {
  const _BuyerQuantityDialog({required this.product, required this.initial});
  final Map<String, dynamic> product;
  final int initial;
  @override
  State<_BuyerQuantityDialog> createState() => _BuyerQuantityDialogState();
}

class _BuyerQuantityDialogState extends State<_BuyerQuantityDialog> {
  late final TextEditingController quantity = TextEditingController(
    text: '${widget.initial}',
  );
  Map<String, dynamic>? get current =>
      BuyerLocalStore.latest(widget.product['id'].toString());
  int get max => ((current?['stock'] as int?) ?? 0).clamp(0, 999999).toInt();
  int get price => (current ?? widget.product)['price'] as int;

  @override
  void initState() {
    super.initState();
    BuyerLocalStore.catalogRevision.addListener(_redraw);
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  int get value => int.tryParse(quantity.text) ?? 0;
  bool get valid => value >= 1 && value <= max;

  void step(int delta) {
    if (max == 0) return;
    final next = (value + delta).clamp(1, max).toInt();
    setState(() => quantity.text = '$next');
  }

  @override
  void dispose() {
    BuyerLocalStore.catalogRevision.removeListener(_redraw);
    quantity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displayedProduct = current ?? widget.product;
    final displayedPrice = price;
    return AlertDialog(
      title: const Text('Detail Produk'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if ((displayedProduct['image'] ?? '').toString().isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  displayedProduct['image'].toString(),
                  height: 110,
                  width: 360,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox(
                    height: 80,
                    child: Center(
                      child: Icon(
                        Icons.shopping_basket,
                        size: 36,
                        color: buyerNavy,
                      ),
                    ),
                  ),
                ),
              ),
            Text(
              displayedProduct['name'].toString(),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            Text('Warung: ${displayedProduct['store'] ?? '-'}'),
            if (BuyerLocalStore.shops[displayedProduct['storeId']]
                case final RmmShop shop)
              Text(
                shop.delivery,
                style: const TextStyle(fontSize: 12, color: buyerNavy),
              ),
            const SizedBox(height: 8),
            Text(
              '${buyerRupiah(price)} / ${displayedProduct['unit'] ?? 'pcs'}',
              style: const TextStyle(
                color: buyerNavy,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text('Stok tersedia: $max ${displayedProduct['unit'] ?? 'pcs'}'),
            const SizedBox(height: 16),
            const Text(
              'Jumlah pesanan di keranjang',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                  onPressed: max > 0 && value > 1 ? () => step(-1) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Expanded(
                  child: TextField(
                    controller: quantity,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onTap: () => quantity.selection = TextSelection(
                      baseOffset: 0,
                      extentOffset: quantity.text.length,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                IconButton(
                  onPressed: value < max ? () => step(1) : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
            if (!valid)
              Text(
                max == 0
                    ? 'Stok habis atau produk tidak tersedia.'
                    : 'Masukkan jumlah 1 sampai $max.',
                style: const TextStyle(color: buyerRed),
              ),
            const SizedBox(height: 14),
            Text(
              'Subtotal: ${buyerRupiah(valid ? price * value : 0)}',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: buyerNavy,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: valid
              ? () =>
                    Navigator.pop(context, (qty: value, price: displayedPrice))
              : null,
          child: const Text('Simpan ke Keranjang'),
        ),
      ],
    );
  }
}

class _DeliveryRows extends StatelessWidget {
  const _DeliveryRows();
  @override
  Widget build(BuildContext context) {
    final amount = BuyerLocalStore.shipping;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 22),
        const Text(
          'Ongkir per warung',
          style: TextStyle(fontWeight: FontWeight.bold, color: buyerNavy),
        ),
        const SizedBox(height: 4),
        const Text(
          'Jarak garis lurus dari pin alamat kirim. Rp3.000 untuk 1 km pertama, lalu Rp2.000 per km berikutnya, dibulatkan ke atas.',
          style: TextStyle(fontSize: 12, color: Color(0xff525e70)),
        ),
        for (final entry in BuyerLocalStore.cartShops.entries)
          _line(entry.key, entry.value),
        if (amount != null && BuyerLocalStore.cartShops.length > 1)
          Text(
            'Total ongkir ${buyerRupiah(amount)}',
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
      ],
    );
  }

  Widget _line(String id, String name) {
    final shop = BuyerLocalStore.shops[id];
    final ready =
        shop != null &&
        shop.open &&
        shop.quoted &&
        BuyerLocalStore.address.trim().isNotEmpty;
    final label = shop == null
        ? 'Warung belum termuat. Muat ulang.'
        : !shop.open
        ? 'Warung sedang tutup'
        : BuyerLocalStore.address.trim().isEmpty
        ? 'Atur alamat dan pin kirim'
        : shop.delivery;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.delivery_dining_outlined,
            size: 20,
            color: buyerNavy,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  shop?.name ?? name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  ready ? rmmDistance(shop.distance!) : label,
                  style: TextStyle(
                    fontSize: 13,
                    color: ready ? buyerNavy : buyerRed,
                  ),
                ),
              ],
            ),
          ),
          if (ready)
            Text(
              buyerRupiah(shop.fee!),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
        ],
      ),
    );
  }
}

class BuyerAddressScreen extends StatefulWidget {
  const BuyerAddressScreen({super.key});
  @override
  State<BuyerAddressScreen> createState() => _BuyerAddressScreenState();
}

class _BuyerAddressScreenState extends State<BuyerAddressScreen> {
  bool saving = false;
  RmmPoint? point;
  late final TextEditingController controller = TextEditingController(
    text: BuyerLocalStore.address,
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: buyerBackground,
    appBar: AppBar(
      title: const Text('Alamat Lokasi Kirim'),
      backgroundColor: buyerNavy,
      foregroundColor: Colors.white,
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Alamat tujuan pengiriman',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            enabled: !saving,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: 'Masukkan nama jalan, nomor rumah, RT/RW, kelurahan, kecamatan...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          RmmPinField(
            address: controller,
            seller: false,
            enabled: !saving,
            onChanged: (p) => point = p,
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: buyerNavy),
              onPressed: saving
                  ? null
                  : () async {
                      if (controller.text.trim().isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Alamat tidak boleh kosong.'),
                          ),
                        );
                        return;
                      }
                      final pin = point;
                      if (pin == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Atur pin alamat kirim dulu.'),
                          ),
                        );
                        return;
                      }
                      final value = controller.text.trim();
                      setState(() => saving = true);
                      try {
                        await BuyerLocalStore.saveDestination(value, pin);
                        if (context.mounted) Navigator.pop(context, true);
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Gagal menyimpan alamat dan pin. Cek koneksi lalu ulangi.',
                              ),
                            ),
                          );
                        }
                      } finally {
                        if (mounted) setState(() => saving = false);
                      }
                    },
              child: Text(saving ? 'Menyimpan...' : 'Simpan Alamat'),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _stockWarning(String id, int qty, Map<String, dynamic> item) {
  final message = BuyerLocalStore.stockNote(id, qty, item['price'] as int);
  return message.isEmpty
      ? const SizedBox.shrink()
      : Text(message, style: const TextStyle(fontSize: 12, color: buyerRed));
}

class BuyerOrderDetailScreen extends StatefulWidget {
  const BuyerOrderDetailScreen({super.key});
  @override
  State<BuyerOrderDetailScreen> createState() => _BuyerOrderDetailScreenState();
}

class _BuyerOrderDetailScreenState extends State<BuyerOrderDetailScreen> {
  bool submitting = false;

  @override
  void initState() {
    super.initState();
    BuyerLocalStore.catalogRevision.addListener(_stockChanged);
  }

  void _stockChanged() {
    if (mounted && !submitting) setState(() {});
  }

  @override
  void dispose() {
    BuyerLocalStore.catalogRevision.removeListener(_stockChanged);
    super.dispose();
  }

  Future<void> _editAddress() async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const BuyerAddressScreen()),
    );
    if (mounted) setState(() {});
  }

  Future<void> _reload() async {
    if (submitting) return;
    setState(() => submitting = true);
    try {
      final addr = await BuyerAccountStore.getAddress();
      if (!mounted) return;
      BuyerLocalStore.address = addr;
      BuyerLocalStore.shops = {};
      BuyerLocalStore.catalogRevision.value++;
      await BuyerLocalStore.refreshCatalog();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ongkir belum termuat. Coba lagi.')),
        );
      }
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  void _payWithQris(String approved, int total, int fee) {
    if (submitting) return;
    if (approved != BuyerLocalStore.review) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Rincian berubah. Periksa ulang ongkir.')),
      );
      return;
    }
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Pembayaran QRIS (Simulasi)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 190,
              height: 190,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.black12),
                borderRadius: BorderRadius.circular(12),
                color: Colors.white,
              ),
              child: const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.qr_code_2_rounded,
                      size: 112,
                      color: Colors.black87,
                    ),
                    Text(
                      'QRIS DEMO',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text('Ongkir ${buyerRupiah(fee)}'),
            Text(
              'Total: ${buyerRupiah(total)}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: buyerNavy,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Pesanan dan stok akan tercatat online sebagai pengujian. Tidak ada pembayaran atau transfer uang sungguhan.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () async {
              if (submitting) return;
              setState(() => submitting = true);
              Navigator.pop(dialogContext);
              try {
                await BuyerLocalStore.checkout(approved);
              } catch (e) {
                final msg = e is PostgrestException && e.code == 'P0001'
                    ? e.message
                    : e is StateError
                    ? e.message
                    : 'Checkout belum terkonfirmasi. Periksa Pesanan Saya dan koneksi internet.';
                if (mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(msg)));
                  if (e is PostgrestException && e.code == 'P0001') {
                    setState(() => submitting = false);
                    await _reload();
                  }
                }
                return;
              } finally {
                if (mounted) setState(() => submitting = false);
              }
              if (!mounted) return;
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(context, true);
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    'Pesanan online (simulasi) dibuat • ${buyerRupiah(total)}',
                  ),
                ),
              );
            },
            child: const Text('Simulasikan Pembayaran Berhasil'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = BuyerLocalStore.cart.entries.toList();
    final total = BuyerLocalStore.payable;
    final approved = BuyerLocalStore.review;
    final fee = BuyerLocalStore.shipping;
    final needAddress = BuyerLocalStore.needsAddress;
    return PopScope(
      canPop: !submitting,
      child: Scaffold(
        backgroundColor: buyerBackground,
        appBar: AppBar(
          title: const Text('Detail Pesanan'),
          backgroundColor: buyerNavy,
          foregroundColor: Colors.white,
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _section(
              'Produk yang Dibeli',
              Column(
                children: entries.map((entry) {
                  final p = entry.value['product'] as Map<String, dynamic>;
                  final qty = entry.value['qty'] as int;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(p['name'] as String),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (p['store'] != null) Text(p['store'].toString()),
                        Text('$qty x ${buyerRupiah(p['price'] as int)}'),
                        _stockWarning(entry.key, qty, p),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: submitting || BuyerLocalStore.cartClosed
                              ? null
                              : () async {
                                  if (await chooseBuyerQuantity(context, p) &&
                                      mounted) {
                                    setState(() {});
                                  }
                                },
                          icon: const Icon(Icons.edit_outlined, size: 15),
                          label: const Text('Ubah jumlah'),
                        ),
                      ],
                    ),
                    trailing: Text(
                      buyerRupiah((p['price'] as int) * qty),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),
            _section(
              'Alamat Tujuan',
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.location_on_outlined, color: buyerNavy),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      BuyerLocalStore.address.isEmpty
                          ? 'Alamat belum diatur. Silakan tambahkan alamat pengiriman.'
                          : BuyerLocalStore.address,
                    ),
                  ),
                  TextButton(
                    onPressed: submitting ? null : _editAddress,
                    child: const Text('Ubah Alamat'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _section(
              'Metode Pembayaran',
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.qr_code_2, color: buyerNavy, size: 34),
                title: Text(
                  'QRIS',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text('Pembayaran QRIS • Simulasi'),
                trailing: Icon(Icons.check_circle, color: Colors.green),
              ),
            ),
            const SizedBox(height: 12),
            _section(
              'Rincian Pembayaran',
              Column(
                children: [
                  _summaryRow(
                    'Jumlah barang',
                    '${BuyerLocalStore.totalQuantity}',
                  ),
                  const SizedBox(height: 8),
                  _summaryRow(
                    'Subtotal',
                    buyerRupiah(BuyerLocalStore.subtotal),
                  ),
                  const _DeliveryRows(),
                  const Divider(height: 22),
                  _summaryRow(
                    'Total pembayaran',
                    total == null ? '—' : buyerRupiah(total),
                    bold: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: buyerNavy,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                ),
                onPressed: submitting || BuyerLocalStore.cartClosed
                    ? null
                    : needAddress
                    ? _editAddress
                    : total == null || fee == null
                    ? _reload
                    : () => _payWithQris(approved, total, fee),
                icon: Icon(
                  needAddress
                      ? Icons.location_on_outlined
                      : total == null
                      ? Icons.refresh
                      : Icons.qr_code_scanner,
                ),
                label: Text(
                  submitting
                      ? 'Memproses pesanan...'
                      : BuyerLocalStore.cartClosed
                      ? 'Warung sedang tutup'
                      : needAddress
                      ? 'Atur alamat dan pin kirim'
                      : total == null
                      ? 'Muat ulang ongkir'
                      : 'Bayar dengan QRIS (Simulasi)',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value, {bool bold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              color: bold ? buyerNavy : null,
            ),
          ),
        ),
      ],
    );
  }

  Widget _section(String title, Widget child) => Card(
    color: Colors.white,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: Color(0xFFE5E7EB)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: buyerNavy,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    ),
  );
}

class BuyerSectionScreen extends StatefulWidget {
  const BuyerSectionScreen({
    super.key,
    required this.index,
    this.categoryFilter,
    this.inbox,
  });
  final int index;
  final String? categoryFilter;
  final RmmInbox? inbox;

  static const List<String> titles = [
    'Beranda',
    'Semua Produk',
    'Pesanan Saya',
    'Keranjang Belanja',
    'Profil Saya',
    'Notifikasi',
  ];

  static const List<IconData> icons = [
    Icons.store_rounded,
    Icons.search_rounded,
    Icons.receipt_long_rounded,
    Icons.shopping_bag_outlined,
    Icons.account_circle_outlined,
    Icons.notifications_none_rounded,
  ];

  @override
  State<BuyerSectionScreen> createState() => _BuyerSectionScreenState();
}

class _BuyerSectionScreenState extends State<BuyerSectionScreen> {
  final TextEditingController searchController = TextEditingController();
  final TextEditingController nameController = TextEditingController();
  final TextEditingController phoneController = TextEditingController();
  String searchQuery = '';
  String? selectedCategory;
  bool loadingCatalog = false;
  String? catalogError;
  Future<void> _refreshCatalog() async {
    if (!mounted || loadingCatalog) return;
    setState(() {
      loadingCatalog = true;
      catalogError = null;
    });
    try {
      await BuyerLocalStore.refreshCatalog();
    } catch (e) {
      if (mounted) setState(() => catalogError = 'Gagal memuat katalog: $e');
    } finally {
      if (mounted) setState(() => loadingCatalog = false);
    }
  }

  bool loadingOrders = false;
  String? orderError;

  Future<void> _refreshOrders() async {
    if (loadingOrders || !mounted) return;
    setState(() {
      loadingOrders = true;
      orderError = null;
    });
    try {
      await Future.wait([
        BuyerLocalStore.refreshStatuses(),
        if (widget.index == 5 && widget.inbox != null) widget.inbox!.refresh(),
      ]);
    } catch (e) {
      if (mounted) setState(() => orderError = 'Gagal memuat pesanan: $e');
    } finally {
      if (mounted) setState(() => loadingOrders = false);
    }
  }

  @override
  void initState() {
    super.initState();
    selectedCategory = widget.categoryFilter;
    if (widget.index == 1 || widget.index == 3) {
      BuyerLocalStore.catalogRevision.addListener(_catalogChanged);
    }
    if (widget.index == 2 || widget.index == 5) {
      BuyerLocalStore.orderRevision.addListener(_ordersChanged);
    }
    if (widget.index == 1) _refreshCatalog();
    if (widget.index == 2 || widget.index == 5) {
      _refreshOrders();
    }
    nameController.text = BuyerLocalStore.name;
    phoneController.text = BuyerLocalStore.phone;
  }

  void _catalogChanged() {
    if (mounted) setState(() => catalogError = null);
  }

  void _ordersChanged() {
    if (mounted) setState(() => orderError = null);
  }

  @override
  void dispose() {
    BuyerLocalStore.catalogRevision.removeListener(_catalogChanged);
    BuyerLocalStore.orderRevision.removeListener(_ordersChanged);
    searchController.dispose();
    nameController.dispose();
    phoneController.dispose();
    super.dispose();
  }

  void message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: buyerBackground,
      appBar: AppBar(
        backgroundColor: buyerNavy,
        foregroundColor: Colors.white,
        title: Text(
          BuyerSectionScreen.titles[widget.index],
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        elevation: 0,
        actions: [
          if (widget.index == 1)
            IconButton(
              onPressed: loadingCatalog ? null : _refreshCatalog,
              icon: const Icon(Icons.refresh),
              tooltip: 'Muat ulang katalog',
            ),
          if (widget.index == 2 || widget.index == 5)
            IconButton(
              onPressed: loadingOrders ? null : _refreshOrders,
              icon: const Icon(Icons.refresh),
              tooltip: 'Muat ulang pesanan',
            ),
          if (widget.index == 3)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Text('${BuyerLocalStore.totalQuantity} barang'),
              ),
            ),
        ],
      ),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    switch (widget.index) {
      case 1:
        return _buildSearch();
      case 2:
        return _ordersBody(_buildOrders());
      case 3:
        return _buildCart();
      case 4:
        return _buildProfile();
      case 5:
        return _ordersBody(_buildNotifications());
      default:
        return Center(
          child: FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Kembali ke beranda'),
          ),
        );
    }
  }

  Widget _ordersBody(Widget content) => Column(
    children: [
      if (loadingOrders) const LinearProgressIndicator(),
      if (orderError != null)
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(orderError!, style: const TextStyle(color: buyerRed)),
        ),
      Expanded(child: content),
    ],
  );

  Widget _buildSearch() {
    if (loadingCatalog) return const Center(child: CircularProgressIndicator());
    if (catalogError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(catalogError!),
              TextButton(
                onPressed: _refreshCatalog,
                child: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }
    final q = searchQuery.trim().toLowerCase();
    if (BuyerLocalStore.selectedClosed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.storefront_outlined, color: buyerNavy, size: 48),
              const SizedBox(height: 12),
              const Text('Warung yang dipilih sedang tutup.'),
              TextButton(
                onPressed: () async {
                  await BuyerLocalStore.chooseStore(null);
                  if (mounted) setState(() {});
                },
                child: const Text('Lihat semua warung buka'),
              ),
            ],
          ),
        ),
      );
    }
    final results = BuyerLocalStore.visibleCatalog.where((product) {
      // Filter kategori harus diperiksa meskipun kolom pencarian kosong.
      final productCategory = (product['category'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      final categoryMatch =
          selectedCategory == null ||
          productCategory == selectedCategory!.trim().toLowerCase();
      if (!categoryMatch) return false;

      if (q.isEmpty) return true;
      final name = (product['name'] ?? '').toString().toLowerCase();
      final store = (product['store'] ?? '').toString().toLowerCase();
      final badge = (product['badge'] ?? '').toString().toLowerCase();
      return name.contains(q) || store.contains(q) || badge.contains(q);
    }).toList();

    return Column(
      children: [
        if (selectedCategory != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                Chip(
                  label: Text('Kategori: $selectedCategory'),
                  deleteIcon: const Icon(Icons.close, size: 18),
                  onDeleted: () => setState(() => selectedCategory = null),
                  backgroundColor: const Color(0xFFFFDF95),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: searchController,
            onChanged: (value) => setState(() => searchQuery = value),
            decoration: InputDecoration(
              hintText: 'Cari nama produk atau warung...',
              prefixIcon: const Icon(Icons.search, color: buyerNavy),
              suffixIcon: IconButton(
                onPressed: () {
                  searchController.clear();
                  setState(() => searchQuery = '');
                },
                icon: const Icon(Icons.close),
              ),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: results.isEmpty
              ? const Center(
                  child: Text('Produk tidak ditemukan. Coba kata kunci lain.'),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  itemCount: results.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final product = results[index];
                    return Card(
                      color: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: Color(0xFFE5E7EB)),
                      ),
                      child: ListTile(
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(
                            product['image'] as String,
                            width: 54,
                            height: 54,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox(
                              width: 54,
                              height: 54,
                              child: Icon(
                                Icons.shopping_basket,
                                color: buyerNavy,
                              ),
                            ),
                          ),
                        ),
                        title: Text(
                          product['name'] as String,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          [
                            '${product['store']} • ${buyerRupiah(product['price'] as int)}',
                            if (BuyerLocalStore.shops[product['storeId']]
                                case final RmmShop shop)
                              shop.delivery,
                            'Stok: ${product['stock'] ?? 'Tersedia'}',
                          ].join('\n'),
                        ),
                        trailing: IconButton(
                          tooltip: 'Tambah ke keranjang',
                          icon: const Icon(
                            Icons.add_shopping_cart,
                            color: buyerNavy,
                          ),
                          onPressed: (product['stock'] as int) <= 0
                              ? null
                              : () async {
                                  final added = await chooseBuyerQuantity(
                                    context,
                                    product,
                                  );
                                  if (!mounted) return;
                                  if (added) {
                                    setState(() {});
                                    message(
                                      'Jumlah ${product['name']} tersimpan di keranjang.',
                                    );
                                  }
                                },
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildNotifications() {
    final inbox = widget.inbox;
    if (inbox != null) {
      return RefreshIndicator(
        onRefresh: _refreshOrders,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            RmmInboxPanel(
              inbox: inbox,
              onOrder: (id) async {
                if (!BuyerLocalStore.orders.any((o) => o['id'] == id)) {
                  await _refreshOrders();
                }
                if (!mounted) return;
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (ctx) => SafeArea(
                    child: FractionallySizedBox(
                      heightFactor: 0.72,
                      child: ValueListenableBuilder<int>(
                        valueListenable: BuyerLocalStore.orderRevision,
                        builder: (_, _, _) => _buildOrders(only: id),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      );
    }
    if (BuyerLocalStore.notifications.isEmpty) {
      return const Center(child: Text('Belum ada notifikasi pesanan.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: BuyerLocalStore.notifications.length,
      itemBuilder: (context, index) {
        final item = BuyerLocalStore.notifications[index];
        return Card(
          child: ListTile(
            leading: const Icon(Icons.notifications_active, color: buyerNavy),
            title: Text(item['title'] as String),
            subtitle: Text(item['message'] as String),
          ),
        );
      },
    );
  }

  Widget _buildCart() {
    final entries = BuyerLocalStore.cart.entries.toList();
    if (entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.shopping_bag_outlined,
                size: 72,
                color: buyerNavy,
              ),
              const SizedBox(height: 14),
              const Text(
                'Keranjang masih kosong',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text('Pilih produk dari beranda atau menu Cari Produk.'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Lihat produk'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ...entries.map((entry) {
          final key = entry.key;
          final item = entry.value;
          final product = item['product'] as Map<String, dynamic>;
          final qty = item['qty'] as int;
          // Ganti hanya gambar. Harga dan jumlah tetap sesuai pilihan pembeli.
          final latest = BuyerLocalStore.latest(product['id'].toString());
          final currentImage = (latest ?? product)['image'] as String;
          return Card(
            color: Colors.white,
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFFE5E7EB)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      currentImage,
                      width: 72,
                      height: 72,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(
                        width: 72,
                        height: 72,
                        child: Icon(Icons.shopping_basket, color: buyerNavy),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product['name'] as String,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (product['store'] != null)
                          Text(
                            product['store'].toString(),
                            style: const TextStyle(fontSize: 12),
                          ),
                        const SizedBox(height: 4),
                        Text(
                          buyerRupiah(product['price'] as int),
                          style: const TextStyle(
                            color: buyerNavy,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        _stockWarning(key, qty, product),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () async {
                            if (await chooseBuyerQuantity(context, product) &&
                                mounted) {
                              setState(() {});
                            }
                          },
                          icon: const Icon(Icons.edit_outlined, size: 15),
                          label: const Text('Ubah jumlah'),
                        ),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => setState(
                                () => BuyerLocalStore.changeQuantity(key, -1),
                              ),
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                            InkWell(
                              onTap: () async {
                                if (await chooseBuyerQuantity(
                                      context,
                                      product,
                                    ) &&
                                    mounted) {
                                  setState(() {});
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 8,
                                ),
                                child: Text(
                                  '$qty',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: !BuyerLocalStore.canIncrease(key)
                                  ? null
                                  : () => setState(
                                      () => BuyerLocalStore.changeQuantity(
                                        key,
                                        1,
                                      ),
                                    ),
                              icon: const Icon(
                                Icons.add_circle_outline,
                                color: buyerNavy,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Hapus barang',
                              onPressed: () => setState(
                                () => BuyerLocalStore.removeProduct(key),
                              ),
                              icon: const Icon(
                                Icons.delete_outline,
                                color: buyerRed,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 8),
        Card(
          color: Colors.white,
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _summaryRow(
                  'Jumlah barang',
                  '${BuyerLocalStore.totalQuantity}',
                ),
                const SizedBox(height: 8),
                _summaryRow('Subtotal', buyerRupiah(BuyerLocalStore.subtotal)),
                const _DeliveryRows(),
                const Divider(height: 24),
                _summaryRow(
                  'Total pembayaran',
                  BuyerLocalStore.payable == null
                      ? '—'
                      : buyerRupiah(BuyerLocalStore.payable!),
                  bold: true,
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: buyerNavy,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: BuyerLocalStore.cartClosed ? null : _checkout,
                    icon: const Icon(Icons.receipt_long),
                    label: Text(
                      BuyerLocalStore.cartClosed
                          ? 'Warung sedang tutup'
                          : 'Checkout sekarang',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _summaryRow(String label, String value, {bool bold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: bold ? buyerNavy : const Color(0xFF434751),
              fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _checkout() async {
    if (BuyerLocalStore.cart.isEmpty) return;
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const BuyerOrderDetailScreen()),
    );
    if (mounted) setState(() {});
  }

  Widget _buildOrders({String? only}) {
    final rows = BuyerLocalStore.orders
        .where((o) => only == null || o['id'] == only)
        .toList();
    if (only != null && rows.isEmpty) {
      return const Center(child: Text('Pesanan belum dapat dimuat.'));
    }
    if (rows.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.receipt_long_outlined, size: 72, color: buyerNavy),
              SizedBox(height: 14),
              Text(
                'Belum ada pesanan',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text('Pesanan akan muncul di sini setelah lo checkout.'),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final order = rows[index];
        final items = (order['items'] as List).cast<Map<String, dynamic>>();
        final date = order['date'] as DateTime;
        return Card(
          color: Colors.white,
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.receipt_long, color: buyerNavy),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Pesanan ${order['id']}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}',
                ),
                const SizedBox(height: 8),
                ...items.map(
                  (item) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text('${item['name']} × ${item['qty']}'),
                  ),
                ),
                const Divider(height: 22),
                Text('Warung: ${order['store'] ?? '-'}'),
                Text('Alamat: ${order['address']}'),
                if (order['distance_m'] != null) ...[
                  Text(
                    'Subtotal produk ${buyerRupiah((order['total'] as num).toInt() - (order['fee'] as num).toInt())}',
                  ),
                  Text(
                    'Ongkir · ${rmmDistance((order['distance_m'] as num).toInt())} · ${buyerRupiah((order['fee'] as num).toInt())}',
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        order['status'] as String,
                        style: const TextStyle(
                          color: buyerRed,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      buyerRupiah(order['total'] as int),
                      style: const TextStyle(
                        color: buyerNavy,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildProfile() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Center(
          child: CircleAvatar(
            radius: 42,
            backgroundColor: const Color(0xFFD7E2FF),
            child: const Icon(Icons.person_rounded, size: 48, color: buyerNavy),
          ),
        ),
        const SizedBox(height: 12),
        const Center(
          child: Text(
            'Profil Pembeli',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: buyerNavy,
            ),
          ),
        ),
        const SizedBox(height: 22),
        _profileField('Nama', nameController, Icons.person_outline),
        const SizedBox(height: 14),
        _profileField(
          'Nomor telepon',
          phoneController,
          Icons.phone_outlined,
          keyboardType: TextInputType.phone,
        ),
        const SizedBox(height: 14),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.location_on_outlined),
          title: const Text('Alamat dan pin pengiriman'),
          subtitle: Text(
            BuyerLocalStore.address.isEmpty
                ? 'Atur alamat kirim'
                : BuyerLocalStore.address,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Navigator.push<bool>(
              context,
              MaterialPageRoute(builder: (_) => const BuyerAddressScreen()),
            );
            if (mounted) setState(() {});
          },
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: buyerNavy,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: () {
              _saveProfile();
            },
            icon: const Icon(Icons.save_outlined),
            label: const Text('Simpan profil'),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _changePin,
          icon: const Icon(Icons.lock_outline),
          label: const Text('Ganti Password'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _logout,
          icon: const Icon(Icons.logout),
          label: const Text('Logout'),
        ),
        const SizedBox(height: 12),
        const Text(
          'Profil, alamat, dan riwayat pesanan tersimpan online. QRIS masih simulasi.',
          style: TextStyle(color: Color(0xFF737782), fontSize: 12),
        ),
      ],
    );
  }

  Future<void> _saveProfile() async {
    final newName = nameController.text.trim();
    final newPhone = phoneController.text.trim();
    if (newName.isEmpty || !RegExp(r'^08[0-9]{8,11}$').hasMatch(newPhone)) {
      message('Isi nama dan nomor HP 08xxxxxxxx dengan benar.');
      return;
    }
    try {
      await BuyerAccountStore.update(name: newName, phone: newPhone);
      BuyerLocalStore.name = newName;
      BuyerLocalStore.phone = newPhone;
      if (mounted) message('Profil berhasil disimpan.');
    } catch (e) {
      if (mounted) message(e.toString().replaceFirst('Bad state: ', ''));
    }
  }

  Future<void> _changePin() async {
    final controller = TextEditingController();
    // Wait for the route exit animation before disposing the text field.
    final dialogRoute = DialogRoute<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ganti Password'),
        content: TextField(
          controller: controller,
          obscureText: true,
          keyboardType: TextInputType.visiblePassword,
          decoration: const InputDecoration(
            labelText: 'Password baru (min. 8 karakter)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    final result = await Navigator.of(context).push<String>(dialogRoute);
    await dialogRoute.completed;
    controller.dispose();
    if (!mounted || result == null) return;
    if (!RmmAuth.validPassword(result)) {
      message('Password minimal 8 karakter, huruf dan angka.');
      return;
    }
    try {
      await BuyerAccountStore.update(
        name: BuyerLocalStore.name,
        phone: BuyerLocalStore.phone,
        pin: result,
      );
      if (mounted) message('Password berhasil diganti.');
    } catch (e) {
      if (mounted) message('$e');
    }
  }

  Future<void> _logout() async {
    try {
      await BuyerAccountStore.signOut();
    } catch (e) {
      if (mounted) message('Logout gagal: $e');
      return;
    }
    BuyerLocalStore.name = 'Sobat Madura';
    BuyerLocalStore.phone = '';
    BuyerLocalStore.address = '';
    BuyerLocalStore.cart.clear();
    BuyerLocalStore.setCatalog([]);
    BuyerLocalStore.orders.clear();
    BuyerLocalStore.notifications.clear();
    BuyerLocalStore.shops = {};
    BuyerLocalStore.selectedStore = null;
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Widget _profileField(
    String label,
    TextEditingController controller,
    IconData icon, {
    TextInputType? keyboardType,
    int maxLines = 1,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: buyerNavy),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
