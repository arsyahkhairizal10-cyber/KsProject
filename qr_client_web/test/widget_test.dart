import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_client_web/main.dart';
import 'package:qr_client_web/theme/qr_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUp(() {
    qrThemeController.value = ThemeMode.dark;
  });

  testWidgets(
      'End-to-end Dine-In flow: default table, menu catalog, HABIS stock, cart note, Pay-First QRIS/Cashier, and real-time status tracker',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const QrClientWebApp());
    await _pumpTransition(tester);

    // 1. Header identitas outlet & meja default + bebas kata Demo/Simulasi
    expect(find.text('Kopi Senja'), findsOneWidget);
    expect(find.text('Meja 08 • Dine-In'), findsOneWidget);
    expect(find.text('Estimasi Dapur ~12 mnt'), findsOneWidget);
    expect(find.textContaining('Demo'), findsNothing);
    expect(find.textContaining('Simulasi'), findsNothing);

    // Toggle tema Gelap -> Terang -> Gelap
    await tester
        .tap(find.byKey(const ValueKey<String>('theme_toggle_button')));
    await _pumpTransition(tester);
    expect(qrThemeController.value, ThemeMode.light);

    await tester
        .tap(find.byKey(const ValueKey<String>('theme_toggle_button')));
    await _pumpTransition(tester);
    expect(qrThemeController.value, ThemeMode.dark);

    // 2. Tab kategori menu tersedia lengkap
    expect(find.text('Semua'), findsOneWidget);
    expect(find.text('Makanan Utama'), findsOneWidget);
    expect(find.text('Camilan'), findsOneWidget);
    expect(find.text('Minuman'), findsOneWidget);

    // 3. Tambah Ayam Goreng Lengkuas (Rp 38.000) x 2 ke keranjang
    await tester.tap(find.byKey(const ValueKey<String>('add_menu_MN-001')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('inc_menu_MN-001')));
    await tester.pump();

    expect(find.text('2 item'), findsOneWidget);
    expect(find.text('Rp 76.000'), findsOneWidget);
    expect(find.text('Lihat Keranjang'), findsOneWidget);

    // 4. Buka Keranjang -> isi catatan khusus & verifikasi Subtotal, PB1 10%, Total
    await tester.tap(find.byKey(const ValueKey<String>('view_cart_bar')));
    await _pumpTransition(tester);

    expect(find.text('Keranjang Pesanan'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('cart_note_MN-001')),
      'Sambal dipisah',
    );
    await tester.pump();

    expect(find.text('Rp 7.600'), findsOneWidget); // PB1 10%
    expect(find.text('Rp 83.600'), findsOneWidget); // Total

    // 5. Lanjut ke Pembayaran (Pay-First Gate)
    await tester
        .tap(find.byKey(const ValueKey<String>('proceed_payment_button')));
    await _pumpTransition(tester);

    expect(find.text('Pembayaran Pesanan'), findsOneWidget);
    expect(find.text('QRIS Instan'), findsOneWidget);
    expect(find.text('Bayar Tunai di Kasir'), findsOneWidget);
    expect(
      find.text('Status: Menunggu Verifikasi Pembayaran QRIS'),
      findsOneWidget,
    );

    // Uji pindah ke metode Bayar Tunai di Kasir -> menghasilkan Nomor Tagihan INV-...
    await tester.tap(find.byKey(const ValueKey<String>('method_cashier')));
    await tester.pump();
    expect(find.text('Nomor Tagihan Kasir'), findsOneWidget);
    expect(find.textContaining('INV-KS8821'), findsOneWidget);

    // Kembali ke QRIS Instan lalu konfirmasi pembayaran
    await tester.tap(find.byKey(const ValueKey<String>('method_qris')));
    await tester.pump();
    await tester
        .tap(find.byKey(const ValueKey<String>('confirm_payment_button')));
    await _pumpTransition(tester);

    // 6. Halaman Status Pesanan Aktif (#ORD-...) + stepper 3 tahap + catatan + Pesan Lagi
    expect(find.text('Status Pesanan Aktif'), findsOneWidget);
    expect(find.text('#ORD-2051'), findsOneWidget);
    expect(find.text('Pesanan Diterima'), findsOneWidget);
    expect(find.text('Sedang Dimasak di Dapur'), findsOneWidget);
    expect(find.text('Siap Disajikan'), findsOneWidget);
    expect(find.text('Sambal dipisah'), findsOneWidget);

    // Simulasikan waktu berjalan 10 detik -> status berubah ke Sedang Dimasak di Dapur
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Pesan Lagi'), findsOneWidget);

    // Ketuk Pesan Lagi -> kembali ke katalog menu dengan banner pesanan aktif
    await tester.tap(find.byKey(const ValueKey<String>('order_again_button')));
    await _pumpTransition(tester);
    expect(find.textContaining('#ORD-2051'), findsOneWidget);
    expect(find.text('Lacak Status'), findsOneWidget);
  });

  testWidgets(
      'Multi-tenant route /order/:storeCode/:tableToken resolves outlet & table and disables HABIS items',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const QrClientWebApp(
        initialRouteOverride: '/order/KS-9102/meja-14',
      ),
    );
    await _pumpTransition(tester);

    expect(find.text('Kopi Senja Kemang'), findsOneWidget);
    expect(find.text('KITCHEN SYNCH • KS-9102'), findsOneWidget);
    expect(find.text('Meja 14 • Dine-In'), findsOneWidget);

    // Filter ke Minuman -> verifikasi Es Jeruk Peras Murni berlabel HABIS dan tidak punya tombol Tambah
    final minumanTab = find.text('Minuman');
    await tester.ensureVisible(minumanTab);
    await tester.tap(minumanTab);
    await tester.pump();

    expect(find.text('Es Jeruk Peras Murni'), findsOneWidget);
    expect(find.text('HABIS'), findsWidgets);
    expect(find.byKey(const ValueKey<String>('add_menu_MN-016')), findsNothing);
  });
}
