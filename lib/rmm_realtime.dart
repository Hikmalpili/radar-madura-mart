import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'rmm_auth.dart';

enum RmmChange { catalog, orders, sales }

/// Filter tambahan di aplikasi. Akses data tetap diperiksa oleh RLS dan RPC.
RmmChange? rmmChangeFor(String? topic, String id, {required bool seller}) {
  if (topic == 'orders:$id') return RmmChange.orders;
  if (topic == 'categories') return RmmChange.catalog;
  if (seller) {
    if (topic == 'inventory:$id') return RmmChange.catalog;
    if (topic == 'sales:$id') return RmmChange.sales;
  } else if (topic == 'catalog') {
    return RmmChange.catalog;
  }
  return null;
}

/// Satu checkout bisa memicu banyak perubahan. Jadwalkan paling banyak
/// satu pembacaan sekaligus dan simpan perubahan yang tiba selama prosesnya.
class RmmBatch {
  RmmBatch(this.read);
  final Future<void> Function(Set<RmmChange>) read;
  final _pending = <RmmChange>{};
  Timer? _timer;
  Timer? _readRetry;
  final _failed = <RmmChange>{};
  bool _retried = false;
  bool _reading = false;
  bool _closed = false;

  void add(Iterable<RmmChange> changes) {
    if (_closed) return;
    _pending.addAll(changes);
    if (_reading || _pending.isEmpty) return;
    _timer ??= Timer(const Duration(milliseconds: 250), _flush);
  }

  Future<void> _flush() async {
    _timer = null;
    if (_closed || _reading || _pending.isEmpty) return;
    _reading = true;
    final changes = Set<RmmChange>.of(_pending);
    _pending.clear();
    try {
      await read(changes);
      _failed.removeAll(changes);
      if (_failed.isEmpty) {
        _readRetry?.cancel();
        _readRetry = null;
        _retried = false;
      }
    } catch (e) {
      if (!_closed && !_retried) {
        _failed.addAll(changes);
        _readRetry ??= Timer(const Duration(seconds: 4), () {
          _readRetry = null;
          _retried = true;
          add(_failed);
          _failed.clear();
        });
      }
      debugPrint('RMM Live: gagal memuat perubahan (${e.runtimeType}).');
    } finally {
      _reading = false;
      if (_pending.isNotEmpty) add(const []);
    }
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    _readRetry?.cancel();
    _failed.clear();
    _pending.clear();
  }
}

/// Satu kanal milik sesi di beranda. Halaman turunan membaca data yang sama.
class RmmRealtime {
  RmmRealtime({
    required this.accountId,
    required this.seller,
    required Future<void> Function(Set<RmmChange>) onChange,
  }) : _batch = RmmBatch(onChange);

  final String accountId;
  final bool seller;
  final RmmBatch _batch;
  static int _next = 0;
  RealtimeChannel? _channel;
  StreamSubscription<AuthState>? _auth;
  AppLifecycleListener? _lifecycle;
  Timer? _retry;
  bool _closed = false;

  bool get _active => !_closed && RmmAuth.db.auth.currentUser?.id == accountId;

  void start() {
    if (!_active || _lifecycle != null) return;
    _lifecycle = AppLifecycleListener(onResume: _catchUp);
    _auth = RmmAuth.db.auth.onAuthStateChange.listen(
      (state) {
        if (state.event == AuthChangeEvent.signedOut || !_active) close();
      },
      onError: (Object e) {
        if (_active) _retryLater();
      },
    );
    _connect();
  }

  void _catchUp() {
    if (!_active) return;
    _batch.add({
      RmmChange.catalog,
      RmmChange.orders,
      if (seller) RmmChange.sales,
    });
  }

  void _connect() {
    if (!_active || _channel != null) return;
    try {
      final channel = RmmAuth.db.channel('rmm-live-v1-${++_next}');
      _channel = channel;
      channel
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'rmm_live_signals',
            callback: (payload) {
              if (!_active || _channel != channel) return;
              final topic = payload.newRecord['topic'];
              if (topic is! String) return;
              final kind = rmmChangeFor(topic, accountId, seller: seller);
              if (kind != null) _batch.add({kind});
            },
          )
          .subscribe((status, error) {
            if (!_active || _channel != channel) return;
            if (status == RealtimeSubscribeStatus.subscribed) {
              _retry?.cancel();
              _retry = null;
              _catchUp();
              debugPrint('RMM Live: kanal terhubung.');
            } else {
              _retryLater();
            }
          });
    } catch (_) {
      _retryLater();
    }
  }

  void _retryLater() {
    if (!_active || _retry != null) return;
    debugPrint('RMM Live: koneksi terganggu. Mencoba kembali.');
    // Beri SDK waktu menyambung kembali sebelum mengganti kanal.
    _retry = Timer(const Duration(seconds: 20), () async {
      _retry = null;
      if (!_active) return;
      await _remove();
      _catchUp();
      _connect();
    });
  }

  Future<void> _remove() async {
    final previous = _channel;
    _channel = null;
    if (previous == null) return;
    try {
      await RmmAuth.db.removeChannel(previous);
    } catch (_) {
      debugPrint('RMM Live: kanal lama sudah terputus.');
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _retry?.cancel();
    _batch.close();
    _lifecycle?.dispose();
    unawaited(_auth?.cancel());
    unawaited(_remove());
  }
}
