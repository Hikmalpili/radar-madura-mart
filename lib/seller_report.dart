import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'rmm_report.dart';
import 'rmm_warung.dart';
import 'seller_feed.dart';
import 'seller_local_store.dart';

const _blue = Color(0xff174a91),
    _navy = Color(0xff00336f),
    _muted = Color(0xff596479),
    _paper = Color(0xfff4f6f9);
const _title = TextStyle(
  fontSize: 16,
  fontWeight: FontWeight.w800,
  color: _navy,
);
const _small = TextStyle(fontSize: 12, height: 1.45, color: _muted);
String _rp(int value) =>
    '${value < 0 ? '−' : ''}${SellerLocalStore.money(value.abs())}';

class SellerSalesPage extends StatefulWidget {
  const SellerSalesPage({
    super.key,
    required this.feed,
    this.showBack = false,
    this.history = false,
    this.visible = true,
  });
  final SellerFeed feed;
  final bool showBack, history, visible;
  @override
  State<SellerSalesPage> createState() => _SellerSalesPageState();
}

class _SellerSalesPageState extends State<SellerSalesPage> {
  SellerFeed get source => widget.feed;
  ReportPeriod period = ReportPeriod.today;
  ReportRange? manual;
  ReportRange get range =>
      period == ReportPeriod.custom ? manual! : ReportRange.current(period);
  RmmReport? other;
  late bool history = widget.history;
  late String filter = widget.history ? 'Omzet' : 'Semua';
  int generation = 0, revision = -1;
  bool loading = false, failed = false;
  @override
  void initState() {
    super.initState();
    revision = source.revision;
    source.addListener(_change);
  }

