import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum AdminPulse { connected, offline, change, signedOut }

abstract interface class AdminLiveSource {
  Stream<AdminPulse> watchAdmin();
}

/// Hanya memakai klien yang sudah masuk ke dashboard admin.
/// Isi notifikasi tidak dipakai sebagai sumber data atau bukti akses.
Stream<AdminPulse> adminPulses(SupabaseClient db) {
  final uid = db.auth.currentUser?.id;
  RealtimeChannel? channel;
  StreamSubscription<AuthState>? session;
  late final StreamController<AdminPulse> stream;
  bool active = true;
  void emit(AdminPulse pulse) {
    if (!active) return;
    if (uid == null || uid != db.auth.currentUser?.id) {
      stream.add(AdminPulse.signedOut);
    } else {
      stream.add(pulse);
    }
  }

  stream = StreamController<AdminPulse>(
    onListen: () {
      try {
        session = db.auth.onAuthStateChange.listen((event) {
          if (event.event == AuthChangeEvent.signedOut ||
              db.auth.currentUser?.id != uid) {
            emit(AdminPulse.signedOut);
          }
        }, onError: (Object _) => emit(AdminPulse.offline));
        channel = db.channel(
          'rmm-admin-v1-${DateTime.now().microsecondsSinceEpoch}',
        );
        channel!
            .onPostgresChanges(
              event: PostgresChangeEvent.update,
              schema: 'public',
              table: 'rmm_admin_signal_v1',
              callback: (_) => emit(AdminPulse.change),
            )
            .subscribe((status, error) {
              emit(
                status == RealtimeSubscribeStatus.subscribed
                    ? AdminPulse.connected
                    : AdminPulse.offline,
              );
            });
      } catch (_) {
        emit(AdminPulse.offline);
      }
    },
    onCancel: () async {
      active = false;
      final old = channel;
      try {
        await session?.cancel();
        if (old != null) await db.removeChannel(old);
      } catch (_) {
        // Klien mungkin sudah ditutup saat keluar.
      }
    },
  );
  return stream.stream;
}

/// Gabungkan sinyal berdekatan. Bila data sedang dimuat atau admin sedang
/// menyimpan keputusan, lakukan satu pembacaan lagi setelahnya.
class AdminSync {
  AdminSync(
    this.source, {
    required this.read,
    required this.status,
    required this.endSession,
  });

  final AdminLiveSource source;
  final Future<void> Function() read;
  final void Function(bool connected) status;
  final VoidCallback endSession;
  StreamSubscription<AdminPulse>? _stream;
  AppLifecycleListener? _life;
  Timer? _rejoin, _watchdog, _batch;
  bool _closed = false, _connected = false, _visible = true;
  bool _pending = false, _loading = false, _busy = false;
  int _round = 0;

  void start() {
    if (_closed || _life != null) return;
    _life = AppLifecycleListener(onStateChange: _lifecycle);
    _visible = _shown(WidgetsBinding.instance.lifecycleState);
    _connect();
  }

  bool _shown(AppLifecycleState? s) =>
      s == null ||
      s == AppLifecycleState.resumed ||
      s == AppLifecycleState.inactive;

  void _lifecycle(AppLifecycleState s) {
    if (_closed) return;
    _visible = _shown(s);
    if (!_visible) {
      _watchdog?.cancel();
      _batch?.cancel();
      _batch = null;
      return;
    }
    if (s == AppLifecycleState.resumed) {
      _scheduleCheck();
      _queue();
      if (!_connected && _rejoin == null) _connect();
    }
  }

  void _connect() {
    if (_closed) return;
    final round = ++_round;
    _connected = false;
    if (_watchdog?.isActive != true) _scheduleCheck();
    _retry();
    try {
      _stream = source.watchAdmin().listen(
        (event) {
          if (_closed || round != _round) return;
          switch (event) {
            case AdminPulse.connected:
              _connected = true;
              _rejoin?.cancel();
              _rejoin = null;
              status(true);
              _scheduleCheck();
              _queue(); // Tutup jeda antara pembacaan awal dan langganan aktif.
            case AdminPulse.offline:
              _offline(round);
            case AdminPulse.change:
              _queue();
            case AdminPulse.signedOut:
              endSession();
          }
        },
        onError: (Object _) => _offline(round),
        onDone: () => _offline(round),
      );
    } catch (_) {
      _offline(round);
    }
  }

  void _offline(int round) {
    if (_closed || round != _round) return;
    if (_connected) {
      _connected = false;
      _scheduleCheck();
    }
    status(false);
    _retry();
  }

  void _retry() {
    _rejoin ??= Timer(const Duration(seconds: 25), () {
      _rejoin = null;
      if (_closed || _connected || !_visible) return;
      ++_round;
      unawaited(_stream?.cancel());
      _stream = null;
      _connect();
    });
  }

  void _scheduleCheck() {
    _watchdog?.cancel();
    if (!_visible || _closed) return;
    // Sigap saat koneksi putus, lebih jarang saat tersambung.
    _watchdog = Timer.periodic(
      Duration(seconds: _connected ? 60 : 10),
      (_) => _queue(),
    );
  }

  set busy(bool value) {
    _busy = value;
    _flushSoon();
  }

  void _queue() {
    if (_closed) return;
    _pending = true;
    _flushSoon();
  }

  void _flushSoon() {
    if (_closed || !_pending || _busy || _loading || !_visible) return;
    _batch ??= Timer(const Duration(milliseconds: 240), () async {
      _batch = null;
      if (_closed || _busy || _loading || !_visible) return;
      _pending = false;
      _loading = true;
      try {
        await read();
      } finally {
        _loading = false;
        _flushSoon();
      }
    });
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _life?.dispose();
    _watchdog?.cancel();
    _batch?.cancel();
    _rejoin?.cancel();
    unawaited(_stream?.cancel());
  }
}
