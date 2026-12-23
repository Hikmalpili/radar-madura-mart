import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_radarmadura/buyer_pages.dart';
import 'package:new_radarmadura/rmm_pin.dart';
import 'package:new_radarmadura/rmm_report.dart';
import 'package:new_radarmadura/rmm_warung.dart';

RmmShop store(String id, int m, int cost, {String revision = '1'}) =>
    RmmShop.parse({
      'id': id,
      'name': 'Warung $id',
      'open': true,
      'shop_ready': true,
      'buyer_ready': true,
      'fee': cost,
      'distance_m': m,
      'quote': '$revision-$id',
    });
Map<String, dynamic> product(String id, String shop, int price) => {
  'id': id,
  'storeId': shop,
  'store': 'Warung $shop',
  'name': id,
  'price': price,
  'stock': 10,
  'image': '',
  'imageUrl': '',
};
void setupCart() {
  BuyerLocalStore.cart.clear();
  BuyerLocalStore.address = 'Jl. Contoh 8';
  BuyerLocalStore.shops = {
    'A': store('A', 650, 3000),
    'B': store('B', 1200, 5000),
  };
  final rows = [
    product('Beras', 'A', 73000),
    product('Gula', 'A', 15000),
    product('Kopi', 'B', 10000),
  ];
  BuyerLocalStore.setCatalog(rows);
  for (final row in rows) {
    BuyerLocalStore.setProductQuantity(row, row['id'] == 'Beras' ? 2 : 1);
  }
}

void small(WidgetTester t) {
  t.view.physicalSize = const Size(360, 700);
  t.view.devicePixelRatio = 1;
  addTearDown(() {
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
  });
}

Future<void> scroll(WidgetTester t, String label) async {
  await t.scrollUntilVisible(
    find.text(label),
    240,
    scrollable: find.byType(Scrollable).first,
  );
  await t.pumpAndSettle();
}

