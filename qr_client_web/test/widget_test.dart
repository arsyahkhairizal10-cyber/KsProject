import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_client_web/main.dart';
import 'package:qr_client_web/models/qr_models.dart';
import 'package:qr_client_web/services/qr_order_service.dart';
import 'package:qr_client_web/theme/qr_theme.dart';
import 'package:qr_flutter/qr_flutter.dart';

Future<void> _pumpTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets(
      'Root URL (/) shows branded Scan QR screen without any dummy outlet or dummy menus',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = QrOrderService(
      enableRealtime: false,
      httpClient: MockClient((_) async => http.Response('{}', 404)),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      QrClientWebApp(
        initialRouteOverride: '/',
        orderService: service,
      ),
    );
    await _pumpTransition(tester);

    expect(find.byKey(const ValueKey<String>('qr_brand_logo')), findsOneWidget);
    expect(find.text('Pindai QR Code Meja Outlet'), findsOneWidget);
    expect(find.text('Buka Menu Meja'), findsOneWidget);
    expect(find.text('Tellcome F&B Outlet'), findsNothing);
    expect(find.text('Nasi Goreng Spesial'), findsNothing);
  });

  testWidgets(
      'Valid URL /order/:storeCode/:tableToken with empty menus shows clean empty state without fallback data',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = MockClient((http.Request req) async {
      if (req.url.path.endsWith('/api/public/outlet-table/NEW-01/tbl-01')) {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'tenant_id': 'tenant-empty-1',
            'store_code': 'NEW-01',
            'outlet_name': 'Kafe Baru',
            'table_id': 't-01',
            'table_label': 'Meja 01',
            'estimated_wait_minutes': 0,
          }),
          200,
        );
      }
      if (req.url.path.endsWith('/api/public/menus')) {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'estimated_wait_minutes': 0,
            'categories': const <String>[],
            'menus': const <Map<String, dynamic>>[],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    final service = QrOrderService(enableRealtime: false, httpClient: client);
    addTearDown(service.dispose);

    await tester.pumpWidget(
      QrClientWebApp(
        initialRouteOverride: '/order/NEW-01/tbl-01',
        orderService: service,
      ),
    );
    await _pumpTransition(tester);

    expect(find.text('Kafe Baru'), findsOneWidget);
    expect(find.text('Meja 01'), findsOneWidget);
    expect(find.text('Menu Belum Tersedia'), findsOneWidget);
    expect(find.text('Nasi Goreng Spesial'), findsNothing);
  });

  testWidgets(
      'Explicit URL /order/:storeCode/:tableToken loads backend PostgreSQL data, enforces Pay-First Gate, and tracks Socket.IO updates',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic>? capturedOrderBody;

    final client = MockClient((http.Request req) async {
      if (req.url.path.endsWith('/api/public/outlet-table/STR-10/tbl-07')) {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'tenant_id': 'tenant-10',
            'store_code': 'STR-10',
            'outlet_name': 'Resto Harmoni',
            'table_id': 'uuid-tbl-7',
            'table_label': 'Meja 07',
            'estimated_wait_minutes': 10,
            'merchant_bank': <String, dynamic>{
              'bank_name': 'BCA',
              'bank_account_number': '8840219988',
              'bank_account_holder': 'Resto Harmoni Nusantara',
              'qris_merchant_id': 'ID1020304050',
            },
          }),
          200,
        );
      }
      if (req.url.path.endsWith('/api/public/menus')) {
        expect(req.url.queryParameters['tenant_id'], 'tenant-10');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'estimated_wait_minutes': 10,
            'categories': <String>['Hidangan Utama', 'Minuman'],
            'menus': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'm-1',
                'name': 'Mie Tek-Tek',
                'price': 25000,
                'prep_minutes': 8,
                'category': 'Hidangan Utama',
                'station_name': 'Wok',
                'is_available': true,
              },
              <String, dynamic>{
                'id': 'm-2',
                'name': 'Teh Lemon',
                'price': 12000,
                'prep_minutes': 3,
                'category': 'Minuman',
                'station_name': 'Bar',
                'is_available': true,
              },
            ],
          }),
          200,
        );
      }
      if (req.method == 'POST' && req.url.path.endsWith('/api/public/orders')) {
        capturedOrderBody = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'order_id': 'ord-501',
            'order_number': 'ORD-501',
            'invoice_number': 'INV-501',
            'total_amount': 62000,
            'estimated_wait_minutes': 11,
            'status': 'PENDING_PAYMENT',
            'payment_status': 'UNPAID',
            'qris_payload': '00020101021226580014ID.CO.QRIS.WWW0118936009',
            'expires_in_seconds': 300,
            'merchant_bank': <String, dynamic>{
              'bank_name': 'BCA',
              'bank_account_number': '8840219988',
              'bank_account_holder': 'Resto Harmoni Nusantara',
            },
          }),
          201,
        );
      }
      if (req.method == 'POST' &&
          req.url.path.endsWith('/api/public/orders/ord-501/verify-qris')) {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'order_id': 'ord-501',
            'order_number': 'ORD-501',
            'status': 'QUEUED',
            'payment_status': 'PAID',
            'auto_settled': true,
          }),
          200,
        );
      }
      if (req.method == 'GET' &&
          req.url.path.endsWith('/api/public/orders/ord-501')) {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'order_id': 'ord-501',
            'order_number': 'ORD-501',
            'status': 'PENDING_PAYMENT',
            'payment_status': 'UNPAID',
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    final service = QrOrderService(
      enableRealtime: false,
      httpClient: client,
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      QrClientWebApp(
        initialRouteOverride: '/order/STR-10/tbl-07',
        orderService: service,
      ),
    );
    await _pumpTransition(tester);

    expect(find.text('Resto Harmoni'), findsOneWidget);
    expect(find.text('Meja 07'), findsOneWidget);
    expect(find.text('Mie Tek-Tek'), findsOneWidget);
    expect(find.text('Teh Lemon'), findsOneWidget);

    // Uji real-time event station:load_updated mengubah banner estimasi dapur tanpa refresh
    service.handleIncomingStationLoadUpdated(
      const QrStationLoadEvent(
        estimatedWaitMinutes: 18,
        activeOrdersCount: 3,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(
      find.text(
        'Estimasi penyajian dapur saat ini ~18 menit',
        findRichText: true,
      ),
      findsOneWidget,
    );

    // Pastikan tombol + Tambah tidak berwarna oranye
    final addBtn = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey<String>('add_menu_m-1')),
    );
    expect(
      addBtn.style?.backgroundColor?.resolve(<WidgetState>{}),
      isNot(QrAppPalette.primaryOrange),
    );

    await tester.tap(find.byKey(const ValueKey<String>('add_menu_m-1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('inc_menu_m-1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('add_menu_m-2')));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('view_cart_bar')));
    await _pumpTransition(tester);

    await tester.enterText(
      find.byKey(const ValueKey<String>('customer_name_input')),
      'Budi Santoso',
    );
    // Geser ke kanan pada kontrol Slide-to-Confirm untuk lanjut ke pembayaran
    await tester.drag(
      find.byKey(const ValueKey<String>('proceed_to_payment_button')),
      const Offset(360, 0),
    );
    await _pumpTransition(tester);

    expect(capturedOrderBody!['total_amount'], 62000);
    expect(capturedOrderBody!['order_source'], 'QR');
    expect(find.text('#ORD-501'), findsOneWidget);
    expect(find.text('TERHUBUNG LANGSUNG KE REKENING TOKO'), findsOneWidget);
    expect(
      find.text('BCA • 8840219988 • a.n. Resto Harmoni Nusantara'),
      findsOneWidget,
    );
    expect(find.byType(QrImageView), findsOneWidget);

    // Geser ke kanan untuk verifikasi otomatis QRIS masuk ke rekening toko -> langsung masuk Status Pesanan tanpa kasir!
    await tester.drag(
      find.byKey(const ValueKey<String>('confirm_payment_button')),
      const Offset(360, 0),
    );
    await _pumpTransition(tester);

    expect(find.text('Status Pesanan'), findsOneWidget);
    expect(find.text('Pembayaran QRIS Terverifikasi Otomatis'), findsOneWidget);

    // Update real-time dari Koki di KDS Dapur -> Sedang Dimasak di Dapur
    service.handleIncomingOrderStatusUpdated(
      const QrOrderStatusEvent(
        orderId: 'ord-501',
        orderNumber: 'ORD-501',
        stage: QrOrderStage.cooking,
        estimatedWaitMinutes: 11,
      ),
    );
    await _pumpTransition(tester);

    expect(find.text('Sedang Dimasak di Dapur'), findsOneWidget);
  });
}
