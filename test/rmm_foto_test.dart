import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new_radarmadura/buyer_pages.dart';
import 'package:new_radarmadura/rmm_product_photo.dart';
import 'package:new_radarmadura/seller_product_dialog.dart';

const store = '10000000-0000-0000-0000-000000000001';
const item = <String, dynamic>{
  'id': 'sku',
  'name': 'Beras 5 kg',
  'price': 72000,
  'capital': 69000,
  'stock': 7,
  'category': 'Sembako',
  'unit': 'pcs',
  'active': true,
  'imageUrl': '',
  'image': '',
};

Future<RmmProductPhoto> sample() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const Color(0xff00336f), ui.BlendMode.src);
  final pic = recorder.endRecording();
  final frame = await pic.toImage(1080, 540);
  final png = (await frame.toByteData(format: ui.ImageByteFormat.png))!;
  frame.dispose();
  pic.dispose();
  return RmmProductPhoto.prepare(png.buffer.asUint8List());
}

Future<void> openForm(
  WidgetTester tester, {
  required Future<RmmProductPhoto?> Function() pick,
  required Future<void> Function(Map<String, dynamic>, RmmProductPhoto?) save,
  Map<String, dynamic>? product = item,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (_) => SellerProductDialog(
                categories: const ['Semua', 'Sembako', 'Minyak'],
                product: product,
                pickPhoto: pick,
                onSave: save,
              ),
            ),
            child: const Text('Buka'),
          ),
        ),
      ),
    ),
  );
  await tap(tester, 'Buka');
}

Future<void> tap(WidgetTester tester, String label) async {
  final text = find.text(label);
  await tester.ensureVisible(text);
  await tester.pumpAndSettle();
  await tester.tap(text);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Gambar dikodekan ulang sebagai PNG dan rasio tetap', () async {
    final photo = await sample();
    expect(photo.bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    expect(photo.bytes.length, lessThanOrEqualTo(2097152));
    final codec = await ui.instantiateImageCodec(photo.bytes);
    final img = (await codec.getNextFrame()).image;
    expect(img.width, 720);
    expect(img.height, 360);
    img.dispose();
    codec.dispose();
  });
  test('Berkas kosong, teks dan ukuran terlalu besar ditolak', () async {
    for (final bytes in [
      Uint8List(0),
      Uint8List.fromList('<html>'.codeUnits),
      Uint8List(RmmProductPhoto.maxInput + 1),
    ]) {
      await expectLater(
        RmmProductPhoto.prepare(bytes),
        throwsA(isA<PhotoProblem>()),
      );
    }
  });
  test('Nama per foto acak dan hanya dalam direktori warung', () {
    final name = RmmProductPhoto.newPath(store);
    expect(name, startsWith('$store/'));
    expect(name.split('/').last, matches(RegExp(r'^[a-f0-9]{32}[.]png$')));
    expect(RmmProductPhoto.newPath(store), isNot(name));
    expect(
      () => RmmProductPhoto.newPath('../xx'),
      throwsA(isA<PhotoProblem>()),
    );
  });
  testWidgets('Batal di galeri mempertahankan URL lama dan data produk', (
    tester,
  ) async {
    const old = 'https://example.invalid/beras.jpg';
    Map<String, dynamic>? saved;
    await openForm(
      tester,
      product: {...item, 'imageUrl': old},
      pick: () async => null,
      save: (data, photo) async {
        saved = data;
        expect(photo, isNull);
      },
    );
    await tap(tester, 'Ganti foto');
    await tap(tester, 'Simpan Perubahan');
    expect(saved?['imageUrl'], old);
    expect(saved?['stock'], 7);
    expect(saved?['price'], 72000);
    expect(find.text('Edit Produk'), findsNothing);
  });
  testWidgets(
    'Form tambah produk pada layar kecil, memilih lalu membatalkan tanpa unggah',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final photo = await tester.runAsync(sample);
      var saves = 0;
      await openForm(
        tester,
        product: null,
        pick: () async => photo,
        save: (_, _) async {
          saves++;
        },
      );
      await tap(tester, 'Pilih dari galeri');
      expect(find.textContaining('Pratinjau'), findsOneWidget);
      await tap(tester, 'Batalkan perubahan foto');
      expect(find.text('Pilih dari galeri'), findsOneWidget);
      await tap(tester, 'Batal');
      expect(saves, 0);
    },
  );
  testWidgets('Jika unggah gagal, foto dan isian tetap ada untuk dicoba lagi', (
    tester,
  ) async {
    final photo = await tester.runAsync(sample);
    var saves = 0;
    await openForm(
      tester,
      pick: () async => photo,
      save: (data, upload) async {
        saves++;
        expect(upload, same(photo));
        expect(data['name'], 'Beras Uji');
        if (saves == 1) throw const PhotoProblem('Koneksi terputus.');
      },
    );
    await tester.enterText(find.byType(TextFormField).first, 'Beras Uji');
    await tap(tester, 'Pilih dari galeri');
    await tap(tester, 'Simpan Perubahan');
    expect(find.text('Koneksi terputus.'), findsOneWidget);
    expect(find.text('Beras Uji'), findsOneWidget);
    expect(find.textContaining('Pratinjau'), findsOneWidget);
    await tap(tester, 'Simpan Perubahan');
    expect(saves, 2);
    expect(find.text('Edit Produk'), findsNothing);
  });
  testWidgets('Simpan ganda hanya memanggil satu penyimpanan', (tester) async {
    var saves = 0;
    final gate = Completer<void>();
    await openForm(
      tester,
      pick: () async => null,
      save: (_, _) async {
        saves++;
        await gate.future;
      },
    );
    await tester.tap(find.text('Simpan Perubahan'));
    await tester.tap(find.text('Simpan Perubahan'));
    await tester.pump();
    expect(saves, 1);
    expect(find.text('Menyimpan…'), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Edit Produk'), findsNothing);
  });
  testWidgets('Keranjang memperbarui foto tanpa mengubah nominal dan jumlah', (
    tester,
  ) async {
    BuyerLocalStore.cart.clear();
    BuyerLocalStore.setCatalog([item]);
    BuyerLocalStore.setProductQuantity(item, 2);
    await tester.pumpWidget(
      const MaterialApp(home: BuyerSectionScreen(index: 3)),
    );
    const next = 'https://example.invalid/new.png';
    BuyerLocalStore.setCatalog([
      {...item, 'image': next, 'price': 85000},
    ]);
    await tester.pump();
    final img = tester.widget<Image>(find.byType(Image).first);
    expect((img.image as NetworkImage).url, next);
    expect(BuyerLocalStore.subtotal, 144000);
    expect(BuyerLocalStore.totalQuantity, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    BuyerLocalStore.cart.clear();
    BuyerLocalStore.setCatalog([]);
  });
}