  @override
  void didUpdateWidget(SellerSalesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.feed != source) {
      oldWidget.feed.removeListener(_change);
      source.addListener(_change);
      generation++;
      period = ReportPeriod.today;
      other = null;
      loading = failed = false;
    }
    if (!oldWidget.visible && widget.visible && period != ReportPeriod.today) {
      _fetch();
    }
  }

  void _change() {
    if (!mounted) return;
    final next = source.revision != revision;
    revision = source.revision;
    if (widget.visible && next && period != ReportPeriod.today) {
      _fetch();
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    source.removeListener(_change);
    super.dispose();
  }

  Future<void> _fetch() async {
    final serial = ++generation;
    final target = range;
    if (period == ReportPeriod.today) {
      setState(() {
        loading = failed = false;
        other = null;
      });
      await source.refreshSales();
      return;
    }
    setState(() {
      loading = true;
      failed = false;
      if (other?.range.same(target) != true) other = null;
    });
    try {
      final result = await source.report(target);
      if (!mounted || generation != serial || !source.active) return;
      setState(() {
        other = result;
        loading = false;
      });
    } catch (_) {
      if (mounted && serial == generation) {
        setState(() {
          failed = true;
          loading = false;
        });
      }
    }
  }

  Future<void> _select(ReportPeriod choice) async {
    if (choice == ReportPeriod.custom) {
      final now = todayWib();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(now.year, now.month, now.day),
        currentDate: DateTime(now.year, now.month, now.day),
        helpText: 'Pilih tanggal awal dan akhir',
        cancelText: 'Batal',
        confirmText: 'Pakai',
        saveText: 'Terapkan',
        fieldStartLabelText: 'Mulai',
        fieldEndLabelText: 'Sampai',
        errorInvalidRangeText: 'Periksa urutan tanggal',
      );
      if (!mounted || picked == null) return;
      final next = ReportRange(picked.start, picked.end);
      if (next.days > 366) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pilih maksimal 366 hari.')),
        );
        return;
      }
      manual = next;
    }
    setState(() {
      period = choice;
    });
    await _fetch();
  }

  @override
  Widget build(BuildContext context) {
    final today = period == ReportPeriod.today;
    final data = today ? source.today : other;
    final error = today ? source.salesError != null : failed;
    final rows =
        data?.rows
            .where(
              (r) => switch (filter) {
                'Kasir' => r.pos,
                'Online' => !r.pos,
                'Omzet' => r.counted,
                _ => true,
              },
            )
            .toList() ??
        [];
    return Scaffold(
      backgroundColor: _paper,
      appBar: AppBar(
        title: const Text(
          'Laporan penjualan',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
        automaticallyImplyLeading: widget.showBack,
        foregroundColor: _navy,
        backgroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: loading ? null : _fetch,
            tooltip: 'Muat ulang laporan',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetch,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
              itemCount: 1 + (history ? rows.length : 0),
              itemBuilder: (context, i) {
                if (i > 0) return _receipt(rows[i - 1]);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      children: [
                        for (final choice in ReportPeriod.values)
                          ChoiceChip(
                            showCheckmark: false,
                            selectedColor: _blue,
                            labelStyle: TextStyle(
                              color: choice == period ? Colors.white : _navy,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                            label: Text(choice.label),
                            selected: choice == period,
                            onSelected: (_) => _select(choice),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text('${range.label}  •  WIB', style: _small),
                    const SizedBox(height: 12),
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: false, label: Text('Ringkasan')),
                        ButtonSegment(value: true, label: Text('Riwayat')),
                      ],
                      selected: {history},
                      onSelectionChanged: (v) => setState(() {
                        history = v.first;
                        filter = 'Semua';
                      }),
                    ),
                    const SizedBox(height: 14),
                    if (error)
                      Card(
                        color: const Color(0xffffeae8),
                        child: ListTile(
                          title: Text(
                            data == null
                                ? 'Laporan belum bisa dimuat.'
                                : 'Data belum diperbarui.',
                          ),
                          trailing: TextButton(
                            onPressed: _fetch,
                            child: const Text('Coba lagi'),
                          ),
                        ),
                      ),
                    if (loading || (data == null && !error))
                      const LinearProgressIndicator(),
                    if (data != null && !history) ...[
                      _summary(data),
                      const SizedBox(height: 12),
                      _Chart(key: ValueKey(data.range.label), data: data),
                      const SizedBox(height: 12),
                      _ranking(data),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () => setState(() {
                          history = true;
                          filter = 'Semua';
                        }),
                        style: FilledButton.styleFrom(backgroundColor: _blue),
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: const Text('Lihat semua transaksi'),
                      ),
                    ],
                    if (data != null && history) ...[
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final opt in [
                            'Semua',
                            'Omzet',
                            'Kasir',
                            'Online',
                          ])
                            ChoiceChip(
                              showCheckmark: false,
                              label: Text(opt),
                              selected: filter == opt,
                              onSelected: (_) => setState(() => filter = opt),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '${rows.length} catatan  •  Omzet ${_rp(rows.where((r) => r.counted).fold<int>(0, (a, b) => a + b.productsTotal))}',
                        style: _title,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Kasir sesuai waktu penjualan. Pesanan selesai sesuai waktu selesai, sisanya sesuai waktu dibuat.',
                        style: _small,
                      ),
                      const SizedBox(height: 12),
                      if (rows.isEmpty)
                        const Center(
                          child: Text('Belum ada transaksi untuk filter ini.'),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _summary(RmmReport data) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      gradient: const LinearGradient(
        colors: [_navy, _blue],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: DefaultTextStyle(
      style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Omzet tercatat',
            style: TextStyle(
              color: Color(0xffd7e2ff),
              fontWeight: FontWeight.w600,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _rp(data.turnover),
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 6),
          Text('${data.recorded.length} transaksi • Kasir dan online lunas'),
          const Divider(color: Colors.white24, height: 26),
          _pair('Laba kotor', data.profit == null ? '—' : _rp(data.profit!)),
          if (data.missing > 0)
            Text(
              'Modal belum lengkap untuk ${data.missing} transaksi. Laba periode ini belum bisa dihitung.',
              style: const TextStyle(color: Color(0xffffdf95), fontSize: 12),
            ),
          const SizedBox(height: 10),
          _pair('Online selesai (simulasi)', _rp(data.demoTotal)),
          const SizedBox(height: 4),
          const Text(
            'Simulasi, pesanan belum lunas, dan pembatalan tidak masuk omzet atau laba.',
            style: TextStyle(color: Color(0xffd7e2ff), fontSize: 12),
          ),
        ],
      ),
    ),
  );
  Widget _ranking(RmmReport data) {
    final best = data.best.take(5).toList();
    return _box([
      const Text('Produk terlaris', style: _title),
      const SizedBox(height: 4),
      const Text('Berdasarkan jumlah terjual yang masuk omzet', style: _small),
      if (best.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 14),
          child: Text('Belum ada produk terjual.'),
        ),
      for (final (i, p) in best.indexed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            radius: 15,
            backgroundColor: const Color(0xffe7eeff),
            child: Text('${i + 1}', style: _title),
          ),
          title: Text(
            p.name,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          subtitle: Text(_rp(p.amount)),
          trailing: Text('× ${p.qty}', style: _title),
        ),
    ]);
  }

  Widget _receipt(ReportSale sale) => Card(
    color: Colors.white,
    elevation: 0,
    margin: const EdgeInsets.only(bottom: 10),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * .78,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Detail transaksi', style: _title),
                  const SizedBox(height: 8),
                  SelectableText(sale.id, style: _small),
                  Text(asStamp(sale.at), style: _small),
                  const Divider(height: 24),
                  _pair(sale.channel, sale.method),
                  Text(sale.info, style: _small),
                  const Divider(height: 24),
                  for (final item in sale.items) ...[
                    _pair('${item.name} × ${item.qty}', _rp(item.subtotal)),
                    Text(
                      (item.cost ?? 0) <= 0
                          ? 'Modal belum tercatat'
                          : 'Modal per unit ${_rp(item.cost!)}',
                      style: _small,
                    ),
                    const SizedBox(height: 12),
                  ],
                  const Divider(),
                  if (sale.distance != null) ...[
                    _pair('Subtotal produk', _rp(sale.productsTotal)),
                    _pair(
                      'Ongkir · ${rmmDistance(sale.distance!)}',
                      _rp(sale.fee),
                    ),
                  ],
                  _pair('Total', _rp(sale.total)),
                  if (sale.counted)
                    _pair(
                      'Laba kotor',
                      sale.profit == null ? '—' : _rp(sale.profit!),
                    )
                  else
                    const Text('Tidak masuk omzet.', style: _small),
                ],
              ),
            ),
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _pair('${sale.channel}  #${shortRef(sale.id)}', _rp(sale.total)),
            const SizedBox(height: 6),
            Text(asStamp(sale.at), style: _small),
            Text(
              '${sale.method} • ${sale.info}',
              style: TextStyle(
                fontSize: 12,
                color: sale.counted ? const Color(0xff146743) : _muted,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Lihat detail  ›',
              style: TextStyle(
                color: _blue,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _box(List<Widget> children) => Container(
  padding: const EdgeInsets.all(16),
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(16),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  ),
);
Widget _pair(String left, String right) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Expanded(child: Text(left)),
    const SizedBox(width: 8),
    Flexible(
      child: Text(
        right,
        textAlign: TextAlign.end,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    ),
  ],
);

class _Chart extends StatefulWidget {
  const _Chart({super.key, required this.data});
  final RmmReport data;
  @override
  State<_Chart> createState() => _ChartState();
}

class _ChartState extends State<_Chart> {
  int? selected;
  @override
  Widget build(BuildContext context) {
    final bars = widget.data.bars;
    final high = bars.fold<int>(0, (a, b) => math.max(a, b.amount));
    final focus = selected ?? bars.indexWhere((v) => v.amount == high);
    return _box([
      const Text('Grafik omzet', style: _title),
      const SizedBox(height: 4),
      Text(
        '${widget.data.scale}  •  Ketuk batang untuk melihat nilai',
        style: _small,
      ),
      const SizedBox(height: 12),
      Text(
        '${bars[focus].label}  ·  ${_rp(bars[focus].amount)}',
        style: const TextStyle(color: _blue, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      LayoutBuilder(
        builder: (context, c) {
          final width = math.max(
            widget.data.range.days > 31 ? 76.0 : 50.0,
            c.maxWidth / bars.length,
          );
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, b) in bars.indexed)
                  Semantics(
                    label: '${b.label} ${_rp(b.amount)}',
                    button: true,
                    selected: focus == i,
                    child: InkWell(
                      onTap: () => setState(() => selected = i),
                      child: SizedBox(
                        width: width,
                        child: Column(
                          children: [
                            SizedBox(
                              height: 90,
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: 24,
                                  height: high == 0
                                      ? 2
                                      : math.max(2, 86 * b.amount / high),
                                  decoration: BoxDecoration(
                                    color: focus == i
                                        ? _blue
                                        : const Color(0xffacc7ff),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              b.label,
                              style: _small,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ]);
  }
}
