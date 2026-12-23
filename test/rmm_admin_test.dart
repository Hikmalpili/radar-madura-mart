import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_radarmadura/admin_screen.dart';
import 'package:new_radarmadura/main.dart' show RadarMaduraApp;
import 'package:new_radarmadura/rmm_admin.dart';

class FakeAdmin implements AdminApi {
  String kind = 'pending';
  String block = '';
  String reason = '';
  bool open = false, denied = false, failed = false;
  int changed = 0;
  Completer<void>? gate;
  final events = <AdminData>[];
  @override
  Future<void> close() async {}
  @override
  Future<AdminSnapshot> login(String email, String password) => load();
  @override
  Future<AdminSnapshot> load() async {
    if (denied) throw const AdminAccessDenied();
    return AdminSnapshot([
      {
        'uid': 'example',
        'name': 'Warung Mawar',
        'kind': kind,
        'open': open,
        'email': 'mawar@example.invalid',
        'address': 'Jl. Raya',
        'phone': '081234567899',
        'hours': '08.00–18.00',
        'confirmed': block.isEmpty,
        'block': block,
        'registered': '2026-12-17T11:00:00Z',
        'reason': reason,
      },
    ], events);
  }

  @override
  Future<void> change(AdminData row, String action, String note) async {
    changed++;
    if (failed) throw TimeoutException('test');
    if (gate != null) await gate!.future;
    if (action == 'approve') kind = 'store';
    if (action == 'open' || action == 'close') open = action == 'open';
    if (action == 'reject') {
      kind = 'rejected';
      reason = note;
    }
    if (action == 'reopen') kind = 'pending';
    events.add({
      'action': action,
      'shop': row['name'],
      'at_time': '2026-12-17T11:00:00Z',
    });
  }
}

void viewport(WidgetTester t, Size size) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

Future<void> tap(WidgetTester t, String label) async {
  final f = find.text(label).last;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> start(
  WidgetTester t,
  FakeAdmin api, {
  Size size = const Size(360, 740),
}) async {
  viewport(t, size);
  await t.pumpWidget(MaterialApp(home: AdminScreen(api: api)));
  await t.enterText(find.byType(TextField).first, 'admin@example.invalid');
  await t.enterText(find.byType(TextField).last, 'tes-lokal');
  await tap(t, 'Masuk ke dashboard');
}

void main() {
  test('Data yang bukan milik sesi aktif tidak diterima', () {
    expect(
      () => AdminSnapshot.parse({'actor': 'a', 'rows': [], 'events': []}, 'b'),
      throwsA(isA<AdminAccessDenied>()),
    );
    expect(
      AdminSnapshot.parse({'actor': 'a', 'rows': [], 'events': []}, 'a').rows,
      isEmpty,
    );
  });
  testWidgets('Tiga pilihan masuk dapat dijangkau dari layar awal', (t) async {
    viewport(t, const Size(360, 720));
    await t.pumpWidget(const RadarMaduraApp());
    expect(find.text('Saya Pembeli'), findsOneWidget);
    expect(find.text('Saya Pemilik Warung'), findsOneWidget);
    await tap(t, 'Masuk sebagai admin');
    expect(find.text('Email admin'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Lanjutkan'), findsOneWidget);
  });
  testWidgets('Akun biasa ditolak dan tidak melihat data', (t) async {
    await start(t, FakeAdmin()..denied = true);
    expect(find.textContaining('Akses admin tidak tersedia'), findsOneWidget);
    expect(find.text('Warung Mawar'), findsNothing);
  });
  testWidgets('Pengajuan tanpa konfirmasi email tidak dapat disetujui', (
    t,
  ) async {
    final api = FakeAdmin()..block = 'Email belum dikonfirmasi';
    await start(t, api, size: const Size(320, 650));
    await tap(t, 'Warung Mawar');
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Setujui'))
          .onPressed,
      isNull,
    );
    await tap(t, 'Kembali');
    expect(api.changed, 0);
  });
  testWidgets('Batal, setujui, buka, tutup dan aktivitas pada HP', (t) async {
    final api = FakeAdmin();
    await start(t, api);
    await tap(t, 'Warung Mawar');
    await tap(t, 'Setujui');
    await tap(t, 'Batal');
    expect(api.changed, 0);
    await tap(t, 'Warung Mawar');
    await tap(t, 'Setujui');
    await tap(t, 'Ya, setujui');
    expect(api.kind, 'store');
    expect(api.open, isFalse);
    await tap(t, 'Warung Mawar');
    await tap(t, 'Buka warung');
    await tap(t, 'Ya, buka');
    expect(api.open, isTrue);
    await tap(t, 'Warung Mawar');
    await tap(t, 'Tutup warung');
    await tap(t, 'Ya, tutup');
    expect(api.open, isFalse);
    await tap(t, 'Aktivitas');
    expect(find.text('Aktivitas (3)'), findsOneWidget);
    await t.tap(find.byTooltip('Keluar admin'));
    await t.pumpAndSettle();
    expect(find.text('Warung Mawar'), findsNothing);
  });
  testWidgets('Tolak perlu alasan dan pengajuan bisa ditinjau lagi', (t) async {
    final api = FakeAdmin();
    await start(t, api, size: const Size(1440, 900));
    await tap(t, 'Warung Mawar');
    await tap(t, 'Tolak');
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Ya, tolak'))
          .onPressed,
      isNull,
    );
    await t.enterText(find.byType(TextField).last, 'Alamat perlu diperiksa');
    await t.pumpAndSettle();
    await tap(t, 'Ya, tolak');
    expect(api.kind, 'rejected');
    await tap(t, 'Warung Mawar');
    expect(find.text('Alamat perlu diperiksa'), findsOneWidget);
    await tap(t, 'Tinjau lagi');
    await tap(t, 'Kembalikan');
    expect(api.kind, 'pending');
  });
  testWidgets('Pencarian, muat ulang dan pencabutan akses', (t) async {
    final api = FakeAdmin()..kind = 'store';
    await start(t, api);
    await t.enterText(find.byType(TextField), 'Melati');
    await t.pumpAndSettle();
    await tap(t, 'Warung');
    await tap(t, 'Buka');
    expect(find.text('Warung Mawar'), findsNothing);
    await tap(t, 'Tutup');
    expect(find.text('Warung Mawar'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Melati');
    await t.pumpAndSettle();
    expect(find.text('Warung Mawar'), findsNothing);
    api.denied = true;
    await t.tap(find.byTooltip('Muat ulang'));
    await t.pumpAndSettle();
    expect(find.text('Masuk ke dashboard'), findsOneWidget);
  });
  testWidgets('Hasil belum pasti wajib dimuat ulang sebelum mencoba lagi', (
    t,
  ) async {
    final api = FakeAdmin()..failed = true;
    await start(t, api);
    await tap(t, 'Warung Mawar');
    await tap(t, 'Setujui');
    await tap(t, 'Ya, setujui');
    expect(
      find.textContaining('Perubahan belum terkonfirmasi'),
      findsOneWidget,
    );
    await tap(t, 'Warung Mawar');
    expect(find.text('Setujui'), findsNothing);
    expect(api.changed, 1);
  });
}
