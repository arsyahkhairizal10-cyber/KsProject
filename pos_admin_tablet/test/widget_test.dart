import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_admin_tablet/main.dart';
import 'package:pos_admin_tablet/models/pos_models.dart';
import 'package:pos_admin_tablet/screens/pos_shell_screen.dart';
import 'package:pos_admin_tablet/services/pos_api_service.dart';
import 'package:pos_admin_tablet/theme/pos_theme.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      'App opens with animated Splash Screen logo and transitions to Multi-Tenant SaaS Registration',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(1280, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final mockClient = MockClient((req) async {
      if (req.url.path == '/api/auth/register') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'tenant_id': 'tenant-new-001',
            'token': 'signed-jwt-token',
            'outlet': <String, dynamic>{
              'id': 'tenant-new-001',
              'tenant_id': 'tenant-new-001',
              'store_code': 'KN-7421',
              'outlet_name': body['outlet_name'],
              'business_type': body['business_type'],
              'owner_name': body['owner_name'],
              'phone': body['phone'],
              'city': body['city'],
              'email': body['email'],
              'address': body['address'],
            },
            'user': <String, dynamic>{
              'id': 'owner-001',
              'name': body['owner_name'],
              'email': body['email'],
              'role': 'OWNER',
            },
            'stations': const <Map<String, dynamic>>[],
            'tables': const <Map<String, dynamic>>[],
          }),
          201,
        );
      }
      return http.Response('[]', 200);
    });

    final api = PosApiService(
      baseUrl: 'http://localhost:3000',
      enableNetwork: true,
      httpClient: mockClient,
    );

    await tester.pumpWidget(
      PosAdminApp(
        splashDuration: const Duration(milliseconds: 250),
        apiService: api,
      ),
    );

    // 1. Splash screen menampilkan logo usaha dan judul platform
    expect(find.byKey(const ValueKey<String>('pos_splash_logo')), findsOneWidget);
    expect(find.text('KITCHEN SYNCH'), findsOneWidget);
    expect(find.text('Cloud POS & Kitchen Operating System'), findsOneWidget);

    // 2. Transisi otomatis ke layar Registrasi Bisnis Multi-Tenant
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.text('Registrasi Perusahaan Baru'), findsOneWidget);
    // Pastikan panel teks pemasaran di sisi kiri sudah dihilangkan (full-screen fokus form)
    expect(
      find.text('Satu Sistem POS & Dapur untuk\nSemua Bisnis F&B'),
      findsNothing,
    );
    expect(find.text('Daftar Bisnis'), findsOneWidget);
    expect(find.text('Masuk Akun'), findsOneWidget);
    expect(find.text('PIN Staf'), findsOneWidget);

    // 3. Isi Langkah 1: Identitas Perusahaan
    await tester.enterText(
      find.byKey(const ValueKey<String>('reg_outlet_name')),
      'Kopi Nusantara Bistro',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('reg_city')),
      'Bandung',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('reg_phone')),
      '081234567890',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('reg_address')),
      'Jl. Braga No. 12',
    );
    await tester.tap(find.byKey(const ValueKey<String>('reg_next_step_btn')));
    await tester.pumpAndSettle();

    // 4. Isi Langkah 2: Akun Owner & PIN 4 Digit
    expect(find.text('Akun Pemilik & Setup Outlet'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('reg_owner_name')),
      'Dimas Pratama',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('reg_pin')),
      '4321',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('reg_email')),
      'owner@kopinusantara.id',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('reg_password')),
      'password123',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('reg_confirm_password')),
      'password123',
    );

    final regSubmitBtn = find.byKey(const ValueKey<String>('reg_submit_btn'));
    await tester.ensureVisible(regSubmitBtn);
    await tester.pumpAndSettle();
    await tester.tap(regSubmitBtn);
    await tester.pumpAndSettle();

    // 5. Dialog sukses menampilkan Kode Toko Unik perusahaan baru
    expect(find.text('Bisnis Berhasil Terdaftar!'), findsOneWidget);
    expect(find.text('KN-7421'), findsOneWidget);
    await tester.tap(find.text('Mulai Kelola Outlet Sekarang →'));
    await tester.pumpAndSettle();

    // 6. Masuk ke Dashboard POS dengan nama outlet & kode toko perusahaan baru
    expect(find.text('Kopi Nusantara Bistro • KN-7421'), findsOneWidget);
    expect(find.text('Menu Belum Tersedia'), findsOneWidget);

    api.dispose();
  });

  testWidgets(
      'All 5 POS & Admin screens load real backend API data, backoffice settings, and PIN shift lock',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(1280, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final mockClient = MockClient((req) async {
      final path = req.url.path;
      if (path == '/api/menus') {
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'm-1',
              'name': 'Soto Ayam Lamongan',
              'category': 'Makanan Utama',
              'price': 25000,
              'prep_minutes': 7,
              'station_name': 'ST-01 Wok',
              'is_available': true,
            },
          ]),
          200,
        );
      }
      if (path == '/api/stations') {
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'id': 's-1',
              'code': 'ST-01',
              'name': 'Wok',
              'avg_prep_minutes': 7,
            },
          ]),
          200,
        );
      }
      if (path == '/api/tables') {
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'id': 't-1',
              'table_number': '01',
              'table_label': 'Meja 01',
              'table_token': 'tok-01',
              'capacity': 4,
              'is_occupied': false,
            },
          ]),
          200,
        );
      }
      if (path == '/api/orders') {
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'ord-pending-1',
              'order_number': 'QR-501',
              'customer_name': 'Rani',
              'table_label': 'Meja 01',
              'payment_method': 'CASHIER',
              'payment_status': 'UNPAID',
              'status': 'PENDING_PAYMENT',
              'total_amount': 25000,
              'items': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'oi-1',
                  'menuName': 'Soto Ayam Lamongan',
                  'quantity': 1,
                  'line_total': 25000,
                },
              ],
            },
          ]),
          200,
        );
      }
      if (path == '/api/orders/ord-pending-1/status') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final nextStatus = (body['status'] ?? 'QUEUED').toString();
        return http.Response(
          jsonEncode(<String, dynamic>{
            'id': 'ord-pending-1',
            'order_number': 'QR-501',
            'customer_name': 'Rani',
            'table_label': 'Meja 01',
            'payment_method': 'CASHIER',
            'payment_status':
                nextStatus == 'CANCELLED' ? 'CANCELLED' : 'PAID',
            'status': nextStatus,
            'total_amount': 25000,
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'oi-1',
                'menuName': 'Soto Ayam Lamongan',
                'quantity': 1,
                'line_total': 25000,
              },
            ],
          }),
          200,
        );
      }
      if (path == '/api/tenant/profile') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'id': 'tenant-1',
            'tenant_id': 'tenant-1',
            'store_code': 'WN-9910',
            'outlet_name': 'Warung Nusantara',
            'business_type': 'Restoran / Rumah Makan',
            'owner_name': 'Hendra',
            'phone': '0811223344',
            'city': 'Surabaya',
            'email': 'owner@warungnusantara.id',
            'address': 'Jl. Tunjungan No. 5',
          }),
          200,
        );
      }
      if (path == '/api/staff') {
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'u-1',
              'name': 'Hendra',
              'role': 'OWNER',
              'pin_code': '1234',
            },
          ]),
          200,
        );
      }
      return http.Response('[]', 200);
    });

    final api = PosApiService(
      baseUrl: 'http://localhost:3000',
      enableNetwork: true,
      httpClient: mockClient,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: PosPalette.buildDarkTheme(),
        home: PosShellScreen(
          apiService: api,
          session: const PosOutletSession(
            tenantId: 'tenant-1',
            storeCode: 'WN-9910',
            outletName: 'Warung Nusantara',
            email: 'owner@warungnusantara.id',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Warung Nusantara • WN-9910'), findsOneWidget);
    expect(find.text('Soto Ayam Lamongan'), findsOneWidget);

    // Cek Pembayaran QRIS Dinamis otomatis sesuai nominal total + SlideToConfirm
    await tester.tap(find.text('+ Tambah').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('QRIS Instan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proses Pembayaran & Kirim ke Dapur'));
    await tester.pumpAndSettle();
    expect(find.text('Pembayaran QRIS Dinamis'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('pos_dynamic_qris_box')),
      findsOneWidget,
    );
    expect(find.text('Geser Konfirmasi QRIS Lunas'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();

    // Cek verifikasi QR (menggunakan Slide ke Kanan, bukan tombol biasa)
    await tester
        .tap(find.byKey(const ValueKey<String>('pos_nav_qrVerification')));
    await tester.pumpAndSettle();
    expect(find.text('1 Menunggu Konfirmasi'), findsOneWidget);
    expect(find.text('0 Sedang Diproses'), findsOneWidget);
    expect(find.text('Geser Konfirmasi Lunas'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey<String>('verify_order_ord-pending-1')),
      const Offset(340, 0),
    );
    await tester.pumpAndSettle();
    // Setelah lunas -> masuk Pesanan Aktif (Sedang Diproses), BELUM langsung masuk Laporan Penjualan!
    expect(find.text('0 Menunggu Konfirmasi'), findsOneWidget);
    expect(find.text('1 Sedang Diproses'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('active_order_card_ord-pending-1')),
      findsOneWidget,
    );

    // Cek Laporan Penjualan saat pesanan masih diproses -> belum terhitung selesai (0 Pesanan)
    await tester.tap(find.byKey(const ValueKey<String>('pos_nav_dailyReport')));
    await tester.pumpAndSettle();
    expect(find.text('0 Pesanan'), findsOneWidget);
    expect(find.text('1 masih diproses →'), findsOneWidget);

    // Kembali ke Pesanan Aktif & tandai selesai -> baru resmi masuk Laporan Penjualan Harian
    await tester.tap(find.text('1 masih diproses →'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('complete_active_order_ord-pending-1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('0 Sedang Diproses'), findsOneWidget);

    // Cek Manajemen Meja & QR (QR Code asli yang bisa discan)
    await tester.tap(find.byKey(const ValueKey<String>('pos_nav_tableAndQr')));
    await tester.pumpAndSettle();
    expect(find.text('/order/WN-9910/tok-01'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);

    // Cek Laporan Penjualan Harian (Total QRIS & Tunai dalam Rupiah tanpa persen, Back/Next hari, Detail & Batal)
    await tester.tap(find.byKey(const ValueKey<String>('pos_nav_dailyReport')));
    await tester.pumpAndSettle();
    expect(find.text('1 Pesanan'), findsOneWidget);
    expect(find.text('Total Pembayaran QRIS'), findsOneWidget);
    expect(find.text('Total Pembayaran Tunai'), findsOneWidget);
    expect(find.textContaining('% QRIS'), findsNothing);
    expect(find.text('#QR-501'), findsOneWidget);

    // Navigasi Back ke kemarin & Next kembali ke hari ini
    await tester.tap(find.byKey(const ValueKey<String>('report_prev_day_btn')));
    await tester.pumpAndSettle();
    final prevDateLabel = tester
        .widget<Text>(find.byKey(const ValueKey<String>('report_date_label')))
        .data;
    expect(prevDateLabel, startsWith('Kemarin •'));
    expect(find.text('0 Pesanan'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('report_next_day_btn')));
    await tester.pumpAndSettle();
    final todayDateLabel = tester
        .widget<Text>(find.byKey(const ValueKey<String>('report_date_label')))
        .data;
    expect(todayDateLabel, startsWith('Hari Ini •'));
    expect(find.text('1 Pesanan'), findsOneWidget);

    // Klik transaksi untuk melihat detail pesanan & batalkan transaksi
    await tester.tap(
      find.byKey(const ValueKey<String>('report_order_row_ord-pending-1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Detail Transaksi #QR-501'), findsOneWidget);
    expect(find.text('1x Soto Ayam Lamongan'), findsWidgets);
    await tester
        .tap(find.byKey(const ValueKey<String>('pos_cancel_order_btn')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('pos_confirm_cancel_order_btn')),
    );
    await tester.pumpAndSettle();
    expect(find.text('DIBATALKAN'), findsOneWidget);
    expect(find.text('0 Pesanan'), findsOneWidget);

    // Cek Pengaturan Backoffice Bisnis (ikon Gear): hanya Profil Bisnis & Stasiun KDS, tanpa Server & Akun
    expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Pengaturan Bisnis & Backoffice Outlet'), findsOneWidget);
    expect(find.text('WN-9910'), findsOneWidget);
    expect(find.text('Rekening Toko & Koneksi QRIS Otomatis'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('settings_qris_static')),
      findsOneWidget,
    );
    expect(find.text('Server & Akun'), findsNothing);
    expect(find.text('Staf & PIN'), findsNothing);
    expect(find.text('Kunci Shift (Layar PIN)'), findsNothing);

    // Simulasi close & buka ulang aplikasi saat perusahaan sudah tertaut -> langsung minta PIN 4 digit
    SharedPreferences.setMockInitialValues(<String, Object>{
      'pos_tenant_id': 'tenant-1',
      'pos_store_code': 'WN-9910',
      'pos_outlet_name': 'Warung Nusantara',
    });
    await tester.pumpWidget(
      PosAdminApp(
        splashDuration: const Duration(milliseconds: 200),
        apiService: api,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(
      find.text('Masukkan 4 Digit PIN Staf untuk Masuk POS'),
      findsOneWidget,
    );
    expect(find.text('Kode Toko: WN-9910'), findsOneWidget);

    api.dispose();
  });
}
