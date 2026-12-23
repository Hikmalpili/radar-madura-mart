import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_radarmadura/rmm_admin.dart';
import 'package:new_radarmadura/rmm_admin_live.dart';

import 'rmm_admin_test.dart' show FakeAdmin, start, tap;

class _Live extends FakeAdmin implements AdminLiveSource {
  final pulses = StreamController<AdminPulse>.broadcast();
  int loads = 0, channels = 0;
  String version = 'v1';
  bool newOne = false, stopped = false;
  bool broken = false;
  Completer<AdminSnapshot>? waiting;

  @override
  Stream<AdminPulse> watchAdmin() {
    channels++;
    return pulses.stream;
  }

  @override
  Future<AdminSnapshot> load() async {
    loads++;
    final hold = waiting;
    if (hold != null) {
      waiting = null;
      return hold.future;
    }
    if (broken) throw TimeoutException('simulasi');
    final s = await super.load();
    s.rows.first['version'] = version;
    if (newOne) {
      s.rows.add({
        ...s.rows.first,
        'uid': 'dua',
        'name': 'Warung Baru',
        'kind': 'pending',
      });
    }
    return s;
  }

  @override
  Future<void> close() async {
    stopped = true;
  }
}

Future<void> _tick(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 260));
  await t.pump();
}

