import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../constants/app_colors.dart';
import '../../models/reporting_model.dart';
import '../../providers/app_state.dart';

class DataReportingScreen extends StatefulWidget {
  final AppState state;
  const DataReportingScreen({super.key, required this.state});

  @override
  State<DataReportingScreen> createState() => _DataReportingScreenState();
}

class _DataReportingScreenState extends State<DataReportingScreen> {
  late DateTime _start;
  late DateTime _end;
  ReportGrouping _grouping = ReportGrouping.day;
  BarChartDimension _barDimension = BarChartDimension.product;
  TrendMetric _barMetric = TrendMetric.revenue;
  TrendPeriod _trendPeriod = TrendPeriod.day;
  TrendMetric _trendMetric = TrendMetric.revenue;
  PieChartDimension _pieDimension = PieChartDimension.category;
  String? _category;

  ReportingResult _result = ReportingResult.empty;
  bool _loading = false;
  String? _errorMessage;

  static const _defaultCategories = [
    'Makanan Utama',
    'Cemilan & Snack',
    'Minuman Segar',
    'Paket Hemat',
  ];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _end = DateTime(now.year, now.month, now.day);
    _start = _end.subtract(const Duration(days: 89));
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final connected = await widget.state.reconnectDatabase();
    if (!connected) {
      if (mounted) {
        final detail = widget.state.dbConnectionError;
        setState(() {
          _loading = false;
          _errorMessage = detail != null && detail.isNotEmpty
              ? 'Database belum terhubung: $detail'
              : 'Database belum terhubung. Pastikan MySQL aktif dan database luwe_app_db tersedia.';
        });
      }
      return;
    }
    final result = await widget.state.fetchReporting(
      ReportFilters(
        startDate: _start,
        endDate: _end,
        grouping: _grouping,
        barDimension: _barDimension,
        trendPeriod: _trendPeriod,
        pieDimension: _pieDimension,
        category: _category,
        storeId: widget.state.currentUser.dbStoreId,
      ),
    );
    if (mounted) {
      setState(() {
        _result = result;
        _loading = false;
        _errorMessage = null;
      });
    }
  }

  void _onGroupingChanged(ReportGrouping? next) {
    if (next == null) return;
    setState(() {
      _grouping = next;
      switch (next) {
        case ReportGrouping.day:
          _trendPeriod = TrendPeriod.day;
          break;
        case ReportGrouping.week:
          _trendPeriod = TrendPeriod.week;
          break;
        case ReportGrouping.month:
          _trendPeriod = TrendPeriod.month;
          break;
        case ReportGrouping.product:
          _barDimension = BarChartDimension.product;
          _pieDimension = PieChartDimension.product;
          break;
        case ReportGrouping.category:
          _barDimension = BarChartDimension.category;
          _pieDimension = PieChartDimension.category;
          break;
      }
    });
    _load();
  }

  void _reset() {
    final now = DateTime.now();
    setState(() {
      _end = DateTime(now.year, now.month, now.day);
      _start = _end.subtract(const Duration(days: 89));
      _grouping = ReportGrouping.day;
      _barDimension = BarChartDimension.product;
      _barMetric = TrendMetric.revenue;
      _trendPeriod = TrendPeriod.day;
      _trendMetric = TrendMetric.revenue;
      _pieDimension = PieChartDimension.category;
      _category = null;
    });
    _load();
  }

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String _money(num value) => _formatRupiah(value);

  Future<void> _pickDate(bool start) async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDate: start ? _start : _end,
    );
    if (picked != null) {
      setState(() {
        if (start) {
          _start = picked;
        } else {
          _end = picked;
        }
      });
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final categorySet = <String>{
      ..._defaultCategories,
      ...widget.state.sellerMenuItems.map((item) => item.category),
    };
    final categories = categorySet.toList()..sort();

    final storeName =
        widget.state.currentSellerStore?.name ??
        (widget.state.currentUser.storeName.isNotEmpty
            ? widget.state.currentUser.storeName
            : 'Toko Saya');

    final barRows = _result.barRows.isNotEmpty ? _result.barRows : _result.rows;
    final trendRows =
        _result.trendRows.isNotEmpty ? _result.trendRows : _result.rows;
    final pieRows = _result.pieRows.isNotEmpty ? _result.pieRows : _result.rows;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Dashboard & Data Reporting',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Laporan penjualan selesai khusus $storeName — pantau omzet, tren waktu, dan kontribusi kategori.',
            style: const TextStyle(color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                widget.state.isDbConnected ? Icons.cloud_done : Icons.cloud_off,
                size: 16,
                color: widget.state.isDbConnected
                    ? AppColors.success
                    : AppColors.error,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.state.isDbConnected
                      ? 'Terhubung ke luwe_app_db • $storeName'
                      : 'Database belum terhubung',
                  style: TextStyle(
                    fontSize: 12,
                    color: widget.state.isDbConnected
                        ? AppColors.success
                        : AppColors.error,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton.icon(
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.sync_rounded, size: 17),
                label: const Text('Refresh data'),
              ),
            ],
          ),
          if (_errorMessage != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.errorLight,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _errorMessage!,
                style: const TextStyle(color: AppColors.error),
              ),
            ),
          const SizedBox(height: 18),
          _filters(categories),
          const SizedBox(height: 16),
          if (_loading)
            const LinearProgressIndicator(
              minHeight: 3,
              color: AppColors.primary,
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _metric(
                'Total Revenue',
                _money(_result.totalRevenue),
                Icons.payments_outlined,
                AppColors.primary,
              ),
              _metric(
                'Total Orders',
                '${_result.totalOrders}',
                Icons.receipt_long_outlined,
                AppColors.primaryOrange,
              ),
              _metric(
                'Items Sold',
                '${_result.totalItems}',
                Icons.shopping_bag_outlined,
                AppColors.success,
              ),
              _metric(
                'Avg. Order Value',
                _money(_result.averageOrderValue),
                Icons.analytics_outlined,
                AppColors.info,
              ),
            ],
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, c) {
              final barCard = _chartCard(
                title: 'Comparison',
                subtitle:
                    'Perbandingan ${_barMetric.label.toLowerCase()} per ${_barDimension.label.toLowerCase()}',
                controls: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _miniToggle<BarChartDimension>(
                      options: BarChartDimension.values,
                      selected: _barDimension,
                      labelOf: (v) => v.label,
                      onSelect: (v) {
                        setState(() => _barDimension = v);
                        _load();
                      },
                    ),
                    _miniToggle<TrendMetric>(
                      options: const [
                        TrendMetric.revenue,
                        TrendMetric.itemsSold,
                        TrendMetric.orders,
                      ],
                      selected: _barMetric,
                      labelOf: (v) => v.label,
                      onSelect: (v) => setState(() => _barMetric = v),
                    ),
                  ],
                ),
                chart: _BarChart(rows: barRows, metric: _barMetric),
              );

              final trendCard = _chartCard(
                title: 'Trend',
                subtitle:
                    'Tren ${_trendMetric.label.toLowerCase()} per ${_trendPeriod.label.toLowerCase()}',
                controls: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _miniToggle<TrendPeriod>(
                      options: TrendPeriod.values,
                      selected: _trendPeriod,
                      labelOf: (v) => v.label,
                      onSelect: (v) {
                        setState(() => _trendPeriod = v);
                        _load();
                      },
                    ),
                    _miniToggle<TrendMetric>(
                      options: const [
                        TrendMetric.revenue,
                        TrendMetric.orders,
                        TrendMetric.itemsSold,
                      ],
                      selected: _trendMetric,
                      labelOf: (v) => v.label,
                      onSelect: (v) => setState(() => _trendMetric = v),
                    ),
                  ],
                ),
                chart: _LineChart(rows: trendRows, metric: _trendMetric),
              );

              if (c.maxWidth > 900) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: barCard),
                    const SizedBox(width: 16),
                    Expanded(child: trendCard),
                  ],
                );
              }
              return Column(
                children: [barCard, const SizedBox(height: 16), trendCard],
              );
            },
          ),
          const SizedBox(height: 16),
          _pieCard(pieRows),
          const SizedBox(height: 20),
          _table(),
        ],
      ),
    );
  }

  Widget _filters(List<String> categories) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.surfaceBorder),
    ),
    child: Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _dateButton('From ${_date(_start)}', () => _pickDate(true)),
        _dateButton('To ${_date(_end)}', () => _pickDate(false)),
        _select<ReportGrouping>(
          'Grouping',
          _grouping,
          ReportGrouping.values,
          _onGroupingChanged,
          (v) => v.label,
          allowAll: false,
        ),
        _select<String>('Category', _category, categories, (v) {
          setState(() => _category = v);
          _load();
        }, (v) => v),
        OutlinedButton.icon(
          onPressed: _reset,
          icon: const Icon(Icons.refresh_rounded, size: 17),
          label: const Text('Reset'),
        ),
      ],
    ),
  );

  Widget _dateButton(String text, VoidCallback onTap) => OutlinedButton.icon(
    onPressed: onTap,
    icon: const Icon(Icons.calendar_today_outlined, size: 16),
    label: Text(text),
  );

  Widget _select<T>(
    String label,
    T? value,
    List<T> values,
    ValueChanged<T?> onChanged,
    String Function(T) text, {
    bool allowAll = true,
    double width = 185,
  }) => SizedBox(
    width: width,
    child: DropdownButtonFormField<T>(
      key: ValueKey('$label-$value'),
      initialValue: value,
      isExpanded: true,
      isDense: true,
      decoration: InputDecoration(
        labelText: label,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
      ),
      items: [
        if (allowAll)
          DropdownMenuItem<T>(
            value: null,
            child: Text(
              'All $label',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ...values.map(
          (v) => DropdownMenuItem<T>(
            value: v,
            child: Text(
              text(v),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
      onChanged: onChanged,
    ),
  );

  Widget _miniToggle<T>({
    required List<T> options,
    required T selected,
    required String Function(T) labelOf,
    required ValueChanged<T> onSelect,
  }) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.surfaceBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((opt) {
          final isActive = opt == selected;
          return InkWell(
            onTap: () => onSelect(opt),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: isActive ? AppColors.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                labelOf(opt),
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: isActive ? Colors.white : AppColors.textSecondary,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _metric(String title, String value, IconData icon, Color color) =>
      SizedBox(
        width: 220,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.surfaceBorder),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.1),
                child: Icon(icon, color: color, size: 19),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _chartCard({
    required String title,
    required String subtitle,
    required Widget controls,
    required Widget chart,
  }) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.surfaceBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
        ),
        const SizedBox(height: 10),
        controls,
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          height: 260,
          child: ClipRect(child: chart),
        ),
      ],
    ),
  );

  Widget _pieCard(List<ReportRow> rows) {
    final total = rows.fold<double>(0, (acc, r) => acc + r.revenue);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Proportion / Share',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Kontribusi revenue berdasarkan ${_pieDimension.label.toLowerCase()}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
              _miniToggle<PieChartDimension>(
                options: PieChartDimension.values,
                selected: _pieDimension,
                labelOf: (v) => v.label,
                onSelect: (v) {
                  setState(() => _pieDimension = v);
                  _load();
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (rows.isEmpty)
            const SizedBox(
              width: double.infinity,
              height: 180,
              child: Center(
                child: Text(
                  'Belum ada data untuk filter ini',
                  style: TextStyle(color: AppColors.textMuted),
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, c) {
                final donut = SizedBox(
                  width: 215,
                  height: 215,
                  child: _PieChart(rows: rows, totalRevenue: total),
                );
                final legend = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < rows.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: _buildLegendRow(
                          color: _ChartPainter
                              .colors[i % _ChartPainter.colors.length],
                          label: rows[i].label,
                          row: rows[i],
                          sharePercent: total == 0
                              ? 0
                              : (rows[i].revenue / total) * 100,
                        ),
                      ),
                  ],
                );

                if (c.maxWidth > 560) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const SizedBox(width: 12),
                      donut,
                      const SizedBox(width: 32),
                      Expanded(child: legend),
                    ],
                  );
                }
                return Column(
                  children: [
                    Center(child: donut),
                    const SizedBox(height: 16),
                    legend,
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildLegendRow({
    required Color color,
    required String label,
    required ReportRow row,
    required double sharePercent,
  }) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '${row.orderCount} order',
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
        const SizedBox(width: 12),
        Text(
          _money(row.revenue),
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 54,
          child: Text(
            '${sharePercent.toStringAsFixed(1)}%',
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _table() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Text(
              'Ringkasan Transaksi (${_grouping.label})',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: DataTable(
                  columns: [
                    DataColumn(label: Text(_grouping.label)),
                    const DataColumn(label: Text('Orders'), numeric: true),
                    const DataColumn(label: Text('Items'), numeric: true),
                    const DataColumn(label: Text('Revenue'), numeric: true),
                    const DataColumn(
                      label: Text('Avg item price'),
                      numeric: true,
                    ),
                  ],
                  rows: _result.rows.isEmpty
                      ? const [
                          DataRow(
                            cells: [
                              DataCell(Text('Belum ada data')),
                              DataCell(Text('-')),
                              DataCell(Text('-')),
                              DataCell(Text('-')),
                              DataCell(Text('-')),
                            ],
                          ),
                        ]
                      : _result.rows
                            .map(
                              (r) => DataRow(
                                cells: [
                                  DataCell(Text(r.label)),
                                  DataCell(Text('${r.orderCount}')),
                                  DataCell(Text('${r.itemCount}')),
                                  DataCell(Text(_money(r.revenue))),
                                  DataCell(Text(_money(r.averageItemPrice))),
                                ],
                              ),
                            )
                            .toList(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatRupiah(num value) =>
    'Rp ${value.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')}';

String _formatCompactMetric(double value, TrendMetric metric) {
  if (metric != TrendMetric.revenue) {
    return value.round().toString();
  }
  if (value >= 1000000) {
    final m = value / 1000000;
    return 'Rp ${m.toStringAsFixed(m >= 10 ? 0 : 1)}jt';
  }
  if (value >= 1000) {
    final k = value / 1000;
    return 'Rp ${k.round()}rb';
  }
  return 'Rp ${value.round()}';
}

String _compactXAxisLabel(String raw, int count) {
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw) && count > 4) {
    return '${raw.substring(8, 10)}/${raw.substring(5, 7)}';
  }
  if (raw.length > 14 && count > 4) {
    return '${raw.substring(0, 12)}…';
  }
  return raw;
}

class _BarChart extends StatelessWidget {
  final List<ReportRow> rows;
  final TrendMetric metric;
  const _BarChart({required this.rows, required this.metric});
  @override
  Widget build(BuildContext c) => SizedBox.expand(
    child: CustomPaint(painter: _ChartPainter(rows, ChartKind.bar, metric)),
  );
}

class _LineChart extends StatelessWidget {
  final List<ReportRow> rows;
  final TrendMetric metric;
  const _LineChart({required this.rows, required this.metric});
  @override
  Widget build(BuildContext c) => SizedBox.expand(
    child: CustomPaint(painter: _ChartPainter(rows, ChartKind.line, metric)),
  );
}

class _PieChart extends StatelessWidget {
  final List<ReportRow> rows;
  final double totalRevenue;
  const _PieChart({required this.rows, required this.totalRevenue});
  @override
  Widget build(BuildContext c) => SizedBox.expand(
    child: CustomPaint(
      painter: _DonutChartPainter(rows: rows, totalRevenue: totalRevenue),
    ),
  );
}

enum ChartKind { bar, line }

class _ChartPainter extends CustomPainter {
  final List<ReportRow> rows;
  final ChartKind kind;
  final TrendMetric metric;
  _ChartPainter(this.rows, this.kind, this.metric);

  static const colors = [
    AppColors.primary,
    AppColors.primaryOrange,
    AppColors.success,
    AppColors.info,
    AppColors.amberYellow,
    AppColors.secondaryRed,
    Color(0xFF7C3AED),
    Color(0xFF0D9488),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 10 || size.height <= 10) return;

    if (rows.isEmpty) {
      final t = TextPainter(
        text: const TextSpan(
          text: 'Belum ada data untuk filter ini',
          style: TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
        textDirection: TextDirection.ltr,
      );
      t.layout(maxWidth: size.width);
      t.paint(
        canvas,
        Offset((size.width - t.width) / 2, (size.height - t.height) / 2),
      );
      return;
    }

    final leftPad = metric == TrendMetric.revenue ? 64.0 : 40.0;
    const rightPad = 18.0;
    const topPad = 24.0;
    const bottomPad = 42.0;

    final chartWidth = math.max(1.0, size.width - leftPad - rightPad);
    final chartHeight = math.max(1.0, size.height - topPad - bottomPad);
    final chart = Rect.fromLTWH(leftPad, topPad, chartWidth, chartHeight);

    final values = rows.map((r) => r.metricValue(metric)).toList();
    final rawMax = values.reduce(math.max);
    final maxVal = rawMax <= 0
        ? (metric == TrendMetric.revenue ? 1000.0 : 4.0)
        : rawMax * 1.18;

    final gridPaint = Paint()
      ..color = AppColors.surfaceBorder.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    final axisPaint = Paint()
      ..color = AppColors.surfaceBorder
      ..strokeWidth = 1.2;

    const ticks = 4;
    for (var t = 0; t <= ticks; t++) {
      final ratio = t / ticks;
      final y = chart.bottom - ratio * chart.height;
      canvas.drawLine(
        Offset(chart.left, y),
        Offset(chart.right, y),
        t == 0 ? axisPaint : gridPaint,
      );
      final tickVal = maxVal * ratio;
      final tickPainter = TextPainter(
        text: TextSpan(
          text: _formatCompactMetric(tickVal, metric),
          style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      );
      tickPainter.layout(maxWidth: leftPad - 8);
      tickPainter.paint(
        canvas,
        Offset(chart.left - tickPainter.width - 8, y - tickPainter.height / 2),
      );
    }

    canvas.drawLine(
      Offset(chart.left, chart.top),
      Offset(chart.left, chart.bottom),
      axisPaint,
    );

    final step = chart.width / rows.length;
    final barWidth = math.max(12.0, math.min(step * 0.56, 52.0));
    final points = <Offset>[];

    for (var i = 0; i < rows.length; i++) {
      final x = chart.left + step * (i + 0.5);
      final y = chart.bottom - (values[i] / maxVal) * chart.height;
      points.add(Offset(x, y));
    }

    if (kind == ChartKind.bar) {
      for (var i = 0; i < rows.length; i++) {
        final pt = points[i];
        final color = colors[i % colors.length];
        final barRect = RRect.fromLTRBAndCorners(
          pt.dx - barWidth / 2,
          pt.dy,
          pt.dx + barWidth / 2,
          chart.bottom,
          topLeft: const Radius.circular(6),
          topRight: const Radius.circular(6),
        );
        canvas.drawRRect(barRect, Paint()..color = color);

        final valText = TextPainter(
          text: TextSpan(
            text: _formatCompactMetric(values[i], metric),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        );
        valText.layout(maxWidth: math.max(step + 12, 64));
        valText.paint(
          canvas,
          Offset(
            (pt.dx - valText.width / 2).clamp(
              chart.left,
              math.max(chart.left, chart.right - valText.width),
            ),
            math.max(2, pt.dy - valText.height - 4),
          ),
        );
      }
    } else {
      if (points.length >= 2) {
        final areaPath = Path()..moveTo(points.first.dx, chart.bottom);
        for (final pt in points) {
          areaPath.lineTo(pt.dx, pt.dy);
        }
        areaPath
          ..lineTo(points.last.dx, chart.bottom)
          ..close();

        final areaPaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppColors.primary.withValues(alpha: 0.2),
              AppColors.primary.withValues(alpha: 0.01),
            ],
          ).createShader(chart);
        canvas.drawPath(areaPath, areaPaint);

        final linePath = Path()..moveTo(points.first.dx, points.first.dy);
        for (var i = 1; i < points.length; i++) {
          linePath.lineTo(points[i].dx, points[i].dy);
        }
        canvas.drawPath(
          linePath,
          Paint()
            ..color = AppColors.primary
            ..strokeWidth = 2.6
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      } else if (points.length == 1) {
        canvas.drawLine(
          Offset(chart.left, points.first.dy),
          Offset(chart.right, points.first.dy),
          Paint()
            ..color = AppColors.primary.withValues(alpha: 0.25)
            ..strokeWidth = 1.5,
        );
      }

      final showEveryVal = points.length <= 7 ? 1 : (points.length / 6).ceil();
      for (var i = 0; i < points.length; i++) {
        final pt = points[i];
        canvas.drawCircle(pt, 5.5, Paint()..color = Colors.white);
        canvas.drawCircle(pt, 4.0, Paint()..color = AppColors.primary);

        final isFirstOrLast = i == 0 || i == points.length - 1;
        if (isFirstOrLast || i % showEveryVal == 0) {
          final valText = TextPainter(
            text: TextSpan(
              text: _formatCompactMetric(values[i], metric),
              style: const TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          );
          valText.layout(maxWidth: math.max(step + 14, 66));
          valText.paint(
            canvas,
            Offset(
              (pt.dx - valText.width / 2).clamp(
                chart.left,
                math.max(chart.left, chart.right - valText.width),
              ),
              math.max(2, pt.dy - valText.height - 7),
            ),
          );
        }
      }
    }

    final labelStep = rows.length <= 7 ? 1 : (rows.length / 6).ceil();
    final maxLabelWidth = math.max(36.0, step * labelStep - 4);
    for (var i = 0; i < rows.length; i++) {
      final isEdge = i == 0 || i == rows.length - 1;
      if (!isEdge && i % labelStep != 0) continue;
      final pt = points[i];
      final label = TextPainter(
        text: TextSpan(
          text: _compactXAxisLabel(rows[i].label, rows.length),
          style: const TextStyle(fontSize: 9.5, color: AppColors.textMuted),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: 2,
        ellipsis: '…',
      );
      label.layout(maxWidth: maxLabelWidth);
      label.paint(
        canvas,
        Offset(
          (pt.dx - label.width / 2).clamp(
            chart.left - 8,
            math.max(chart.left - 8, size.width - label.width - 4),
          ),
          chart.bottom + 7,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) =>
      old.rows != rows || old.kind != kind || old.metric != metric;
}

class _DonutChartPainter extends CustomPainter {
  final List<ReportRow> rows;
  final double totalRevenue;
  _DonutChartPainter({required this.rows, required this.totalRevenue});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 10 || size.height <= 10 || rows.isEmpty) return;

    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = math.min(size.width, size.height) * 0.44;
    final innerRadius = outerRadius * 0.58;

    var start = -math.pi / 2;
    for (var i = 0; i < rows.length; i++) {
      final sweep = totalRevenue == 0
          ? (math.pi * 2) / rows.length
          : (rows[i].revenue / totalRevenue) * math.pi * 2;
      final color = _ChartPainter.colors[i % _ChartPainter.colors.length];
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerRadius),
        start,
        sweep,
        true,
        Paint()..color = color,
      );
      if (rows.length > 1) {
        canvas.drawLine(
          center,
          Offset(
            center.dx + math.cos(start) * outerRadius,
            center.dy + math.sin(start) * outerRadius,
          ),
          Paint()
            ..color = Colors.white
            ..strokeWidth = 2,
        );
      }
      start += sweep;
    }

    canvas.drawCircle(center, innerRadius, Paint()..color = Colors.white);

    final title = TextPainter(
      text: const TextSpan(
        text: 'Total',
        style: TextStyle(fontSize: 10, color: AppColors.textMuted),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    );
    title.layout(maxWidth: innerRadius * 1.8);
    title.paint(
      canvas,
      Offset(center.dx - title.width / 2, center.dy - title.height - 1),
    );

    final totalText = TextPainter(
      text: TextSpan(
        text: _formatCompactMetric(totalRevenue, TrendMetric.revenue),
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
          color: AppColors.textPrimary,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      maxLines: 1,
    );
    totalText.layout(maxWidth: innerRadius * 1.85);
    totalText.paint(
      canvas,
      Offset(center.dx - totalText.width / 2, center.dy + 1),
    );
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter old) =>
      old.rows != rows || old.totalRevenue != totalRevenue;
}
