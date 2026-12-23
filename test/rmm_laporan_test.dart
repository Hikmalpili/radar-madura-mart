import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_radarmadura/buyer_pages.dart';
import 'package:new_radarmadura/rmm_report.dart';
import 'package:new_radarmadura/rmm_warung.dart';
import 'package:new_radarmadura/seller_extra_pages.dart';
import 'package:new_radarmadura/seller_feed.dart';
import 'package:new_radarmadura/seller_report.dart';

Map<String, dynamic> sale(
  String id, {
  int? cost = 53000,
  String channel = 'pos',
  String status = 'completed',
  bool demo = false,
  bool paid = true,
  String at = '2026-12-16T17:32:50Z',
}) => {
  'id': id,
  'total': 140000,
  'method': demo ? 'QRIS (simulasi)' : 'Tunai',
  'source': channel,
  'status': status,
  'at': at,
  'eligible': paid,
  'demo': demo,
  'items': [
    {
      'id': 'beras',
      'name': 'Beras 5 kg',
      'qty': 2,
      'subtotal': 140000,
      'unit_cost': cost,
    },
  ],
};
Map<String, dynamic> note(String event, {bool seen = false}) => {
  'id': 'notif-$event',
  'order': 'ABCDE12345',
  'event': event,
  'store': 'Warung A',
  'at': '2026-12-16T20:10:56Z',
  'seen': seen,
};

class DemoFeed extends SellerFeed {
  DemoFeed() : super('dummy');
  @override
  bool get active => true;
  @override
  Future<RmmReport> report(ReportRange range) async =>
      RmmReport.parse(range, [sale('Bulan')]);
  void push() => notifyListeners();
  @override
  Future<bool> setOpen(bool open) async {
    store = RmmShop('sid', 'Berkah', open);
    notifyListeners();
    return true;
  }
}

