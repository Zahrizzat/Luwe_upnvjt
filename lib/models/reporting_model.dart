enum ReportGrouping { day, week, month, product, category }

extension ReportGroupingLabel on ReportGrouping {
  String get label {
    switch (this) {
      case ReportGrouping.day:
        return 'Day';
      case ReportGrouping.week:
        return 'Week';
      case ReportGrouping.month:
        return 'Month';
      case ReportGrouping.product:
        return 'Menu Item';
      case ReportGrouping.category:
        return 'Category';
    }
  }
}

enum BarChartDimension { product, category }

extension BarChartDimensionLabel on BarChartDimension {
  String get label {
    switch (this) {
      case BarChartDimension.product:
        return 'Menu Item';
      case BarChartDimension.category:
        return 'Category';
    }
  }
}

enum TrendPeriod { day, week, month }

extension TrendPeriodLabel on TrendPeriod {
  String get label {
    switch (this) {
      case TrendPeriod.day:
        return 'Day';
      case TrendPeriod.week:
        return 'Week';
      case TrendPeriod.month:
        return 'Month';
    }
  }
}

enum TrendMetric { revenue, orders, itemsSold }

extension TrendMetricLabel on TrendMetric {
  String get label {
    switch (this) {
      case TrendMetric.revenue:
        return 'Revenue';
      case TrendMetric.orders:
        return 'Orders';
      case TrendMetric.itemsSold:
        return 'Items Sold';
    }
  }
}

enum PieChartDimension { category, product }

extension PieChartDimensionLabel on PieChartDimension {
  String get label {
    switch (this) {
      case PieChartDimension.category:
        return 'Category';
      case PieChartDimension.product:
        return 'Menu Item';
    }
  }
}

class ReportFilters {
  final DateTime startDate;
  final DateTime endDate;
  final String? category;
  final int? storeId;
  final ReportGrouping grouping;
  final BarChartDimension barDimension;
  final TrendPeriod trendPeriod;
  final PieChartDimension pieDimension;

  const ReportFilters({
    required this.startDate,
    required this.endDate,
    this.category,
    this.storeId,
    this.grouping = ReportGrouping.day,
    this.barDimension = BarChartDimension.product,
    this.trendPeriod = TrendPeriod.day,
    this.pieDimension = PieChartDimension.category,
  });

  ReportFilters copyWith({
    DateTime? startDate,
    DateTime? endDate,
    String? category,
    int? storeId,
    ReportGrouping? grouping,
    BarChartDimension? barDimension,
    TrendPeriod? trendPeriod,
    PieChartDimension? pieDimension,
    bool clearCategory = false,
    bool clearStoreId = false,
  }) => ReportFilters(
    startDate: startDate ?? this.startDate,
    endDate: endDate ?? this.endDate,
    category: clearCategory ? null : (category ?? this.category),
    storeId: clearStoreId ? null : (storeId ?? this.storeId),
    grouping: grouping ?? this.grouping,
    barDimension: barDimension ?? this.barDimension,
    trendPeriod: trendPeriod ?? this.trendPeriod,
    pieDimension: pieDimension ?? this.pieDimension,
  );
}

class ReportRow {
  final String label;
  final int orderCount;
  final int itemCount;
  final double revenue;
  final double averageItemPrice;

  const ReportRow({
    required this.label,
    required this.orderCount,
    required this.itemCount,
    required this.revenue,
    required this.averageItemPrice,
  });

  double metricValue(TrendMetric metric) {
    switch (metric) {
      case TrendMetric.revenue:
        return revenue;
      case TrendMetric.orders:
        return orderCount.toDouble();
      case TrendMetric.itemsSold:
        return itemCount.toDouble();
    }
  }
}

class ReportingResult {
  final List<ReportRow> rows;
  final List<ReportRow> barRows;
  final List<ReportRow> trendRows;
  final List<ReportRow> pieRows;
  final int totalOrders;
  final int totalItems;
  final double totalRevenue;
  final double averageOrderValue;

  const ReportingResult({
    required this.rows,
    this.barRows = const [],
    this.trendRows = const [],
    this.pieRows = const [],
    required this.totalOrders,
    required this.totalItems,
    required this.totalRevenue,
    required this.averageOrderValue,
  });

  static const empty = ReportingResult(
    rows: [],
    barRows: [],
    trendRows: [],
    pieRows: [],
    totalOrders: 0,
    totalItems: 0,
    totalRevenue: 0,
    averageOrderValue: 0,
  );
}