void main() {
  testWidgets(
    'Pengajuan baru muncul sendiri. Sinyal beruntun cukup satu pembacaan',
    (t) async {
      final api = _Live();
      await start(t, api, size: const Size(1200, 900));
      expect(find.text('Pengajuan (1)'), findsOneWidget);
      expect(api.channels, 1);
      api.newOne = true;
      api.pulses.add(AdminPulse.connected);
      for (var i = 0; i < 8; i++) {
        api.pulses.add(AdminPulse.change);
      }
      await _tick(t);
      expect(find.text('Live'), findsOneWidget);
      expect(api.loads, 2);
      expect(find.text('Pengajuan (2)'), findsOneWidget);
      expect(find.text('Warung Baru'), findsOneWidget);
      expect(api.changed, 0);
    },
  );

  testWidgets(
    'Status dari HP ikut berubah tanpa kehilangan tab, filter dan teks pencarian',
    (t) async {
      final api = _Live()..kind = 'store';
      await start(t, api, size: const Size(320, 730));
      await tap(t, 'Warung');
      await t.tap(find.widgetWithText(ChoiceChip, 'Tutup'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Mawar');
      await t.pumpAndSettle();
      expect(find.text('Warung (1)'), findsOneWidget);
      api.open = true;
      api.pulses.add(AdminPulse.change);
      await _tick(t);
      expect(find.text('Warung (0)'), findsOneWidget);
      expect(find.text('Mawar'), findsOneWidget);
      expect(
        t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isTrue,
      );
      api.open = false;
      api.pulses.add(AdminPulse.change);
      await _tick(t);
      expect(find.text('Warung (1)'), findsOneWidget);
    },
  );

  testWidgets('Koneksi terputus memicu cek berkala dan sambungan ulang', (
    t,
  ) async {
    final api = _Live();
    await start(t, api);
    api.pulses.add(AdminPulse.offline);
    await t.pump();
    api.newOne = true;
    await t.pump(const Duration(seconds: 10));
    await _tick(t);
    expect(find.text('Berkala'), findsOneWidget);
    expect(find.text('Pengajuan (2)'), findsOneWidget);
    await t.pump(const Duration(seconds: 16));
    await _tick(t);
    expect(api.channels, 2);
    api.pulses.add(AdminPulse.connected);
    await _tick(t);
    expect(find.text('Live'), findsOneWidget);
    api.broken = true;
    api.pulses.add(AdminPulse.change);
    await _tick(t);
    expect(find.text('Pengajuan (2)'), findsOneWidget);
    expect(find.text('Tertunda'), findsOneWidget);
    api.broken = false;
    api.newOne = false;
    await t.pump(const Duration(seconds: 60));
    await _tick(t);
    expect(find.text('Live'), findsOneWidget);
    expect(find.text('Pengajuan (1)'), findsOneWidget);
  });

  testWidgets(
    'Sinyal saat memuat tetap diproses, tanpa dua pembacaan latar bersamaan',
    (t) async {
      final api = _Live();
      await start(t, api);
      final block = Completer<AdminSnapshot>();
      api.waiting = block;
      api.pulses.add(AdminPulse.connected);
      await _tick(t);
      api.newOne = true;
      api.pulses.add(AdminPulse.change);
      await _tick(t);
      expect(api.loads, 2);
      block.complete(const AdminSnapshot([], []));
      await _tick(t);
      expect(api.loads, 3);
      expect(find.text('Pengajuan (2)'), findsOneWidget);
    },
  );

  testWidgets(
    'Tidak mengirim keputusan lama jika pengajuan berubah saat dialog terbuka',
    (t) async {
      final api = _Live();
      await start(t, api);
      await tap(t, 'Warung Mawar');
      await tap(t, 'Tolak');
      await t.enterText(find.byType(TextField).last, 'Cek kembali alamat');
      api.version = 'v2';
      api.pulses.add(AdminPulse.change);
      await _tick(t);
      expect(find.text('Cek kembali alamat'), findsOneWidget);
      await tap(t, 'Ya, tolak');
      expect(api.changed, 0);
      expect(find.textContaining('Data sudah berubah'), findsOneWidget);
    },
  );

  testWidgets('Persetujuan tidak ditimpa respons latar yang terlambat', (
    t,
  ) async {
    final api = _Live();
    await start(t, api);
    final block = Completer<AdminSnapshot>();
    api.waiting = block;
    api.pulses.add(AdminPulse.change);
    await _tick(t);
    await tap(t, 'Warung Mawar');
    await tap(t, 'Setujui');
    await tap(t, 'Ya, setujui');
    expect(api.changed, 1);
    block.complete(const AdminSnapshot([], []));
    await _tick(t);
    expect(find.text('Warung (1)'), findsOneWidget);
  });

  testWidgets('Sinyal saat keputusan disimpan tidak mengulangi persetujuan', (
    t,
  ) async {
    final api = _Live();
    await start(t, api);
    await tap(t, 'Warung Mawar');
    await tap(t, 'Setujui');
    api.gate = Completer<void>();
    await t.tap(find.text('Ya, setujui'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 450));
    api.pulses.add(AdminPulse.change);
    await _tick(t);
    expect(api.changed, 1);
    expect(api.loads, 1);
    api.gate!.complete();
    await _tick(t);
    await t.pumpAndSettle();
    expect(api.changed, 1);
    expect(api.loads, 3);
    expect(find.text('Warung (1)'), findsOneWidget);
  });

  testWidgets('Logout menghentikan kanal, timer, dan respons yang terlambat', (
    t,
  ) async {
    final api = _Live();
    await start(t, api);
    final block = Completer<AdminSnapshot>();
    api.waiting = block;
    api.pulses.add(AdminPulse.change);
    await _tick(t);
    await t.tap(find.byTooltip('Keluar admin'));
    await t.pumpAndSettle();
    expect(api.pulses.hasListener, isFalse);
    expect(api.stopped, isTrue);
    block.complete(const AdminSnapshot([], []));
    api.pulses.add(AdminPulse.change);
    await t.pump(const Duration(seconds: 70));
    await _tick(t);
    expect(api.loads, 2);
    expect(find.text('Masuk ke dashboard'), findsOneWidget);
  });

  testWidgets('Pencabutan akses menutup data dan dialog admin', (t) async {
    final api = _Live();
    await start(t, api);
    await tap(t, 'Warung Mawar');
    api.denied = true;
    api.pulses.add(AdminPulse.change);
    await _tick(t);
    await t.pumpAndSettle();
    expect(find.text('Warung Mawar'), findsNothing);
    expect(find.text('Masuk ke dashboard'), findsOneWidget);
    expect(api.pulses.hasListener, isFalse);
  });

  testWidgets(
    'Saat tab disembunyikan pembacaan berhenti, saat kembali langsung sinkron',
    (t) async {
      final api = _Live();
      await start(t, api);
      final b = t.binding;
      b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      api.pulses.add(AdminPulse.change);
      await t.pump(const Duration(seconds: 65));
      await _tick(t);
      expect(api.loads, 1);
      api.newOne = true;
      b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      b.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _tick(t);
      expect(api.loads, 2);
      expect(find.text('Pengajuan (2)'), findsOneWidget);
    },
  );
}
