// Test klasifikasi promo (Limited Sale vs Spesial Item) di PlanInfo dan
// smoke-test widget animasi promo (sale_fx.dart).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/plans_service.dart';
import 'package:privatelm/widgets/sale_fx.dart';

PlanInfo salePlan({
  bool saleActive = true,
  String saleType = 'limited',
  int discountPercent = 20,
  String saleEvent = '',
  int saleUntil = 0,
  int priceIdr = 50000,
  int finalPriceIdr = 0,
}) {
  return PlanInfo(
    id: 'p1',
    name: 'Paket Uji',
    kind: 'credit',
    priceIdr: priceIdr,
    credits: 10,
    tokenBonus: 0,
    tier: 'none',
    dailyReqLimit: 0,
    durationDays: 0,
    description: '',
    discountPercent: discountPercent,
    saleType: saleType,
    saleEvent: saleEvent,
    saleUntil: saleUntil,
    saleActive: saleActive,
    finalPriceIdr: finalPriceIdr,
  );
}

void main() {
  group('PlanInfo sale classification', () {
    test('tanpa sale → bukan promo sama sekali', () {
      expect(salePlan(saleActive: false, saleType: '').isLimitedSale, isFalse);
      expect(salePlan(saleActive: false, saleType: '').isSpecialItem, isFalse);
      expect(salePlan(discountPercent: 0, saleType: 'limited').isLimitedSale,
          isFalse);
    });

    test('Limited Sale emas untuk diskon + event/durasi', () {
      final p = salePlan(saleEvent: 'Harbolnas 11.11');
      expect(p.isLimitedSale, isTrue);
      expect(p.isSpecialItem, isFalse);
      expect(p.hasSale, isTrue);
    });

    test('Limited Sale tanpa nama event tapi punya batas waktu', () {
      final p = salePlan(
          saleUntil: DateTime.now().millisecondsSinceEpoch + 86400000);
      expect(p.isLimitedSale, isTrue);
      expect(p.isSpecialItem, isFalse);
    });

    test('Spesial Item: harga final, tanpa diskon & durasi', () {
      final p = salePlan(
        saleType: 'special',
        discountPercent: 0,
        saleEvent: '',
        saleUntil: 0,
        priceIdr: 45000,
        finalPriceIdr: 45000,
      );
      expect(p.isSpecialItem, isTrue);
      expect(p.hasSale, isTrue);
      expect(p.isLimitedSale, isFalse, reason: 'tanpa diskon/durasi');
      expect(p.payablePriceIdr, 45000, reason: 'harga tertera dipakai apa adanya');
      expect(p.limitedStockLeft, isNull, reason: 'tanpa stok sale');
      expect(p.isLimitedStockSoldOut, isFalse);
    });

    test('nama event mengandung "super" bukan penentu (pakai saleType)', () {
      final p = salePlan(saleType: 'limited', saleEvent: 'Super Sale 12.12');
      expect(p.isLimitedSale, isTrue,
          reason: 'tipe limited tetap emas meski ada kata super');
      expect(p.isSpecialItem, isFalse);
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

    testWidgets('SpecialItemFireworks dan ShimmerSweep bisa dibangun',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                SizedBox(
                  height: 180,
                  width: 320,
                  child: const SpecialItemFireworks(),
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
      expect(find.byType(SpecialItemFireworks), findsOneWidget);
      expect(find.byType(ShimmerSweep), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
    });
  });
}
