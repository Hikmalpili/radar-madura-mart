import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_radarmadura/rmm_ajukan_warung.dart';
import 'package:new_radarmadura/seller_auth_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const email = 'barokah@example.invalid';
const data = AjuanWarung(
  email: email,
  name: 'Warung Barokah',
  phone: '081234567890',
  address: 'Jl. Contoh',
  hours: '24 Jam',
);

void main() {
  test('Hanya data pengajuan dikirim, tidak ada hak akses atau password', () {
    expect(data.validate(), isNull);
    expect(data.fields, {
      'store_name': 'Warung Barokah',
      'store_address': 'Jl. Contoh',
      'opening_hours': '24 Jam',
      'phone': '081234567890',
      'requested_role': 'seller',
    });
  });
  test(
    'Email belum dikonfirmasi dan batas permintaan diberi pesan singkat',
    () {
      expect(
        pesanAjuan(const AuthException('test', code: 'email_not_confirmed')),
        contains('belum dikonfirmasi'),
      );
      expect(
        pesanAjuan(const AuthException('test', statusCode: '429')),
        contains('Terlalu banyak'),
      );
      expect(pesanAjuan(Exception('rahasia')), isNot(contains('rahasia')));
    },
  );
  testWidgets('Login dan pendaftaran lama tetap tersedia', (t) async {
    var opened = false;
    await t.pumpWidget(
      MaterialApp(
        home: SellerAuthScreen(
          onSuccess: () {},
          onApply: () {
            opened = true;
          },
        ),
      ),
    );
    expect(find.text('Masuk'), findsOneWidget);
    await tap(t, 'Ajukan dengan akun yang sudah ada');
    expect(opened, isTrue);
    await tap(t, 'Belum punya akun? Daftar warung');
    expect(find.text('Daftar Warung'), findsOneWidget);
  });
  testWidgets('Pengajuan memerlukan data lengkap dan persetujuan', (t) async {
    var sent = 0;
    await start(t, (d, p) async {
      sent++;
    });
    await tap(t, 'Kirim pengajuan');
    expect(find.text('Periksa alamat email.'), findsOneWidget);
    await fill(t, phone: '0812345');
    await tap(t, 'Kirim pengajuan');
    expect(find.textContaining('Gunakan nomor HP'), findsOneWidget);
    await t.enterText(find.byType(TextField).at(3), data.phone);
    await tap(t, 'Kirim pengajuan');
    expect(find.text('Kirim pengajuan?'), findsOneWidget);
    await tap(t, 'Batal');
    expect(sent, 0);
    expect(find.text('Warung Barokah'), findsOneWidget);
  });
  testWidgets('Kirim satu kali dari HP dan tunggu admin', (t) async {
    final gate = Completer<void>();
    var sent = 0;
    await start(t, (d, p) async {
      expect(d.fields, data.fields);
      expect(d.email, email);
      expect(p, 'contoh');
      sent++;
      await gate.future;
    });
    await fill(t);
    expect(
      t.widget<TextField>(find.byType(TextField).at(1)).obscureText,
      isTrue,
    );
    await tap(t, 'Kirim pengajuan');
    await tap(t, 'Ya, kirim');
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Mengirim...'),
          )
          .onPressed,
      isNull,
    );
    gate.complete();
    await t.pumpAndSettle();
    expect(sent, 1);
    expect(find.text('Pengajuan terkirim'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
  testWidgets('Jika gagal, password dikosongkan dan data warung tetap ada', (
    t,
  ) async {
    await start(t, (d, p) async {
      throw const CatatanAjuan('Sudah diajukan.');
    });
    await fill(t);
    await tap(t, 'Kirim pengajuan');
    await tap(t, 'Ya, kirim');
    expect(find.text('Sudah diajukan.'), findsOneWidget);
    expect(find.text('Warung Barokah'), findsOneWidget);
    expect(
      t.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
      isEmpty,
    );
  });
}

Future<void> start(WidgetTester t, KirimAjuan send) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(320, 640);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(MaterialApp(home: AjukanWarungScreen(kirim: send)));
  await t.pumpAndSettle();
}

Future<void> fill(WidgetTester t, {String? phone}) async {
  final fields = [
    email,
    'contoh',
    data.name,
    phone ?? data.phone,
    data.address,
  ];
  for (var i = 0; i < fields.length; i++) {
    final f = find.byType(TextField).at(i);
    await t.ensureVisible(f);
    await t.enterText(f, fields[i]);
    await t.pumpAndSettle();
  }
}

Future<void> tap(WidgetTester t, String label) async {
  final f = find.text(label).last;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}
