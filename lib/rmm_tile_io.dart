import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

Widget mapTile(String url, Widget fallback) =>
    _Tile(url, fallback, key: ValueKey(url));

class _Tile extends StatefulWidget {
  const _Tile(this.url, this.fallback, {super.key});
  final String url;
  final Widget fallback;
  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  static final _client = HttpClient()
    ..userAgent = 'RadarMaduraMart/1.0 (com.radarmadura.new_radarmadura)'
    ..maxConnectionsPerHost = 4
    ..connectionTimeout = const Duration(seconds: 8);
  static final _inflight = <String, Future<Uint8List>>{};
  // Cache only visible tiles in app temporary storage. Revalidate after 7 days.
  static Future<Uint8List> _read(String url) async {
    final uri = Uri.parse(url);
    final name = uri.pathSegments.join('_');
    File? file;
    DateTime? modified;
    try {
      final dir = await Directory('${Directory.systemTemp.path}/rmm_osm_v1')
          .create(recursive: true);
      file = File('${dir.path}/$name');
      if (await file.exists()) {
        modified = await file.lastModified();
        if (DateTime.now().difference(modified).inDays < 7) {
          return await file.readAsBytes();
        }
      }
    } on FileSystemException {
      file = null;
      modified = null;
    }
    final request = await _client.getUrl(uri);
    if (modified != null) request.headers.ifModifiedSince = modified.toUtc();
    final response = await request.close().timeout(const Duration(seconds: 12));
    if (response.statusCode == 304 && file != null) {
      await response.drain<void>();
      await file.setLastModified(DateTime.now());
      return file.readAsBytes();
    }
    if (response.statusCode != 200 ||
        response.headers.contentType?.mimeType != 'image/png') {
      await response.drain<void>();
      throw const HttpException('Peta tidak tersedia');
    }
    final data = BytesBuilder(copy: false);
    await for (final bytes in response.timeout(const Duration(seconds: 10))) {
      data.add(bytes);
      if (data.length > 2048000) throw const HttpException('Peta tidak valid');
    }
    final result = data.takeBytes();
    if (file != null) {
      try {
        final tmp = await File('${file.path}.part').writeAsBytes(result);
        await tmp.rename(file.path);
      } on FileSystemException {
        /* Memori sementara penuh. */
      }
    }
    return result;
  }

  late final Future<Uint8List> _data = _inflight.putIfAbsent(widget.url, () {
    final address = widget.url;
    return _read(address).whenComplete(() {
      _inflight.remove(address);
    });
  });
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _data,
    builder: (_, s) => s.hasData
        ? Image.memory(
            s.data!,
            width: 256,
            height: 256,
            fit: BoxFit.fill,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => widget.fallback,
          )
        : s.hasError
        ? widget.fallback
        : const SizedBox.expand(),
  );
}
