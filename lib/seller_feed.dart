import 'dart:async';

import 'rmm_auth.dart';
import 'rmm_report.dart';
import 'rmm_warung.dart';

import 'package:flutter/foundation.dart';

import 'order_bridge.dart';
import 'rmm_catalog.dart';
import 'rmm_realtime.dart';
import 'seller_local_store.dart';

/// Satu sumber data untuk beranda, tab dan halaman yang dibuka di atasnya.
/// Sesi baru selalu mendapat instance baru, termasuk setelah masuk ulang.
class SellerFeed extends ChangeNotifier {
  SellerFeed(this.accountId, {void Function(RmmNotice)? onNew})
    : inbox = RmmInbox(accountId, onNew: onNew);
  final RmmInbox inbox;
  RmmShop? store;
  bool savingOpen = false;
  String? statusError;
  int _storeRead = 0;
  int revision = 0;
  Timer? _midnight;
  RmmReport? today;
  Future<RmmReport> report(ReportRange range) => RmmReport.fetch(range);
  void _scheduleDay() {
    final now = wib(DateTime.now());
    final tomorrow = DateTime.utc(now.year, now.month, now.day + 1);
    _midnight?.cancel();
    _midnight = Timer(
      tomorrow.difference(now) + const Duration(seconds: 1),
      () {
        if (!active) return;
        today = null;
        refreshSales();
        _scheduleDay();
      },
    );
  }

  Future<void> loadStatus() async {
    if (!active || savingOpen) return;
    final key = ++_storeRead;
    try {
      final shops = await RmmShop.list();
      if (!active || key != _storeRead) return;
      store = shops.values.single;
      statusError = null;
    } catch (_) {
      if (!active || key != _storeRead) return;
      statusError = 'Status warung belum bisa dimuat.';
    }
    notifyListeners();
  }

  Future<bool> setOpen(bool open) async {
    final old = store;
    if (!active || savingOpen || old == null) return false;
    ++_storeRead;
    savingOpen = true;
    notifyListeners();
    bool ok = false;
    try {
      final saved = await RmmAuth.db.rpc(
        'rmm_set_open',
        params: {'p_store': old.id, 'p_open': open},
      );
      if (!active || saved != open) return false;
      store = RmmShop(old.id, old.name, open);
      statusError = null;
      ok = true;
    } catch (_) {
      if (active) {
        statusError = 'Perubahan belum terkonfirmasi. Cek kembali status.';
      }
    } finally {
      if (active) {
        savingOpen = false;
        notifyListeners();
        unawaited(loadStatus());
      }
    }
    return ok;
  }

  final String accountId;
  RmmRealtime? _live;
  bool _closed = false;

  List<Map<String, dynamic>> products = [];
  List<String> categories = const ['Semua'];
  List<Map<String, dynamic>> orders = [];
  Map<String, String> shop = {};
  final _generations = <RmmChange, int>{};
  final _loading = <RmmChange>{};
  final _errors = <RmmChange, String>{};
  bool inventoryReady = false;

  bool get active => !_closed && SellerLocalStore.activeAccountId == accountId;
  bool get refreshing => _loading.isNotEmpty;
  bool get loadingProducts => _loading.contains(RmmChange.catalog);
  bool get loadingOrders => _loading.contains(RmmChange.orders);
  String? get orderError => _errors[RmmChange.orders];
  String? get inventoryError => _errors[RmmChange.catalog];
  String? get salesError => _errors[RmmChange.sales];
  String? get error => _errors.isEmpty ? null : _errors.values.join('\n');
  int get newOrderCount =>
      orders.where((o) => o['status'] == 'Pesanan Baru').length;
  List<Map<String, dynamic>> get lowStock =>
      products.where((p) => (p['stock'] as int) <= 5).toList()
        ..sort((a, b) => (a['stock'] as int).compareTo(b['stock'] as int));

  void start() {
    if (_live != null || !active) return;
    _scheduleDay();
    _live = RmmRealtime(
      accountId: accountId,
      seller: true,
      onChange: (changes) => refresh(changes: changes, quiet: true),
    )..start();
    refresh();
  }

  Future<void> refreshOrders() => refresh(changes: const {RmmChange.orders});
  Future<void> refreshInventory() =>
      refresh(changes: const {RmmChange.catalog});
  Future<void> refreshSales() => refresh(changes: const {RmmChange.sales});

  Future<void> refresh({
    Set<RmmChange> changes = const {
      RmmChange.catalog,
      RmmChange.orders,
      RmmChange.sales,
    },
    bool quiet = false,
  }) async {
    if (!active) return;
    changes = {
      ...changes,
      if (changes.contains(RmmChange.orders)) RmmChange.sales,
    };
    if (!quiet) {
      _loading.addAll(changes);
      notifyListeners();
    }
    await Future.wait([
      ...changes.map(_read),
      if (changes.contains(RmmChange.catalog)) loadStatus(),
      if (changes.contains(RmmChange.orders)) inbox.refresh(),
    ]);
    if (!active) return;
    if (quiet &&
        ((changes.contains(RmmChange.orders) && inbox.failed) ||
            (changes.contains(RmmChange.catalog) && statusError != null))) {
      throw StateError('Notifikasi atau status belum dimuat.');
    }
    if (quiet && changes.any(_errors.containsKey)) {
      throw StateError('Sebagian data warung belum diperbarui.');
    }
  }

  Future<void> _read(RmmChange kind) async {
    final request = (_generations[kind] ?? 0) + 1;
    _generations[kind] = request;
    bool current() => active && _generations[kind] == request;
    try {
      switch (kind) {
        case RmmChange.catalog:
          final cats = await RmmCatalog.categories();
          if (!current()) return;
          final rows = await RmmCatalog.sellerProducts(categoryNames: cats);
          if (!current()) return;
          final profile = await SellerLocalStore.shop();
          if (!current()) return;
          products = rows;
          categories = {
            'Semua',
            ...cats.values,
            if (rows.any((p) => p['category'] == 'Lainnya')) 'Lainnya',
          }.toList();
          shop = profile;
          inventoryReady = true;
        case RmmChange.orders:
          final incoming = await OrderBridge.forSeller();
          if (!current()) return;
          orders = incoming;
        case RmmChange.sales:
          final range = ReportRange.current(ReportPeriod.today);
          if (today != null && !today!.range.same(range)) today = null;
          final receipts = await report(range);
          if (!current()) return;
          today = receipts;
          revision++;
      }
      _errors.remove(kind);
    } catch (e) {
      if (!current()) return;
      final label = switch (kind) {
        RmmChange.catalog => 'produk',
        RmmChange.orders => 'pesanan',
        RmmChange.sales => 'transaksi',
      };
      _errors[kind] = 'Gagal memuat $label. Coba muat ulang.';
    } finally {
      if (current()) {
        _loading.remove(kind);
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _midnight?.cancel();
    inbox.dispose();
    _live?.close();
    super.dispose();
  }
}
