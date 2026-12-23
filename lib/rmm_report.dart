import 'rmm_auth.dart';
import 'rmm_warung.dart';

enum ReportPeriod {
  today('Hari ini'),
  week('Minggu ini'),
  month('Bulan ini'),
  custom('Pilih tanggal');

  const ReportPeriod(this.label);
  final String label;
}

// Tanggal kalender WIB diwakili UTC tengah malam tanpa konversi zona perangkat.
DateTime dayKey(DateTime d) => DateTime.utc(d.year, d.month, d.day);
DateTime todayWib() => dayKey(wib(DateTime.now()));
String dayString(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
String dayLabel(DateTime d) => '${two(d.day)}/${two(d.month)}/${d.year}';

class ReportRange {
  ReportRange(DateTime from, DateTime to)
    : start = dayKey(from),
      end = dayKey(to);
  factory ReportRange.current(ReportPeriod period, [DateTime? date]) {
    final d = date == null ? todayWib() : dayKey(date);
    return ReportRange(switch (period) {
      ReportPeriod.week => d.subtract(Duration(days: d.weekday - 1)),
      ReportPeriod.month => DateTime.utc(d.year, d.month),
      _ => d,
    }, d);
  }
  final DateTime start, end;
  int get days => end.difference(start).inDays + 1;
  String get label =>
      days == 1 ? dayLabel(start) : '${dayLabel(start)} – ${dayLabel(end)}';
  bool same(ReportRange other) => other.start == start && other.end == end;
}

class SaleLine {
  SaleLine(Map row)
    : id = (row['id'] ?? row['name']).toString(),
      name = (row['name'] ?? 'Produk').toString(),
      qty = (row['qty'] as num).toInt(),
      subtotal = (row['subtotal'] as num).toInt(),
      cost = (row['unit_cost'] as num?)?.toInt();
  final String id, name;
  final int qty, subtotal;
  final int? cost;
}

class ReportSale {
  ReportSale(Map row)
    : id = row['id'].toString(),
      pos = row['source'] == 'pos',
      demo = row['demo'] == true,
      status = row['status'].toString(),
      method = (row['method'] ?? '—').toString(),
      at = wib(DateTime.parse(row['at'])),
      total = (row['total'] as num).toInt(),
      fee = (row['fee'] as num?)?.toInt() ?? 0,
      distance = (row['distance_m'] as num?)?.toInt(),
      _eligible = row['eligible'] == true,
      items = (row['items'] as List).map((l) => SaleLine(l as Map)).toList();
  final String id, status, method;
  final DateTime at;
  final int total, fee;
  final int? distance;
  int get productsTotal => total - fee;
  final bool pos, demo, _eligible;
  final List<SaleLine> items;
  bool get counted => _eligible && !demo && status == 'completed';
  bool get simulated => demo && !pos && status == 'completed';
  String get channel => pos ? 'Kasir' : 'Online';
  String get info => counted
      ? 'Masuk omzet'
      : simulated
      ? 'Selesai • Simulasi'
      : status == 'completed'
      ? 'Pembayaran belum terverifikasi'
      : orderLabel(status);
  int? get profit {
    if (items.isEmpty ||
        items.any((v) => (v.cost ?? 0) <= 0) ||
        items.fold<int>(0, (a, b) => a + b.subtotal) != productsTotal) {
      return null;
    }
    return productsTotal - items.fold<int>(0, (a, b) => a + b.qty * b.cost!);
  }
}

typedef RankedProduct = ({String name, int qty, int amount});
typedef SalesBar = ({String label, int amount});

class RmmReport {
  RmmReport(this.range, this.rows);
  factory RmmReport.parse(ReportRange dates, List raw) =>
      RmmReport(dates, [for (final r in raw) ReportSale(r as Map)]);
  final ReportRange range;
  final List<ReportSale> rows;

  static Future<RmmReport> fetch(ReportRange dates) async {
    final raw = await RmmAuth.db.rpc(
      'rmm_seller_report',
      params: {
        'p_start': dayString(dates.start),
        'p_end': dayString(dates.end),
      },
    );
    return RmmReport.parse(dates, raw as List);
  }

  late final recorded = rows.where((r) => r.counted).toList();
  late final demos = rows.where((r) => r.simulated).toList();
  late final turnover = recorded.fold<int>(0, (a, b) => a + b.productsTotal);
  late final demoTotal = demos.fold<int>(0, (a, b) => a + b.total);
  late final missing = recorded.where((r) => r.profit == null).length;
  late final int? profit = missing == 0
      ? recorded.fold<int>(0, (a, b) => a + b.profit!)
      : null;

  List<RankedProduct> get best {
    final result = <String, RankedProduct>{};
    for (final sale in recorded) {
      for (final line in sale.items) {
        final prev = result[line.id];
        result[line.id] = (
          name: prev?.name ?? line.name,
          qty: (prev?.qty ?? 0) + line.qty,
          amount: (prev?.amount ?? 0) + line.subtotal,
        );
      }
    }
    return result.values.toList()..sort(
      (a, b) => b.qty == a.qty
          ? b.amount.compareTo(a.amount)
          : b.qty.compareTo(a.qty),
    );
  }

  String get scale => range.days == 1
      ? 'Per 4 jam'
      : range.days <= 31
      ? 'Per hari'
      : 'Per bulan';
  List<SalesBar> get bars {
    final amounts = <String, int>{};
    String group(DateTime d) => range.days == 1
        ? '${two(d.hour ~/ 4 * 4)}.00'
        : range.days <= 31
        ? '${two(d.day)}/${two(d.month)}'
        : '${two(d.month)}/${d.year}';
    for (
      var d = range.start;
      d.isBefore(range.end.add(const Duration(days: 1)));
      d = d.add(
        range.days == 1 ? const Duration(hours: 4) : const Duration(days: 1),
      )
    ) {
      amounts[group(d)] = 0;
    }
    for (final s in recorded) {
      final key = group(s.at);
      if (amounts.containsKey(key)) {
        amounts[key] = amounts[key]! + s.productsTotal;
      }
    }
    return [for (final e in amounts.entries) (label: e.key, amount: e.value)];
  }
}
