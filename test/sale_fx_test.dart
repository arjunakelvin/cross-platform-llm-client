// Test klasifikasi sale (Limited Sale vs Super Sale) di PlanInfo dan
// smoke-test widget animasi sale (sale_fx.dart).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/plans_service.dart';
import 'package:privatelm/widgets/sale_fx.dart';

PlanInfo salePlan({
  bool saleActive = true,
  int discountPercent = 20,
  String saleEvent = '',
  int saleUntil = 0,
}) {
  return PlanInfo(
    id: 'p1',
    name: 'Paket Uji',
    kind: 'credit',
    priceIdr: 50000,
    credits: 10,
    tokenBonus: 0,
    tier: 'none',
    dailyReqLimit: 0,
    durationDays: 0,
    description: '',
    discountPercent: discountPercent,
    saleEvent: saleEvent,
    saleUntil: saleUntil,
    saleActive: saleActive,
  );
}

void main() {
  group('PlanInfo sale classification', () {
    test('tanpa sale → bukan sale sama sekali', () {
      expect(salePlan(saleActive: false).isLimitedSale, isFalse);
      expect(salePlan(discountPercent: 0).isLimitedSale, isFalse);
    });

    test('Limited Sale emas untuk event biasa', () {
      final p = salePlan(saleEvent: 'Harbolnas 11.11');
      expect(p.isLimitedSale, isTrue);
      expect(p.isSuperSale, isFalse);
    });

    test('Super Sale untuk nama event mengandung "super"', () {
      for (final name in const [
        'Super Sale 12.12',
        'SUPER SALE',
        'super sale',
        'Flash Super Sale 17.08',
      ]) {
        final p = salePlan(saleEvent: name);
        expect(p.isLimitedSale, isTrue, reason: name);
        expect(p.isSuperSale, isTrue, reason: name);
      }
    });

    test('sale tanpa nama event tapi punya batas waktu → Limited Sale', () {
      final p = salePlan(saleUntil: DateTime.now().millisecondsSinceEpoch + 86400000);
      expect(p.isLimitedSale, isTrue);
      expect(p.isSuperSale, isFalse);
    });
  });

  group('sale_fx widgets', () {
    testWidgets('SaleNavBadge tampil (ikon jam + tulisan SALE)', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(child: SaleNavBadge()),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('SALE'), findsOneWidget);
      expect(find.byIcon(Icons.access_time_rounded), findsOneWidget);
    });

    testWidgets('SuperSaleFireworks dan ShimmerSweep bisa dibangun',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                SizedBox(
                  height: 180,
                  width: 320,
                  child: const SuperSaleFireworks(),
                ),
                const ShimmerSweep(
                  child: SizedBox(
                    height: 40,
                    width: 320,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      // Dua FrameBuilder berjalan tanpa error.
      expect(find.byType(SuperSaleFireworks), findsOneWidget);
      expect(find.byType(ShimmerSweep), findsOneWidget);
      // Locate the painter (internal) rudimentarily via CustomPaint.
      expect(find.byType(CustomPaint), findsWidgets);
    });
  });
}
