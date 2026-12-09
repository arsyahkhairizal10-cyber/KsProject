import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_admin_tablet/main.dart';

void main() {
  testWidgets(
      'All 5 Figma-matched POS & Admin screens render cleanly at 1280x884 with interactive controls',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const PosAdminApp());
    await tester.pumpAndSettle();

    // 1. Layar POS & Admin
    expect(find.text('Tellcome • KS-8616'), findsOneWidget);
    expect(find.text('Nasi Goreng Spesial'), findsOneWidget);
    expect(find.text('Ayam Goreng Lengkuas'), findsOneWidget);
    expect(find.text('HABIS'), findsOneWidget);
    expect(find.text('Pesanan Baru'), findsOneWidget);
    expect(find.text('Rp 74.000'), findsOneWidget);
    expect(find.text('Proses Pembayaran & Kirim ke Dapur'), findsOneWidget);

    // 2. Layar Antrean Verifikasi Bayar QR
    await tester
        .tap(find.byKey(const ValueKey<String>('pos_nav_qrVerification')));
    await tester.pumpAndSettle();
    expect(find.text('Verifikasi Pembayaran Self-Order QR'), findsOneWidget);
    expect(find.text('2 Menunggu Konfirmasi'), findsOneWidget);
    expect(find.text('#QR-109'), findsOneWidget);
    expect(find.text('#QR-110'), findsOneWidget);
    expect(find.text('Rp 92.000'), findsOneWidget);

    // Klik konfirmasi salah satu pesanan -> sisa 1
    await tester.tap(find.byKey(const ValueKey<String>('verify_order_qr-109')));
    await tester.pumpAndSettle();
    expect(find.text('1 Menunggu Konfirmasi'), findsOneWidget);

    // 3. Layar Admin Manajemen Menu & Stasiun
    await tester
        .tap(find.byKey(const ValueKey<String>('pos_nav_menuAndStation')));
    await tester.pumpAndSettle();
    expect(find.text('Manajemen Menu & Routing Stasiun KDS'), findsOneWidget);
    expect(find.text('+ Tambah Menu Baru'), findsOneWidget);
    expect(find.text('STASIUN KDS TUJUAN'), findsOneWidget);

    // 4. Layar Manajemen Meja & Generator QR
    await tester.tap(find.byKey(const ValueKey<String>('pos_nav_tableAndQr')));
    await tester.pumpAndSettle();
    expect(find.text('Manajemen Meja & QR Code Dine-In'), findsOneWidget);
    expect(find.text('Store Code: KS-8616'), findsOneWidget);
    expect(find.text('/order/KS-8616/m01'), findsOneWidget);
    expect(find.text('/order/KS-8616/m04'), findsOneWidget);
    expect(find.text('Unduh PNG'), findsNWidgets(4));
    expect(find.text('Cetak QR'), findsNWidgets(4));

    // 5. Layar Laporan Penjualan Harian
    await tester.tap(find.byKey(const ValueKey<String>('pos_nav_dailyReport')));
    await tester.pumpAndSettle();
    expect(find.text('Laporan Penjualan & Performa Outlet'), findsOneWidget);
    expect(find.text('Total Omzet Hari Ini'), findsOneWidget);
    expect(find.text('62% QRIS • 38% Tunai'), findsOneWidget);
    expect(find.text('08:40 menit'), findsOneWidget);
    expect(find.text('#ORD-2038'), findsOneWidget);
  });
}
