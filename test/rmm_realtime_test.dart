import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_radarmadura/buyer_pages.dart';
import 'package:new_radarmadura/rmm_realtime.dart';
import 'package:new_radarmadura/seller_extra_pages.dart';
import 'package:new_radarmadura/seller_feed.dart';
import 'package:new_radarmadura/seller_products_screen.dart';

class TestFeed extends SellerFeed {
  TestFeed() : super('local');
  void send() => notifyListeners();
}

Map<String, dynamic> product(int stock, {int price = 72000}) => {
  'name': 'Beras 5 kg',
  'price': price,
  'id': 'p1',
  'stock': stock,
  'store': 'Berkah',
  'image': '',
  'imageUrl': '',
  'unit': 'pcs',
  'category': 'Sembako',
  'active': true,
  'capital': 61000,
};

void main() {
  test('Topik pesanan dan stok disaring sesuai pemilik dan peran', () {
    RmmChange? buyer(String t) => rmmChangeFor(t, 'b', seller: false);
    RmmChange? seller(String t) => rmmChangeFor(t, 's', seller: true);
    expect(buyer('orders:b'), RmmChange.orders);
    expect(buyer('orders:s'), isNull);
    expect(buyer('inventory:s'), isNull);
    expect(buyer('catalog'), RmmChange.catalog);
    expect(seller('orders:s'), RmmChange.orders);
    expect(seller('orders:b'), isNull);
    expect(seller('catalog'), isNull);
    expect(seller('sales:s'), RmmChange.sales);
    expect(seller('inventory:s'), RmmChange.catalog);
    expect(seller('categories'), RmmChange.catalog);
    expect(seller('unknown'), isNull);
  });

  testWidgets('Sinyal ganda, perubahan saat memuat dan penutupan sesi', (
    tester,
  ) async {
    final requests = <Set<RmmChange>>[];
    final gate = Completer<void>();
    final batch = RmmBatch((changes) async {
      requests.add(changes);
      await gate.future;
    });
    const tick = Duration(milliseconds: 270);
    batch.add([RmmChange.orders]);
    batch.add([RmmChange.catalog, RmmChange.orders]);
    await tester.pump(tick);
    expect(requests, [
      {RmmChange.orders, RmmChange.catalog},
    ]);
    batch.add([RmmChange.sales]);
    await tester.pump(tick);
    expect(requests, hasLength(1));
    gate.complete();
    await tester.pump();
    await tester.pump(tick);
    expect(requests.last, {RmmChange.sales});
    batch.add([RmmChange.orders]);
    batch.close();
    await tester.pump(tick);
    expect(requests, hasLength(2));
  });

  testWidgets(
    'Stok dan harga baru tidak mengganti jumlah dan harga yang disetujui',
    (tester) async {
      BuyerLocalStore.cart.clear();
      BuyerLocalStore.setCatalog([product(7)]);
      expect(BuyerLocalStore.setProductQuantity(product(7), 3), isTrue);
      await tester.pumpWidget(
        const MaterialApp(home: BuyerSectionScreen(index: 3)),
      );
      BuyerLocalStore.setCatalog([product(1)]);
      await tester.pump();
      expect(find.textContaining('Stok tersisa 1'), findsOneWidget);
      expect(BuyerLocalStore.totalQuantity, 3);
      expect(BuyerLocalStore.canIncrease('p1'), isFalse);
      BuyerLocalStore.changeQuantity('p1', -1);
      expect(BuyerLocalStore.totalQuantity, 2);
      BuyerLocalStore.setCatalog([product(7, price: 75000)]);
      await tester.pump();
      expect(find.textContaining('Harga berubah'), findsOneWidget);
      expect(BuyerLocalStore.subtotal, 144000);
      BuyerLocalStore.setCatalog([]);
      await tester.pump();
      expect(find.textContaining('Produk tidak tersedia'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      BuyerLocalStore.cart.clear();
      BuyerLocalStore.setCatalog([]);
    },
  );

  testWidgets('Daftar pesanan dan detail yang terbuka ikut berubah', (
    tester,
  ) async {
    final feed = TestFeed();
    const order = <String, dynamic>{
      'id': 'o1',
      'buyerName': 'Uji',
      'total': 144000,
      'status': 'Pesanan Baru',
      'items': <Map<String, dynamic>>[],
    };
    await tester.pumpWidget(MaterialApp(home: SellerOrdersPage(feed: feed)));
    expect(find.textContaining('Belum ada pesanan'), findsOneWidget);
    feed.orders = [order];
    feed.send();
    await tester.pump();
    expect(feed.newOrderCount, 1);
    await tester.tap(find.textContaining('Uji'));
    await tester.pumpAndSettle();
    feed.orders = [
      {...order, 'status': 'Diterima'},
    ];
    feed.send();
    await tester.pumpAndSettle();
    expect(find.text('Diterima'), findsWidgets);
    expect(feed.newOrderCount, 0);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('Diterima'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    feed.dispose();
  });

  testWidgets(
    'Peringatan penjual mengikuti ambang 5 dan stok yang dipulihkan',
    (tester) async {
      final feed = TestFeed()..products = [product(7)];
      await tester.pumpWidget(
        MaterialApp(home: SellerNotificationsPage(feed: feed)),
      );
      expect(find.textContaining('Belum ada stok'), findsOneWidget);
      feed.products = [product(5)];
      feed.send();
      await tester.pump();
      await tester.tap(find.text('Beras 5 kg'));
      await tester.pumpAndSettle();
      expect(find.text('Sisa 5 pcs'), findsOneWidget);
      feed.products = [product(7)];
      feed.send();
      await tester.pump();
      expect(find.textContaining('Belum ada produk'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      feed.dispose();
    },
  );

  testWidgets('Pembaruan katalog mempertahankan pencarian penjual', (
    tester,
  ) async {
    final feed = TestFeed()
      ..products = [product(8)]
      ..categories = ['Semua', 'Sembako']
      ..inventoryReady = true;
    await tester.pumpWidget(
      MaterialApp(
        home: ListenableBuilder(
          listenable: feed,
          builder: (_, _) => SellerProductsScreen(feed: feed),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'beras');
    feed.products = [product(4)];
    feed.send();
    await tester.pump();
    expect(find.text('beras'), findsOneWidget);
    expect(find.text('Beras 5 kg'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    feed.dispose();
  });

  testWidgets('Pembacaan yang gagal dicoba lagi satu kali', (tester) async {
    var reads = 0;
    final batch = RmmBatch((changes) async {
      reads++;
      if (reads == 1) throw StateError('simulasi kegagalan');
    });
    batch.add({RmmChange.orders});
    await tester.pump(const Duration(milliseconds: 300));
    expect(reads, 1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(reads, 2);
    batch.close();
  });

  testWidgets('Form tambah produk menjaga draf saat stok berubah', (
    tester,
  ) async {
    final feed = TestFeed()
      ..products = [product(7)]
      ..categories = ['Semua', 'Sembako']
      ..inventoryReady = true;
    await tester.pumpWidget(
      MaterialApp(
        home: ListenableBuilder(
          listenable: feed,
          builder: (_, _) => SellerProductsScreen(feed: feed),
        ),
      ),
    );
    await tester.tap(find.text('Produk'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Produk baru');
    feed.products = [product(3)];
    feed.categories = ['Semua', 'Kopi'];
    feed.send();
    await tester.pumpAndSettle();
    expect(find.text('Produk baru'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    feed.dispose();
  });

  testWidgets('Pesanan Saya berubah tanpa menutup halaman', (tester) async {
    BuyerLocalStore.orders.clear();
    await tester.pumpWidget(
      const MaterialApp(home: BuyerSectionScreen(index: 2)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Belum ada pesanan'), findsOneWidget);
    BuyerLocalStore.orders.add({
      'id': 'simulasi-1',
      'status': 'Pesanan Baru',
      'date': DateTime(2026),
      'store': 'Berkah',
      'address': 'Alamat uji',
      'total': 144000,
      'items': [
        {'name': 'Beras', 'qty': 2},
      ],
    });
    BuyerLocalStore.orderRevision.value++;
    await tester.pump();
    expect(find.text('Pesanan Baru'), findsOneWidget);
    BuyerLocalStore.orders.single['status'] = 'Diterima';
    BuyerLocalStore.orderRevision.value++;
    await tester.pump();
    expect(find.text('Diterima'), findsOneWidget);
    expect(find.text('Pesanan Baru'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    BuyerLocalStore.orders.clear();
  });
}