void main() {
  test('Format jarak menjaga batas ongkir satu meter', () {
    expect([0, 999, 1000, 1001, 1200, 2050, 3000].map(rmmDistance), [
      '0 m',
      '999 m',
      '1 km',
      '1,001 km',
      '1,2 km',
      '2,05 km',
      '3 km',
    ]);
    expect(store('A', 1250, 5000).delivery, '1,25 km · Ongkir Rp5.000');
  });
  test('Pin valid dapat diproyeksikan dan ditempel tanpa mengubah lokasi', () {
    for (final s in [
      '-6.2, 106.8',
      '0 0',
      '-7.12;112.00001',
      '82.122, -148.712',
    ]) {
      final p = RmmPoint.parse(s)!;
      final r = RmmPoint.fromWorld(p.world);
      expect(r.lat, closeTo(p.lat, 1e-8));
      expect(r.lng, closeTo(p.lng, 1e-8));
    }
    for (final s in [
      '',
      '0',
      '-6,23, 106,89',
      'NaN, 18',
      '80,Infinity',
      '-87,100',
      '2,181',
    ]) {
      expect(RmmPoint.parse(s), isNull);
    }
  });
  test(
    'Tarif per warung tetap walaupun jumlah atau jenis produk bertambah',
    () {
      setupCart();
      expect(BuyerLocalStore.shipping, 8000);
      expect(BuyerLocalStore.payable, 179000);
      expect(BuyerLocalStore.checkoutLines.map((item) => item['fee']), [
        3000,
        3000,
        5000,
      ]);
      BuyerLocalStore.changeQuantity('Gula', 1);
      expect(BuyerLocalStore.payable, 194000);
      BuyerLocalStore.removeProduct('Kopi');
      expect(BuyerLocalStore.shipping, 3000);
      expect(BuyerLocalStore.payable, 179000);
    },
  );
  test('Pin belum diatur atau warung tutup tidak dihitung gratis', () {
    setupCart();
    BuyerLocalStore.shops['A'] = const RmmShop(
      'A',
      'Warung A',
      true,
      buyerReady: true,
    );
    expect(BuyerLocalStore.payable, isNull);
    expect(BuyerLocalStore.needsAddress, isFalse);
    BuyerLocalStore.shops['A'] = const RmmShop('A', 'Warung A', false);
    expect(BuyerLocalStore.payable, isNull);
    setupCart();
    BuyerLocalStore.address = ' ';
    expect(BuyerLocalStore.payable, isNull);
    expect(BuyerLocalStore.needsAddress, isTrue);
  });
  test(
    'Perubahan pin dengan ongkir sama tetap membatalkan persetujuan lama',
    () async {
      setupCart();
      final previous = BuyerLocalStore.review;
      BuyerLocalStore.shops['B'] = store('B', 1200, 5000, revision: '2');
      expect(BuyerLocalStore.review, isNot(previous));
      await expectLater(
        BuyerLocalStore.checkout(previous),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'pesan',
            contains('berubah'),
          ),
        ),
      );
      expect(BuyerLocalStore.totalQuantity, 4);
    },
  );
  test(
    'Laporan memisahkan ongkir dari laba dan omzet serta mendukung data lama',
    () {
      final d = DateTime.utc(2026, 12, 20);
      final row = {
        'id': 's1',
        'status': 'completed',
        'source': 'online',
        'eligible': true,
        'total': 80000,
        'fee': 7000,
        'distance_m': 2100,
        'at': '2026-12-20T03:00:00Z',
        'items': [
          {'id': '1', 'qty': 1, 'subtotal': 73000, 'unit_cost': 53000},
        ],
      };
      final report = RmmReport.parse(ReportRange(d, d), [
        row,
        {...row, 'demo': true, 'id': 's2'},
      ]);
      expect(report.turnover, 73000);
      expect(report.profit, 20000);
      expect(report.demoTotal, 80000);
      final old = Map.of(row)
        ..remove('fee')
        ..remove('distance_m');
      expect(ReportSale(old).fee, 0);
      expect(ReportSale(old).distance, isNull);
    },
  );
  testWidgets(
    'Peta harus dipilih secara eksplisit dan koordinat tetap bisa dipakai tanpa peta',
    (t) async {
      small(t);
      RmmPoint? picked;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  picked = await Navigator.push<RmmPoint>(
                    ctx,
                    MaterialPageRoute(
                      builder: (_) => RmmPinPage(
                        seller: true,
                        address: 'Jl. Contoh',
                        tileBuilder: (path, fallback) => path.contains('/11/')
                            ? const SizedBox.expand()
                            : fallback,
                      ),
                    ),
                  );
                },
                child: const Text('Pilih'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Pilih'));
      await t.pumpAndSettle();
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await t.tapAt(const Offset(100, 210));
      await t.pumpAndSettle();
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      await t.tap(find.byTooltip('Perbesar'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Coba lagi'), findsOneWidget);
      await t.tap(find.byTooltip('Coba lagi'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Coba lagi'), findsOneWidget);
      await t.tap(find.text('Masukkan koordinat'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'abc');
      await t.tap(find.text('Tampilkan'));
      await t.pumpAndSettle();
      expect(find.textContaining('Periksa lintang'), findsOneWidget);
      await t.enterText(find.byType(TextField), '-6.21, 106.8');
      await t.tap(find.text('Tampilkan'));
      await t.pumpAndSettle();
      await t.tap(find.text('Gunakan titik ini'));
      await t.pumpAndSettle();
      expect(picked?.label, '-6.210000, 106.800000');
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Dua warung, rincian ongkir dan total sampai QRIS. QRIS lama ditolak bila pin berubah.',
    (t) async {
      small(t);
      setupCart();
      await t.pumpWidget(const MaterialApp(home: BuyerOrderDetailScreen()));
      await scroll(t, 'Bayar dengan QRIS (Simulasi)');
      expect(find.text('Total ongkir Rp 8.000'), findsOneWidget);
      expect(find.text('Rp 179.000'), findsOneWidget);
      await t.tap(find.text('Bayar dengan QRIS (Simulasi)'));
      await t.pumpAndSettle();
      expect(find.text('Total: Rp 179.000'), findsOneWidget);
      BuyerLocalStore.shops['A'] = store('A', 2010, 7000, revision: '2');
      BuyerLocalStore.catalogRevision.value++;
      await t.pumpAndSettle();
      await t.tap(find.text('Simulasikan Pembayaran Berhasil'));
      await t.pumpAndSettle();
      expect(find.textContaining('Rincian berubah'), findsOneWidget);
      expect(find.text('Rp 183.000'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Tampilkan bantuan saat warung belum memasang pin dan pulihkan saat pin masuk',
    (t) async {
      small(t);
      setupCart();
      BuyerLocalStore.shops['B'] = const RmmShop(
        'B',
        'Warung B',
        true,
        buyerReady: true,
      );
      await t.pumpWidget(const MaterialApp(home: BuyerOrderDetailScreen()));
      await scroll(t, 'Muat ulang ongkir');
      expect(find.text('Penjual belum mengatur pin warung'), findsOneWidget);
      expect(find.text('Bayar dengan QRIS (Simulasi)'), findsNothing);
      BuyerLocalStore.shops['B'] = store('B', 1200, 5000);
      BuyerLocalStore.catalogRevision.value++;
      await t.pumpAndSettle();
      expect(find.text('Bayar dengan QRIS (Simulasi)'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