void main() {
  final d = DateTime.utc(2026, 12, 17);
  final dates = ReportRange(d, d);
  test('WIB, Senin, awal bulan, pergantian tahun', () {
    expect(dayKey(wib(DateTime.utc(2026, 12, 16, 17))), d);
    expect(
      ReportRange.current(ReportPeriod.week, d).start,
      DateTime.utc(2026, 12, 14),
    );
    expect(
      ReportRange.current(ReportPeriod.week, DateTime.utc(2027, 1, 1)).start,
      DateTime.utc(2026, 12, 28),
    );
    expect(ReportRange.current(ReportPeriod.month, d).days, 17);
    expect(
      ReportRange(DateTime.utc(2024, 1, 1), DateTime.utc(2024, 12, 31)).days,
      366,
    );
  });
  test('Omzet dan laba hanya kasir serta online lunas dan selesai', () {
    final r = RmmReport.parse(dates, [
      sale('A'),
      sale('B', channel: 'online'),
      sale('C', channel: 'online', demo: true),
      sale('D', channel: 'online', paid: false),
      sale('E', channel: 'online', status: 'cancelled'),
      sale('F', channel: 'online', status: 'processing'),
    ]);
    expect(r.recorded.length, 2);
    expect(r.turnover, 280000);
    expect(r.profit, 68000);
    expect(r.demoTotal, 140000);
    expect(r.best.single.qty, 4);
    expect(r.bars.first.amount, 280000);
    expect(r.bars.length, 6);
  });
  test('Riwayat lama dan modal kosong tidak menghasilkan laba palsu', () {
    for (final cost in [null, 0]) {
      final r = RmmReport.parse(dates, [sale('A'), sale('B', cost: cost)]);
      expect(r.turnover, 280000);
      expect(r.missing, 1);
      expect(r.profit, isNull);
    }
    expect(RmmReport.parse(dates, [sale('C', cost: 72000)]).profit, -4000);
  });
  test('Grafik harian dan bulanan tidak kehilangan omzet', () {
    for (final start in [DateTime.utc(2026, 12, 1), DateTime.utc(2026, 1, 1)]) {
      final r = RmmReport.parse(ReportRange(start, d), [sale('A'), sale('B')]);
      expect(r.bars.fold<int>(0, (a, b) => a + b.amount), r.turnover);
      expect(r.bars.length, start.month == 12 ? 17 : 12);
    }
  });
  test('Lonceng menghitung pesan sebelum login, hanya mengumumkan kejadian baru sekali', () async {
    var values = [note('pending')];
    final events = <String>[];
    final inbox = RmmInbox(
      'u',
      stillActive: () => true,
      onNew: (e) => events.add(e.title),
      reader: (read) async {
        for (final item in values) {
          if (read.contains(item['id'])) item['seen'] = true;
        }
        return values;
      },
    );
    await inbox.refresh();
    expect(inbox.unread, 1);
    expect(events, isEmpty);
    values = [note('confirmed'), ...values];
    await inbox.refresh();
    await inbox.refresh();
    expect(inbox.unread, 2);
    expect(events, ['Pesanan diterima warung']);
    await inbox.markAll();
    expect(inbox.unread, 0);
    values = [note('incoming'), ...values];
    await inbox.refresh();
    expect(events.last, 'Ada pesanan masuk');
    inbox.dispose();
  });
  test('Akun berganti dan jawaban lama tidak menimpa kotak masuk', () async {
    bool active = true;
    final batches = <Completer<List>>[];
    final inbox = RmmInbox(
      's',
      stillActive: () => active,
      reader: (_) {
        final c = Completer<List>();
        batches.add(c);
        return c.future;
      },
    );
    final first = inbox.refresh();
    final second = inbox.refresh();
    batches[1].complete([note('incoming')]);
    await second;
    batches[0].complete([]);
    await first;
    expect(inbox.unread, 1);
    final third = inbox.refresh();
    active = false;
    batches[2].complete([]);
    await third;
    expect(inbox.unread, 1);
    inbox.dispose();
  });
  testWidgets('Warung hanya tutup bila dikonfirmasi lalu bisa dibuka lagi', (
    t,
  ) async {
    final feed = DemoFeed()..store = const RmmShop('sid', 'Berkah', true);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ShopSwitch(feed: feed)),
      ),
    );
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    await t.tap(find.text('Batal'));
    await t.pumpAndSettle();
    expect(feed.store!.open, isTrue);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    await t.tap(find.text('Tutup warung'));
    await t.pumpAndSettle();
    expect(find.text('Warung tutup'), findsOneWidget);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(feed.store!.open, isTrue);
    feed.dispose();
  });
  testWidgets(
    'Keranjang tetap ada saat toko tutup dan checkout aktif kembali setelah buka',
    (t) async {
      final p = <String, dynamic>{
        'id': '1',
        'name': 'Beras',
        'price': 70000,
        'stock': 7,
        'storeId': 's',
        'store': 'Warung A',
        'image': '',
        'imageUrl': '',
      };
      BuyerLocalStore.cart.clear();
      BuyerLocalStore.shops = {'s': const RmmShop('s', 'Warung A', true)};
      BuyerLocalStore.setCatalog([p]);
      BuyerLocalStore.setProductQuantity(p, 2);
      await t.pumpWidget(const MaterialApp(home: BuyerSectionScreen(index: 3)));
      BuyerLocalStore.shops = {'s': const RmmShop('s', 'Warung A', false)};
      BuyerLocalStore.setCatalog([]);
      await t.pump();
      expect(find.textContaining('Warung tutup.'), findsOneWidget);
      expect(BuyerLocalStore.totalQuantity, 2);
      expect(BuyerLocalStore.cartClosed, isTrue);
      expect(BuyerLocalStore.checkout(), throwsStateError);
      BuyerLocalStore.shops = {'s': const RmmShop('s', 'Warung A', true)};
      BuyerLocalStore.setCatalog([p]);
      await t.pump();
      expect(find.text('Checkout sekarang'), findsOneWidget);
      expect(BuyerLocalStore.cartClosed, isFalse);
      BuyerLocalStore.shops = {};
      BuyerLocalStore.cart.clear();
      BuyerLocalStore.setCatalog([]);
    },
  );
  testWidgets('Notifikasi dapat dibuka dan ditandai dibaca', (t) async {
    String? selected;
    final inbox = RmmInbox(
      'u',
      stillActive: () => true,
      reader: (ids) async => [note('confirmed', seen: ids.isNotEmpty)],
    );
    await inbox.refresh();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RmmInboxPanel(inbox: inbox, onOrder: (id) => selected = id),
        ),
      ),
    );
    await t.tap(find.text('Pesanan diterima warung'));
    await t.pumpAndSettle();
    expect(selected, 'ABCDE12345');
    expect(inbox.unread, 0);
    inbox.dispose();
  });
  testWidgets('Riwayat, detail, dan filter di layar kecil', (t) async {
    t.view.physicalSize = const Size(340, 710);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final feed = DemoFeed()
      ..today = RmmReport.parse(dates, [
        sale('ABCDEF001'),
        sale('ABCDEF002', channel: 'online', demo: true),
      ]);
    await t.pumpWidget(MaterialApp(home: SellerSalesPage(feed: feed)));
    await t.pumpAndSettle();
    expect(find.text('Rp34.000'), findsOneWidget);
    await t.tap(find.text('Riwayat'));
    await t.pumpAndSettle();
    await t.tap(find.text('Online'));
    await t.pumpAndSettle();
    expect(find.textContaining('QRIS'), findsOneWidget);
    await t.tap(find.textContaining('Lihat detail'));
    await t.pumpAndSettle();
    expect(find.text('Detail transaksi'), findsOneWidget);
    expect(find.textContaining('Beras 5 kg'), findsOneWidget);
    Navigator.of(t.element(find.text('Detail transaksi'))).pop();
    await t.pumpAndSettle();
    await t.tap(find.text('Bulan ini'));
    await t.pumpAndSettle();
    expect(find.textContaining('Belum ada transaksi'), findsOneWidget);
    feed.dispose();
  });
  testWidgets('Ketuk transaksi beranda langsung ke riwayat omzet', (t) async {
    final feed = DemoFeed()
      ..today = RmmReport.parse(dates, [
        sale('AAA'),
        sale('BBB', channel: 'online', demo: true),
      ]);
    await t.pumpWidget(
      MaterialApp(home: SellerSalesPage(feed: feed, history: true)),
    );
    expect(find.textContaining('Kasir  #AAA'), findsOneWidget);
    expect(find.textContaining('#BBB'), findsNothing);
    feed.today = RmmReport.parse(dates, [sale('CCC')]);
    feed.push();
    await t.pump();
    expect(find.textContaining('#CCC'), findsOneWidget);
    feed.dispose();
  });
}
