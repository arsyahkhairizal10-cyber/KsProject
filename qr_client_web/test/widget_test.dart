import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_client_web/main.dart';
import 'package:qr_client_web/models/qr_models.dart';
import 'package:qr_client_web/services/qr_order_service.dart';

Future<void> _pumpTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets(
      'Missing or invalid QR route shows clean invalid table state without dummy data',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = QrOrderService(
      enableRealtime: false,
      httpClient: MockClient((_) async => http.Response('{"error":"not_found"}', 404)),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      QrClientWebApp(
        initialRouteOverride: '/',
        orderService: service,
      ),
    );
    await _pumpTransition(tester);

    expect(
      find.text('QR Code Meja Tidak Valid atau Tidak Ditemukan'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('view_cart_bar')), findsNothing);
  });

  testWidgets(
      'Empty menu API response [] shows Menu Belum Tersedia without fallback dummy items',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = MockClient((http.Request req) async {
      if (req.url.path.contains('/api/public/outlet-table/')) {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'tenant_id': 't-empty',
            'outlet_name': 'Bistro Utama',
            'store_code': 'BST-01',
            'table_label': 'Meja 01',
            'estimated_wait_minutes': 0,
          }),
          200,
        );
      }
      if (req.url.path.endsWith('/api/public/menus')) {
        return http.Response('[]', 200);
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
        initialRouteOverride: '/order/BST-01/token-m1',
        orderService: service,
      ),
    );
    await _pumpTransition(tester);

    expect(find.text('Bistro Utama'), findsOneWidget);
    expect(find.text('Meja 01'), findsOneWidget);
    expect(find.text('Menu Belum Tersedia'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('view_cart_bar')), findsNothing);
  });

  testWidgets(
      'End-to-end API & real-time Socket.IO flow: dynamic URL, empty initial cart, required customer name, Pay-First POST, and real-time order stages',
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
          }),
          201,
        );
      }
      return http.Response('{}', 404);
    });

    final service = QrOrderService(
      enableRealtime: false,
      httpClient: client,
    );
    addTearDown(service.dispose);

    expect(
      QrOrderService.orderRoomName('tenant-10', 'ord-501'),
      'tenant_tenant-10_order_ord-501',
    );

    await tester.pumpWidget(
      QrClientWebApp(
        initialRouteOverride: '/order/STR-10/tbl-07',
        orderService: service,
      ),
    );
    await _pumpTransition(tester);

    // 1. Katalog dimuat dari API, keranjang dimulai dari 0 (floating bar tersembunyi)
    expect(find.text('Resto Harmoni'), findsOneWidget);
    expect(find.text('Meja 07'), findsOneWidget);
    expect(find.text('Mie Tek-Tek'), findsOneWidget);
    expect(find.text('Teh Lemon'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('view_cart_bar')), findsNothing);

    // Tambah 2x Mie Tek-Tek (50.000) + 1x Teh Lemon (12.000) = 62.000 (tanpa pajak)
    await tester.tap(find.byKey(const ValueKey<String>('add_menu_m-1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('inc_menu_m-1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('add_menu_m-2')));
    await tester.pump();

    expect(find.text('3 Item • Rp 62.000'), findsOneWidget);

    // 2. Buka Keranjang -> Nama Pemesan kosong -> validasi wajib isi
    await tester.tap(find.byKey(const ValueKey<String>('view_cart_bar')));
    await _pumpTransition(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('proceed_to_payment_button')),
    );
    await tester.pump();
    expect(find.text('Nama pemesan wajib diisi.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('customer_name_input')),
      'Budi Santoso',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('proceed_to_payment_button')),
    );
    await _pumpTransition(tester);

    expect(capturedOrderBody, isNotNull);
    expect(capturedOrderBody!['customer_name'], 'Budi Santoso');
    expect(capturedOrderBody!['total_amount'], 62000);
    expect(capturedOrderBody!.containsKey('tax_amount'), isFalse);

    // 3. Layar Pembayaran QRIS menampilkan data asli dari backend
    expect(find.text('Pembayaran QRIS'), findsOneWidget);
    expect(find.text('#ORD-501'), findsOneWidget);
    expect(find.text('Rp 62.000'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('qris_matrix_box')), findsOneWidget);

    // Webhook Socket.IO: Pembayaran lunas & Diterima Dapur -> otomatis pindah ke Status Pesanan
    service.handleIncomingOrderStatusUpdated(
      const QrOrderStatusEvent(
        orderId: 'ord-501',
        orderNumber: 'ORD-501',
        stage: QrOrderStage.receivedByKitchen,
        estimatedWaitMinutes: 11,
      ),
    );
    await _pumpTransition(tester);

    expect(find.text('Status Pesanan'), findsOneWidget);
    expect(find.text('#ORD-501 • Meja 07'), findsOneWidget);
    expect(find.text('● Pembayaran Lunas (QRIS)'), findsOneWidget);
    expect(find.text('Diterima Dapur'), findsOneWidget);

    // KDS Dapur mengubah status -> Sedang Dimasak -> Siap Disajikan secara real-time
    service.handleIncomingOrderStatusUpdated(
      const QrOrderStatusEvent(
        orderId: 'ord-501',
        orderNumber: 'ORD-501',
        stage: QrOrderStage.cooking,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Sedang Dimasak'), findsOneWidget);

    service.handleIncomingOrderStatusUpdated(
      const QrOrderStatusEvent(
        orderId: 'ord-501',
        orderNumber: 'ORD-501',
        stage: QrOrderStage.ready,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Siap Disajikan'), findsOneWidget);

    // Kembali ke katalog & uji event menu:stock_changed mengunci Stok Habis real-time
    await tester.tap(find.byKey(const ValueKey<String>('order_again_button')));
    await _pumpTransition(tester);

    service.handleIncomingMenuStockChanged('m-2', false);
    await tester.pump();
    await tester.pump();
    expect(find.text('HABIS'), findsOneWidget);
    expect(find.text('Stok Habis'), findsOneWidget);
  });
}
