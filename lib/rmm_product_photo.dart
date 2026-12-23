import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PhotoProblem implements Exception {
  const PhotoProblem(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Foto diproses di perangkat. Hanya PNG hasil pemrosesan yang dikirim,
/// tanpa nama berkas asli atau salinan metadata kamera.
class RmmProductPhoto {
  RmmProductPhoto._(this.bytes);
  static const bucketName = 'rmm-product-photos-v1';
  static const maxBytes = 2 * 1024 * 1024;
  static const maxInput = 12 * 1024 * 1024;
  static const side = 720;
  final Uint8List bytes;

  String? _uploadedPath;
  static const _invalid = PhotoProblem(
    'Foto tidak bisa dibaca. Pilih gambar JPG, PNG atau WebP yang valid.',
  );
  static const _large = PhotoProblem(
    'Foto terlalu besar. Pilih gambar yang lebih kecil.',
  );

  static Future<RmmProductPhoto?> pick() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1440,
      maxHeight: 1440,
      imageQuality: 90,
      requestFullMetadata: false,
    );
    if (picked == null) return null;
    if (await picked.length() > maxInput) throw _large;
    return prepare(await picked.readAsBytes());
  }

  static Future<RmmProductPhoto> prepare(Uint8List input) async {
    if (input.length > maxInput) throw _large;
    bool matches(List<int> signature, [int offset = 0]) {
      if (input.length < signature.length + offset) return false;
      for (int i = 0; i < signature.length; i++) {
        if (input[offset + i] != signature[i]) return false;
      }
      return true;
    }

    final supported =
        matches([255, 216, 255]) ||
        matches([137, 80, 78, 71, 13, 10, 26, 10]) ||
        (matches([82, 73, 70, 70]) && matches([87, 69, 66, 80], 8));
    if (!supported) throw _invalid;

    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(input),
        getTargetSize: (width, height) {
          if (width < 1 ||
              height < 1 ||
              width > 10000 ||
              height > 10000 ||
              width * height > 24000000) {
            throw _large;
          }
          final scale = min(1.0, side / max(width, height));
          return ui.TargetImageSize(
            width: max(1, (width * scale).round()),
            height: max(1, (height * scale).round()),
          );
        },
      );
      if (codec.frameCount != 1) {
        throw const PhotoProblem('Pilih foto tanpa animasi.');
      }
      image = (await codec.getNextFrame()).image;
      final encoded = await image.toByteData(format: ui.ImageByteFormat.png);
      if (encoded == null || encoded.lengthInBytes == 0) throw _invalid;
      if (encoded.lengthInBytes > maxBytes) throw _large;
      return RmmProductPhoto._(
        encoded.buffer.asUint8List(
          encoded.offsetInBytes,
          encoded.lengthInBytes,
        ),
      );
    } on PhotoProblem {
      rethrow;
    } catch (_) {
      throw _invalid;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  static String newPath(String storeId) {
    if (!RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    ).hasMatch(storeId)) {
      throw const PhotoProblem('ID warung tidak valid. Silakan masuk kembali.');
    }
    final random = Random.secure();
    final token = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return '$storeId/$token.png';
  }

  /// Tiap foto punya alamat baru agar cache pembeli tetap akurat. Saat
  /// penyimpanan data produk gagal, gunakan unggahan yang sama di form ini.
  Future<String> upload(SupabaseClient db, String storeId) async {
    final bucket = db.storage.from(bucketName);
    final previous = _uploadedPath;
    if (previous != null && previous.startsWith('$storeId/')) {
      return bucket.getPublicUrl(previous);
    }
    final path = newPath(storeId);
    try {
      await bucket
          .uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(
              contentType: 'image/png',
              upsert: false,
            ),
            retryAttempts: 0,
          )
          .timeout(const Duration(seconds: 45));
    } on StorageException catch (e) {
      if (e.statusCode == '403' ||
          e.statusCode == '401' ||
          e.message.contains('row-level security')) {
        throw const PhotoProblem(
          'Unggah ditolak. Periksa akun penjual dan izin Storage warung.',
        );
      }
      if (e.message.toLowerCase().contains('bucket') || e.statusCode == '404') {
        throw const PhotoProblem(
          'Penyimpanan foto belum tersedia. Jalankan SQL foto di Supabase.',
        );
      }
      throw const PhotoProblem(
        'Foto gagal diunggah. Periksa Storage dan coba lagi.',
      );
    } catch (_) {
      throw const PhotoProblem(
        'Koneksi saat mengunggah foto terputus. Produk belum diubah. Coba lagi.',
      );
    }
    _uploadedPath = path;
    return bucket.getPublicUrl(path);
  }
}
