import 'rmm_pin.dart';
import 'rmm_warung.dart';

import 'package:flutter/material.dart';

import 'seller_local_store.dart';
import 'order_bridge.dart';
import 'seller_feed.dart';

const sellerNavy = Color(0xFF174A91);

Widget _line(String label, Object? value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 10),
  child: Row(
    children: [
      Expanded(
        child: Text(label, style: const TextStyle(color: Colors.grey)),
      ),
      Flexible(
        child: Text(
          '${value ?? '-'}',
          textAlign: TextAlign.right,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    ],
  ),
);

class SellerLowStockPage extends AnimatedWidget {
  const SellerLowStockPage({super.key, required SellerFeed feed})
    : super(listenable: feed);
  SellerFeed get feed => listenable as SellerFeed;
  Future<void> load() => feed.refreshInventory();

  @override
  Widget build(BuildContext context) {
    final products = feed.lowStock;
    return Scaffold(
      appBar: AppBar(title: const Text('Stok Menipis')),
      body: RefreshIndicator(
        onRefresh: load,
        child: feed.inventoryError != null
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [ListTile(title: Text(feed.inventoryError!))],
              )
            : products.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  Padding(
                    padding: EdgeInsets.all(30),
                    child: Text(
                      'Belum ada produk dengan stok 5 atau kurang dari data tersimpan.',
                    ),
                  ),
                ],
              )
            : ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: products.length,
                itemBuilder: (context, i) {
                  final p = products[i];
                  return Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.warning_amber,
                        color: Colors.orange,
                      ),
                      title: Text('${p['name']}'),
                      subtitle: Text('Kategori: ${p['category']}'),
                      trailing: Text(
                        'Sisa ${p['stock']} ${p['unit'] ?? 'pcs'}',
                        style: const TextStyle(
                          color: Colors.red,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class SellerOrderDetailPage extends StatefulWidget {
  const SellerOrderDetailPage({
    super.key,
    required this.order,
    required this.feed,
  });
  final SellerFeed feed;
  final Map<String, dynamic> order;
  @override
  State<SellerOrderDetailPage> createState() => _SellerOrderDetailPageState();
}

class _SellerOrderDetailPageState extends State<SellerOrderDetailPage> {
  late String status = '${widget.order['status']}';
  bool saving = false;
  int dropdownRevision = 0;
  bool missing = false;
  @override
  void initState() {
    super.initState();
    widget.feed.addListener(_update);
    _sync();
  }

  void _sync() {
    final matches = widget.feed.orders.where(
      (o) => o['id'] == widget.order['id'],
    );
    missing = matches.isEmpty;
    if (!missing) status = matches.first['status'] as String;
  }

  void _update() {
    if (mounted && !saving) setState(_sync);
  }

  @override
  void dispose() {
    widget.feed.removeListener(_update);
    super.dispose();
  }

  Future<void> change(String value) async {
    if (saving || missing || !widget.feed.active) return;
    final source = widget.feed;
    setState(() => saving = true);
    var success = false;
    try {
      await OrderBridge.updateStatus('${widget.order['id']}', value);
      success = true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      await source.refreshOrders();
      if (success && value == 'Dibatalkan') await source.refreshInventory();
      if (mounted) {
        setState(() {
          saving = false;
          dropdownRevision++;
          _sync();
          if (success && source.orderError != null) status = value;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (missing) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pesanan')),
        body: const Center(child: Text('Pesanan tidak tersedia.')),
      );
    }
    final items = (widget.order['items'] as List?) ?? [];
    return Scaffold(
      appBar: AppBar(title: Text('Pesanan ${widget.order['id']}')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _line('Pembeli', widget.order['buyerName']),
          _line('Telepon', widget.order['buyerPhone']),
          _line('Warung', widget.order['store']),
          _line('Alamat kirim', widget.order['address']),
          _line('Pembayaran', widget.order['payment']),
          const Divider(),
          const Text(
            'Rincian produk',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          ...items.map((raw) {
            final item = Map<String, dynamic>.from(raw as Map);
            return ListTile(
              title: Text('${item['name']}'),
              subtitle: Text(
                '${item['qty']} × ${SellerLocalStore.money((item['price'] as num).toInt())}',
              ),
            );
          }),
          if (widget.order['distance_m'] != null) ...[
            _line(
              'Subtotal produk',
              SellerLocalStore.money(
                (widget.order['total'] as num).toInt() -
                    (widget.order['fee'] as num).toInt(),
              ),
            ),
            _line(
              'Jarak lurus',
              rmmDistance((widget.order['distance_m'] as num).toInt()),
            ),
            _line(
              'Ongkir',
              SellerLocalStore.money((widget.order['fee'] as num).toInt()),
            ),
          ],
          _line(
            'Total',
            SellerLocalStore.money((widget.order['total'] as num).toInt()),
          ),
          _line('Status', status),
          if (widget.feed.orderError != null)
            TextButton(
              onPressed: widget.feed.refreshOrders,
              child: const Text('Status belum diperbarui. Coba lagi'),
            ),
          const SizedBox(height: 12),
          const Text('Ubah status pesanan'),
          DropdownButtonFormField<String>(
            key: ValueKey('$status-$dropdownRevision'),
            initialValue: status,
            items: OrderBridge.allowedStatuses(status)
                .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                .toList(),
            onChanged: saving || OrderBridge.allowedStatuses(status).length == 1
                ? null
                : (v) async {
                    if (v == null || v == status) return;
                    if (v == 'Dibatalkan') {
                      final before = status;
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Batalkan pesanan?'),
                          content: const Text(
                            'Stok yang dipesan akan dikembalikan. Tindakan tidak dapat dibatalkan.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('Kembali'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Batalkan pesanan'),
                            ),
                          ],
                        ),
                      );
                      if (!mounted || confirmed != true || status != before) {
                        if (mounted) setState(() => dropdownRevision++);
                        return;
                      }
                    }
                    await change(v);
                  },
          ),
        ],
      ),
    );
  }
}

class SellerOrdersPage extends AnimatedWidget {
  const SellerOrdersPage({super.key, required SellerFeed feed})
    : super(listenable: feed);
  SellerFeed get feed => listenable as SellerFeed;
  Future<void> load() => feed.refreshOrders();
  List<Map<String, dynamic>> get current => feed.orders;
  bool get loading => feed.loadingOrders;
  String? get error => feed.orderError;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Pesanan Masuk'),
      automaticallyImplyLeading: false,
      actions: [IconButton(onPressed: load, icon: const Icon(Icons.refresh))],
    ),
    body: RefreshIndicator(
      onRefresh: load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (loading) const LinearProgressIndicator(),
          if (error != null)
            Text(error!, style: const TextStyle(color: Colors.red)),
          if (current.isEmpty)
            const Padding(
              padding: EdgeInsets.all(25),
              child: Text(
                'Belum ada pesanan untuk akun warung ini. Tarik ke bawah untuk memuat ulang.',
              ),
            ),
          ...current.map(
            (o) => Card(
              child: ListTile(
                leading: const Icon(Icons.receipt_long, color: sellerNavy),
                title: Text('${o['buyerName']} • ${o['id']}'),
                subtitle: Text(
                  '${(o['items'] as List?)?.length ?? 0} produk • ${o['status']}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          SellerOrderDetailPage(order: o, feed: feed),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class SellerNotificationsPage extends AnimatedWidget {
  const SellerNotificationsPage({super.key, required SellerFeed feed})
    : super(listenable: feed);
  SellerFeed get feed => listenable as SellerFeed;
  Future<void> load() => feed.refresh();
  List<Map<String, dynamic>> get orders => feed.orders;
  List<Map<String, dynamic>> get products => feed.lowStock;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifikasi')),
    body: RefreshIndicator(
      onRefresh: load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (feed.error != null)
            Text(feed.error!, style: const TextStyle(color: Colors.red)),
          RmmInboxPanel(
            inbox: feed.inbox,
            onOrder: (id) async {
              final order = feed.orders.where((o) => o['id'] == id).firstOrNull;
              if (order == null) {
                await load();
                if (!context.mounted) return;
              }
              final found = feed.orders.where((o) => o['id'] == id).firstOrNull;
              if (found == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Pesanan belum dapat dimuat.')),
                );
                return;
              }
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      SellerOrderDetailPage(order: found, feed: feed),
                ),
              );
            },
          ),
          const Divider(height: 26),
          const Text(
            'Peringatan stok',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          if (products.isEmpty)
            const ListTile(title: Text('Belum ada stok menipis')),
          ...products.map(
            (p) => ListTile(
              leading: const Icon(Icons.warning_amber, color: Colors.orange),
              title: Text('${p['name']}'),
              subtitle: Text('Stok tersisa ${p['stock']}'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SellerLowStockPage(feed: feed),
                ),
              ),
            ),
          ),
          const Divider(),
          const Text(
            'Riwayat pesanan warung',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          if (orders.isEmpty)
            const ListTile(title: Text('Belum ada pesanan masuk')),
          ...orders.map(
            (o) => ListTile(
              leading: const Icon(Icons.shopping_bag_outlined),
              title: Text('${o['buyerName']}'),
              subtitle: Text('${o['id']} • ${o['status']}'),
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SellerOrderDetailPage(order: o, feed: feed),
                  ),
                );
                await load();
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class ShopSwitch extends StatelessWidget {
  const ShopSwitch({super.key, required this.feed});
  final SellerFeed feed;
  Future<void> change(BuildContext context, bool desired) async {
    if (!desired) {
      final close = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Tutup warung sekarang?'),
          content: const Text(
            'Pesanan online baru berhenti sampai dibuka lagi. Kasir dan pesanan yang sudah masuk tetap bisa diproses.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tutup warung'),
            ),
          ],
        ),
      );
      if (close != true || !context.mounted) return;
    }
    final ok = await feed.setOpen(desired);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? (desired ? 'Warung sudah buka.' : 'Warung sudah tutup.')
              : 'Cek ulang status warung.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: feed,
    builder: (context, _) {
      final shop = feed.store;
      if (feed.statusError != null) {
        return ListTile(
          title: Text(feed.statusError!),
          trailing: IconButton(
            onPressed: feed.loadStatus,
            icon: const Icon(Icons.refresh),
          ),
        );
      }
      if (shop == null) return const LinearProgressIndicator();
      final open = shop.open;
      return Card(
        margin: const EdgeInsets.only(bottom: 20),
        elevation: 0,
        color: open ? const Color(0xffe8f7ee) : const Color(0xfff0f3ff),
        child: SwitchListTile(
          title: Text(
            open ? 'Warung buka' : 'Warung tutup',
            style: const TextStyle(
              color: sellerNavy,
              fontWeight: FontWeight.bold,
            ),
          ),
          subtitle: Text(
            feed.savingOpen
                ? 'Menyimpan…'
                : open
                ? 'Menerima pesanan online'
                : 'Pesanan baru dinonaktifkan',
          ),
          value: open,
          onChanged: feed.savingOpen ? null : (v) => change(context, v),
        ),
      );
    },
  );
}

class SellerShopPage extends StatefulWidget {
  const SellerShopPage({super.key, required this.feed, required this.onLogout});
  final SellerFeed feed;
  final Future<void> Function() onLogout;
  @override
  State<SellerShopPage> createState() => _SellerShopPageState();
}

class _SellerShopPageState extends State<SellerShopPage> {
  final name = TextEditingController();
  final address = TextEditingController();
  final phone = TextEditingController();
  final hours = TextEditingController();
  bool loaded = false;
  bool saving = false;
  RmmPoint? point;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final shop = await SellerLocalStore.shop();
    if (!mounted) return;
    name.text = shop['name'] ?? 'Warung Madura Berkah';
    address.text = shop['address'] ?? '';
    phone.text = shop['phone'] ?? '';
    hours.text = shop['hours'] ?? '24 Jam';
    if (mounted) setState(() => loaded = true);
  }

  Future<void> save() async {
    try {
      if (saving) return;
      final pin = point;
      if (pin == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Atur pin warung terlebih dahulu.')),
        );
        return;
      }
      setState(() => saving = true);
      await SellerLocalStore.saveShop({
        'name': name.text.trim(),
        'address': address.text.trim(),
        'phone': phone.text.trim(),
        'hours': hours.text.trim(),
      }, pin);
      await widget.feed.refreshInventory();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profil warung tersimpan di Supabase')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal menyimpan: $e')));
      }
    } finally {
      if (mounted && saving) setState(() => saving = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    address.dispose();
    phone.dispose();
    hours.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Akun Warung'),
      automaticallyImplyLeading: false,
    ),
    body: loaded
        ? SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.storefront, size: 65, color: sellerNavy),
                const SizedBox(height: 18),
                ShopSwitch(feed: widget.feed),
                TextField(
                  controller: name,
                  enabled: !saving,
                  decoration: const InputDecoration(
                    labelText: 'Nama warung',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: address,
                  enabled: !saving,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Alamat warung',
                    border: OutlineInputBorder(),
                  ),
                ),
                RmmPinField(
                  key: const ValueKey('pin-warung'),
                  seller: true,
                  address: address,
                  enabled: !saving,
                  onChanged: (value) => point = value,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phone,
                  readOnly: true,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Nomor telepon',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: hours,
                  enabled: !saving,
                  decoration: const InputDecoration(
                    labelText: 'Jam buka',
                    helperText:
                        'Keterangan saja. Status diatur lewat tombol di atas.',
                    helperMaxLines: 2,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: saving ? null : save,
                  child: Text(saving ? 'Menyimpan…' : 'Simpan Profil'),
                ),
                const SizedBox(height: 22),
                OutlinedButton.icon(
                  icon: const Icon(Icons.logout),
                  label: const Text('Logout Akun Warung'),
                  onPressed: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Logout dari warung?'),
                        content: const Text(
                          'Data warung tersimpan di Supabase. Masuk kembali menggunakan email dan password.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Batal'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Logout'),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true && mounted) await widget.onLogout();
                  },
                ),
              ],
            ),
          )
        : const Center(child: CircularProgressIndicator()),
  );
}
