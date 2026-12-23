import 'dart:math';

import 'rmm_catalog.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:flutter/material.dart';

class SellerKasirScreen extends StatefulWidget {
  const SellerKasirScreen({super.key});
  @override
  State<SellerKasirScreen> createState() => _SellerKasirScreenState();
}

class _SellerKasirScreenState extends State<SellerKasirScreen> {
  static const navy = Color(0xFF00336F);
  static const red = Color(0xFFDD2E36);
  final search = TextEditingController();
  String category = 'Semua';
  String payment = 'Tunai';
  final Map<String, int> cart = {};
  final List<Map<String, dynamic>> products = [];
  bool loading = true;
  bool busy = false;
  String? error;
  String? requestId;
  bool get locked => busy || requestId != null;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (locked) return;
    if (!mounted) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final rows = await RmmCatalog.sellerProducts();
      if (!mounted) return;
      setState(() {
        products
          ..clear()
          ..addAll(rows.where((p) => p['active'] == true));
        cart.clear();
        category = 'Semua';
      });
    } catch (e) {
      if (mounted)
        setState(() {
          error = 'Gagal memuat katalog: $e';
          products.clear();
          cart.clear();
        });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  int get total => products.fold(
    0,
    (sum, p) => sum + (p['price'] as int) * (cart[p['id']] ?? 0),
  );
  int get count => cart.values.fold(0, (a, b) => a + b);
  String money(int n) {
    final s = n.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      b.write(s[i]);
      final left = s.length - i - 1;
      if (left > 0 && left % 3 == 0) b.write('.');
    }
    return 'Rp${b.toString()}';
  }

  List<Map<String, dynamic>> get shown => products
      .where(
        (p) =>
            (category == 'Semua' || p['category'] == category) &&
            p['name'].toString().toLowerCase().contains(
              search.text.toLowerCase(),
            ),
      )
      .toList();
  void add(Map<String, dynamic> p) {
    if (locked || loading) return;
    final name = p['id'] as String;
    final qty = cart[name] ?? 0;
    if (qty >= p['stock']) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Stok tidak mencukupi')));
      return;
    }
    setState(() => cart[name] = qty + 1);
  }

  void finish() {
    if (cart.isEmpty || busy || loading) return;
    if (requestId != null) {
      complete();
      return;
    }
    if (payment == 'QRIS') {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Pembayaran QRIS'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 170,
                height: 170,
                color: const Color(0xFFF0F3F8),
                child: const Icon(Icons.qr_code_2, size: 130, color: navy),
              ),
              const SizedBox(height: 12),
              Text(
                money(total),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'QRIS manual: ikon ini bukan kode pembayaran. Gunakan QRIS resmi warung dan pastikan pembayaran diterima sebelum mencatat transaksi.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                complete();
              },
              child: const Text('Konfirmasi dibayar'),
            ),
          ],
        ),
      );
    } else {
      complete();
    }
  }

  Future<void> complete() async {
    if (busy || cart.isEmpty || loading) return;
    final rng = Random.secure();
    requestId ??=
        '${DateTime.now().microsecondsSinceEpoch}-${List.generate(16, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    final items = products
        .where((p) => (cart[p['id']] ?? 0) > 0)
        .map(
          (p) => <String, dynamic>{
            'id': p['id'],
            'qty': cart[p['id']],
            'price': p['price'],
          },
        )
        .toList();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final receipt = await RmmCatalog.posSale(requestId!, items, payment);
      if (!mounted) return;
      setState(() {
        requestId = null;
        busy = false;
        cart.clear();
      });
      await load();
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Transaksi tercatat'),
          content: Text(
            'No. transaksi: ${receipt['id']}\nPembayaran: ${receipt['payment']}\nTotal: ${money((receipt['total'] as num).toInt())}\nStok telah diperbarui di database.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Selesai'),
            ),
          ],
        ),
      );
    } on PostgrestException catch (e) {
      if (!mounted) return;
      // Server-side validation failures abort the entire transaction.
      if (e.code == 'P0001' || e.code == '22P02' || e.code == '22003') {
        setState(() {
          requestId = null;
          busy = false;
        });
        await load();
        if (mounted) setState(() => error = e.message);
      } else {
        setState(() {
          busy = false;
          error =
              'Hasil belum pasti. Tekan Coba lagi untuk transaksi yang sama: ${e.message}';
        });
      }
    } catch (e) {
      if (mounted)
        setState(() {
          busy = false;
          error =
              'Hasil belum pasti. Tekan Coba lagi untuk transaksi yang sama: $e';
        });
    } finally {
      if (mounted && busy) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !locked,
    child: Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      appBar: AppBar(
        title: const Text('Kasir Toko'),
        actions: [
          IconButton(
            onPressed: locked || loading ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
        backgroundColor: Colors.white,
        foregroundColor: navy,
        elevation: 0,
      ),
      body: Column(
        children: [
          if (loading || busy) const LinearProgressIndicator(),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(error!, style: const TextStyle(color: red)),
            ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: TextField(
              controller: search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Cari produk...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children:
                  [
                        'Semua',
                        ...products.map((p) => p['category'] as String).toSet(),
                      ]
                      .map(
                        (c) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: ChoiceChip(
                            label: Text(c),
                            selected: category == c,
                            onSelected: (_) => setState(() => category = c),
                          ),
                        ),
                      )
                      .toList(),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(14),
              children: shown
                  .map(
                    (p) => Card(
                      color: Colors.white,
                      child: ListTile(
                        title: Text(
                          p['name'],
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          '${money(p['price'])} • Stok: ${p['stock']} ${p['unit']}',
                        ),
                        trailing: IconButton(
                          onPressed: locked || loading ? null : () => add(p),
                          icon: const Icon(
                            Icons.add_circle,
                            color: navy,
                            size: 30,
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Keranjang ($count item)'),
                    Text(
                      money(total),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 20,
                        color: navy,
                      ),
                    ),
                  ],
                ),
                if (cart.isNotEmpty)
                  ...cart.entries.map(
                    (e) => Row(
                      children: [
                        Expanded(
                          child: Text(
                            products.firstWhere((p) => p['id'] == e.key)['name']
                                as String,
                          ),
                        ),
                        Text('${e.value}x'),
                        IconButton(
                          onPressed: locked
                              ? null
                              : () => setState(
                                  () => e.value <= 1
                                      ? cart.remove(e.key)
                                      : cart[e.key] = e.value - 1,
                                ),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        IconButton(
                          onPressed: locked
                              ? null
                              : () {
                                  final p = products.firstWhere(
                                    (p) => p['id'] == e.key,
                                  );
                                  add(p);
                                },
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('Pembayaran'),
                    const Spacer(),
                    ChoiceChip(
                      label: const Text('Tunai'),
                      selected: payment == 'Tunai',
                      onSelected: locked
                          ? null
                          : (_) => setState(() => payment = 'Tunai'),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('QRIS'),
                      selected: payment == 'QRIS',
                      onSelected: locked
                          ? null
                          : (_) => setState(() => payment = 'QRIS'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ElevatedButton(
                  onPressed: cart.isEmpty || busy || loading ? null : finish,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: navy,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.all(15),
                  ),
                  child: Text(
                    requestId != null
                        ? 'Coba lagi transaksi yang sama'
                        : 'Bayar ${money(total)}',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
