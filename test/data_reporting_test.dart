import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luwe_app/models/reporting_model.dart';
import 'package:luwe_app/providers/app_state.dart';
import 'package:luwe_app/screens/seller/data_reporting_screen.dart';
import 'package:luwe_app/services/database_service.dart';

class _StubReportingAppState extends AppState {
  ReportingResult stubResult;
  final List<ReportFilters> recordedFilters = [];

  _StubReportingAppState(this.stubResult);

  @override
  bool get isDbConnected => true;

  @override
  Future<bool> reconnectDatabase() async => true;

  @override
  Future<ReportingResult> fetchReporting(ReportFilters filters) async {
    recordedFilters.add(filters);
    return stubResult;
  }
}

void main() {
  testWidgets(
    'DataReportingScreen renders store-only Bar, Line, and Donut charts without Status or Scope controls',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final state = _StubReportingAppState(
        const ReportingResult(
          rows: [
            ReportRow(
              label: '2026-11-19',
              orderCount: 4,
              itemCount: 8,
              revenue: 120000,
              averageItemPrice: 15000,
            ),
            ReportRow(
              label: '2026-11-20',
              orderCount: 7,
              itemCount: 14,
              revenue: 210000,
              averageItemPrice: 15000,
            ),
            ReportRow(
              label: '2026-11-21',
              orderCount: 12,
              itemCount: 22,
              revenue: 330000,
              averageItemPrice: 15000,
            ),
          ],
          barRows: [
            ReportRow(
              label: 'Ayam Geprek Sambal Bawang',
              orderCount: 10,
              itemCount: 18,
              revenue: 270000,
              averageItemPrice: 15000,
            ),
            ReportRow(
              label: 'Dimsum Ayam Mentai',
              orderCount: 8,
              itemCount: 12,
              revenue: 192000,
              averageItemPrice: 16000,
            ),
            ReportRow(
              label: 'Es Kopi Susu Gula Aren',
              orderCount: 9,
              itemCount: 14,
              revenue: 168000,
              averageItemPrice: 12000,
            ),
          ],
          trendRows: [
            ReportRow(
              label: '2026-11-19',
              orderCount: 4,
              itemCount: 8,
              revenue: 120000,
              averageItemPrice: 15000,
            ),
            ReportRow(
              label: '2026-11-20',
              orderCount: 7,
              itemCount: 14,
              revenue: 210000,
              averageItemPrice: 15000,
            ),
            ReportRow(
              label: '2026-11-21',
              orderCount: 12,
              itemCount: 22,
              revenue: 330000,
              averageItemPrice: 15000,
            ),
          ],
          pieRows: [
            ReportRow(
              label: 'Makanan Utama',
              orderCount: 12,
              itemCount: 22,
              revenue: 330000,
              averageItemPrice: 15000,
            ),
            ReportRow(
              label: 'Cemilan & Snack',
              orderCount: 6,
              itemCount: 12,
              revenue: 198000,
              averageItemPrice: 16500,
            ),
            ReportRow(
              label: 'Minuman Segar',
              orderCount: 5,
              itemCount: 10,
              revenue: 132000,
              averageItemPrice: 13200,
            ),
          ],
          totalOrders: 23,
          totalItems: 44,
          totalRevenue: 660000,
          averageOrderValue: 28695,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DataReportingScreen(state: state)),
        ),
      );
      await tester.pumpAndSettle();

      // Status, Scope, and Tenant/Store controls must NOT be present
      expect(find.text('All Status'), findsNothing);
      expect(find.text('Order Status'), findsNothing);
      expect(find.text('Scope'), findsNothing);
      expect(find.text('Semua Toko'), findsNothing);
      expect(find.text('Tenant / Store'), findsNothing);

      expect(find.text('Dashboard & Data Reporting'), findsOneWidget);
      expect(find.text('Comparison'), findsOneWidget);
      expect(find.text('Trend'), findsOneWidget);
      expect(find.text('Proportion / Share'), findsOneWidget);
      expect(find.text('Rp 660.000'), findsOneWidget);
      expect(find.text('50.0%'), findsOneWidget);
      expect(find.text('30.0%'), findsOneWidget);
      expect(find.text('20.0%'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Verify toggles dynamically update filters
      await tester.ensureVisible(find.text('Week'));
      await tester.tap(find.text('Week'));
      await tester.pumpAndSettle();
      expect(state.recordedFilters.last.trendPeriod, TrendPeriod.week);

      // Verify all 3 charts (Bar, Line, Donut) have valid non-zero dimensions
      final customPaints = find.descendant(
        of: find.byType(DataReportingScreen),
        matching: find.byType(CustomPaint),
      );
      var chartCount = 0;
      for (final element in customPaints.evaluate()) {
        final size = element.size ?? Size.zero;
        if (size.height >= 200) {
          chartCount++;
          expect(size.width, greaterThan(180));
        }
      }
      expect(chartCount, greaterThanOrEqualTo(3));

      // Verify narrower width has zero overflow
      tester.view.physicalSize = const Size(760, 900);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'Live MySQL fetchReporting strictly isolates to a single store and completed orders',
    () async {
      final db = DatabaseService();
      final connected = await db.connect();
      expect(connected, isTrue);

      final now = DateTime.now();
      final end = DateTime(now.year, now.month, now.day);
      final start = end.subtract(const Duration(days: 89));

      final res = await db.fetchReporting(
        ReportFilters(
          startDate: start,
          endDate: end,
          storeId: 1,
          grouping: ReportGrouping.day,
          barDimension: BarChartDimension.product,
          trendPeriod: TrendPeriod.day,
          pieDimension: PieChartDimension.category,
        ),
      );

      expect(res.totalOrders, greaterThanOrEqualTo(10));
      expect(res.barRows.length, greaterThanOrEqualTo(4));
      expect(res.trendRows.length, greaterThanOrEqualTo(5));
      expect(res.pieRows.length, greaterThanOrEqualTo(3));

      // Ensure Store 2's products are NEVER included in Store 1's report
      final store1BarNames = res.barRows.map((r) => r.label).toList();
      expect(store1BarNames, isNot(contains('Risol Mayo Beef Melted SIFO')));
      expect(store1BarNames, isNot(contains('Es Matcha Latte Kampus')));

      // Null storeId must return empty (never leak cross-store data)
      final noStoreRes = await db.fetchReporting(
        ReportFilters(startDate: start, endDate: end, storeId: null),
      );
      expect(noStoreRes.totalOrders, 0);
      expect(noStoreRes.rows, isEmpty);
    },
  );
}
