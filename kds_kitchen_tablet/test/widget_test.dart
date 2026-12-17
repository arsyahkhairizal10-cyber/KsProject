import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kds_kitchen_tablet/core/config/api_config.dart';
import 'package:kds_kitchen_tablet/data/services/kds_api_service.dart';
import 'package:kds_kitchen_tablet/data/services/kds_socket_service.dart';
import 'package:kds_kitchen_tablet/main.dart';
import 'package:kds_kitchen_tablet/models/kds_models.dart';
import 'package:kds_kitchen_tablet/screens/kds_board_screen.dart';
import 'package:kds_kitchen_tablet/screens/kds_login_screen.dart';
import 'package:kds_kitchen_tablet/screens/stock_management_screen.dart';
import 'package:kds_kitchen_tablet/services/kds_sound_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  setUp(() {
    kdsThemeController.value = ThemeMode.dark;
  });

  testWidgets(
      'Clean production empty states, Left Sidebar, Stock page, History drawer, Profile, Lock Shift, and Logout',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    tester.view.physicalSize = const Size(1366, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final offlineApi = KdsApiService(enableNetwork: false);
    final offlineSocket = KdsSocketService(enableRealtime: false);
    addTearDown(offlineApi.dispose);
    addTearDown(offlineSocket.dispose);

    await tester.pumpWidget(
      KdsKitchenApp(
        splashDuration: const Duration(milliseconds: 200),
        apiService: offlineApi,
        socketService: offlineSocket,
      ),
    );

    // 0. Splash Screen menampilkan logo resmi dan judul platform
    expect(find.byKey(const ValueKey<String>('kds_splash_logo')), findsOneWidget);
    expect(find.text('KITCHEN SYNCH'), findsOneWidget);
    expect(find.text('Cloud Kitchen Display System (KDS)'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 300));
    await _pumpTransition(tester);

    // 1. Pindah ke tab Pairing KDS & aktivasi outlet awal (pastikan layar full-screen tanpa panel kiri)
    expect(find.text('Registrasi Perusahaan Baru'), findsOneWidget);
    expect(
      find.text('Layar Dapur Real-Time untuk\nSemua Outlet Restoran & Kafe'),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey<String>('kds_tab_pairing')));
    await _pumpTransition(tester);

    expect(find.text('Pairing Perangkat KDS (Kode Toko & PIN)'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('kds_pair_store')),
      'dapur@bistroku.id',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('kds_pair_pin')),
      '4829',
    );
    await tester.tap(find.byKey(const ValueKey<String>('kds_pair_submit_btn')));
    await _pumpTransition(tester);

    // 2. Papan KDS dimulai kosong (0 pesanan) dengan Empty State bersih & hitungan 0
    expect(find.text('Belum Ada Pesanan Masuk'), findsOneWidget);
    expect(
      find.text('Menunggu pesanan baru dari POS atau QR Client'),
      findsOneWidget,
    );
    expect(find.text('0 Antrean'), findsOneWidget);
    expect(find.text('~0 mnt'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Semua Stasiun'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('open_sidebar_button')),
        findsOneWidget);

    // Verifikasi token, tenant_id, dan store_code tersimpan di SharedPreferences
    final prefsAfterLogin = await SharedPreferences.getInstance();
    expect(prefsAfterLogin.getString(ApiConfig.prefToken), isNotEmpty);
    expect(prefsAfterLogin.getString(ApiConfig.prefTenantId), isNotEmpty);
    expect(prefsAfterLogin.getString(ApiConfig.prefStoreCode), isNotEmpty);

    // 3. Buka Sidebar Kiri -> verifikasi logo, nama outlet dari input, dan 4 menu utama
    await tester.tap(find.byKey(const ValueKey<String>('open_sidebar_button')));
    await _pumpTransition(tester);

    expect(find.byKey(const ValueKey<String>('sidebar_brand_logo')),
        findsOneWidget);
    expect(find.text('KITCHEN SYNCH'), findsOneWidget);
    expect(find.text('KDS Dapur'), findsOneWidget);
    expect(find.text('Dapur'), findsOneWidget);
    expect(find.text('Papan Antrean KDS'), findsOneWidget);
    expect(find.text('Kendali Stok Menu'), findsOneWidget);
    expect(find.text('Riwayat Pesanan Selesai'), findsOneWidget);
    expect(find.text('Profil Usaha'), findsOneWidget);

    // Toggle Notifikasi Suara & Mode Tampilan
    await tester
        .tap(find.byKey(const ValueKey<String>('sidebar_sound_switch')));
    await tester.pump();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(KdsSoundService.soundEnabledPrefKey), isFalse);

    await tester
        .tap(find.byKey(const ValueKey<String>('sidebar_theme_switch')));
    await _pumpTransition(tester);
    expect(kdsThemeController.value, ThemeMode.light);

    // 4. Buka halaman penuh Kendali Stok Menu -> Empty State bersih saat belum ada data menu
    await tester.tap(find.text('Kendali Stok Menu'));
    await _pumpTransition(tester);

    expect(find.text('Kendali Stok Menu'), findsOneWidget);
    expect(find.text('Belum Ada Data Menu'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await _pumpTransition(tester);

    // 5. Buka Riwayat Pesanan Selesai -> Empty State bersih saat kosong
    await tester.tap(find.byKey(const ValueKey<String>('open_sidebar_button')));
    await _pumpTransition(tester);
    await tester.tap(find.text('Riwayat Pesanan Selesai'));
    await _pumpTransition(tester);
    expect(find.text('Belum Ada Riwayat Pesanan Selesai'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await _pumpTransition(tester);

    // 6. Pastikan tombol Kunci Layar sudah dihapus dari Sidebar Kiri
    await tester.tap(find.byKey(const ValueKey<String>('open_sidebar_button')));
    await _pumpTransition(tester);
    expect(find.text('Kunci Layar (Ganti Shift PIN)'), findsNothing);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await _pumpTransition(tester);

    // Simulasi tutup & buka ulang aplikasi KDS -> langsung tampil layar PIN 4 digit
    await tester.pumpWidget(
      KdsKitchenApp(
        key: const ValueKey<String>('reopened_kds_app'),
        splashDuration: const Duration(milliseconds: 200),
        apiService: offlineApi,
        socketService: offlineSocket,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await _pumpTransition(tester);

    expect(
      find.text('Masukkan PIN 4 Digit Koki untuk Masuk KDS'),
      findsOneWidget,
    );
    for (final digit in <String>['4', '8', '2', '9']) {
      await tester.tap(find.byKey(ValueKey<String>('kds_pin_key_$digit')));
      await tester.pump();
    }
    await _pumpTransition(tester);

    // 7. Buka halaman penuh Profil Usaha -> Logout Akun Outlet
    await tester.tap(find.byKey(const ValueKey<String>('open_sidebar_button')));
    await _pumpTransition(tester);
    await tester.tap(find.text('Profil Usaha'));
    await _pumpTransition(tester);

    expect(find.text('Profil Usaha'), findsOneWidget);
    expect(find.text('dapur@bistroku.id'), findsOneWidget);

    await tester.tap(find.text('Keluar Akun Outlet (Logout)'));
    await _pumpTransition(tester);
    await tester.tap(find.text('Ya, Keluar Outlet'));
    await _pumpTransition(tester);

    expect(find.text('Registrasi Perusahaan Baru'), findsOneWidget);
    expect(prefs.getString(KdsDeviceBindingKeys.storeCode), isNull);
    expect(prefs.getString(ApiConfig.prefToken), isNull);
    expect(prefs.getString(ApiConfig.prefTenantId), isNull);
  });

  testWidgets(
      'Multi-Tenant SaaS Registration creates new company and shows Store Code & Sidebar',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    tester.view.physicalSize = const Size(1280, 884);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final mockClient = MockClient((req) async {
      if (req.url.path.endsWith('/auth/register')) {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'tenant_id': 'tenant-warung-01',
            'token': 'jwt-warung',
            'outlet': <String, dynamic>{
              'id': 'tenant-warung-01',
              'store_code': 'WN-5512',
              'outlet_name': body['outlet_name'],
              'email': body['email'],
              'address': body['address'],
            },
            'stations': const <Map<String, dynamic>>[],
          }),
          201,
        );
      }
      return http.Response('[]', 200);
    });

    final mockApi = KdsApiService(
      baseUrl: 'http://localhost:3000/api',
      enableNetwork: true,
      httpClient: mockClient,
    );
    final offlineSocket = KdsSocketService(enableRealtime: false);
    addTearDown(mockApi.dispose);
    addTearDown(offlineSocket.dispose);

    await tester.pumpWidget(
      KdsKitchenApp(
        splashDuration: const Duration(milliseconds: 200),
        apiService: mockApi,
        socketService: offlineSocket,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await _pumpTransition(tester);

    // Langkah 1
    await tester.enterText(
      find.byKey(const ValueKey<String>('kds_reg_outlet_name')),
      'Warung Nusantara',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('kds_reg_city')),
      'Bandung',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('kds_reg_phone')),
      '081234567890',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('kds_reg_address')),
      'Jl. Braga No. 15, Bandung',
    );
    await tester.tap(find.byKey(const ValueKey<String>('kds_reg_next_btn')));
    await _pumpTransition(tester);

    // Langkah 2
    await tester.enterText(
      find.byKey(const ValueKey<String>('kds_reg_owner_name')),
      'Budi Owner',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('kds_reg_pin')),
      '5678',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('kds_reg_email')),
      'warung@kitchensynch.id',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('kds_reg_password')),
      'password123',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('kds_reg_confirm')),
      'password123',
    );

    final submitBtn = find.byKey(const ValueKey<String>('kds_reg_submit_btn'));
    await tester.ensureVisible(submitBtn);
    await tester.pump();
    await tester.tap(submitBtn);
    await _pumpTransition(tester);

    expect(find.text('Bisnis Berhasil Terdaftar!'), findsOneWidget);
    expect(find.text('WN-5512'), findsOneWidget);
    await tester.tap(find.text('Buka Papan Antrean KDS →'));
    await _pumpTransition(tester);

    await tester.tap(find.byKey(const ValueKey<String>('open_sidebar_button')));
    await _pumpTransition(tester);
    expect(find.text('Warung Nusantara'), findsOneWidget);
  });

  testWidgets(
      'Real-time order intake, item-level check-off, and ticket completion workflow',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    tester.view.physicalSize = const Size(1366, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final apiService = KdsApiService(enableNetwork: false);
    final socketService = KdsSocketService(enableRealtime: false);
    addTearDown(apiService.dispose);
    addTearDown(socketService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: KdsBoardScreen(
          apiService: apiService,
          socketService: socketService,
          tenantId: 'tenant-live-1',
        ),
      ),
    );
    await _pumpTransition(tester);

    // Awalnya kosong (0 antrean)
    expect(find.text('Belum Ada Pesanan Masuk'), findsOneWidget);
    expect(find.text('0 Antrean'), findsOneWidget);

    // Pesanan masuk via WebSocket
    socketService.handleIncomingOrderNew(
      const KitchenTicket(
        id: 'LIVE-101',
        orderCode: '#LIVE-101',
        targetTitle: 'Meja 03 • Dine-In',
        stationCode: 'K1',
        stationName: 'Dapur Utama',
        elapsedSeconds: 10,
        status: KitchenTicketStatus.waiting,
        items: <KitchenTicketItem>[
          KitchenTicketItem(
            id: 'item-1',
            name: 'Soto Betawi',
            quantity: 1,
            status: KitchenTicketStatus.waiting,
          ),
          KitchenTicketItem(
            id: 'item-2',
            name: 'Teh Tawar Hangat',
            quantity: 1,
            status: KitchenTicketStatus.waiting,
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('#LIVE-101'), findsOneWidget);
    expect(find.text('1 Antrean'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('ticket_item_item-1')));
    await tester.pump();

    final secondItem = find.byKey(const ValueKey<String>('ticket_item_item-2'));
    await tester.ensureVisible(secondItem);
    await tester.tap(secondItem);
    await tester.pump();
    expect(find.text('SELESAI (Semua Siap)'), findsOneWidget);

    await tester.tap(find.text('SELESAI (Semua Siap)'));
    await _pumpTransition(tester);

    expect(find.text('#LIVE-101'), findsNothing);
    expect(find.text('Belum Ada Pesanan Masuk'), findsOneWidget);
    expect(find.text('0 Antrean'), findsOneWidget);
  });

  testWidgets(
      'KdsSocketService updates navbar status, order status, and live StockManagementScreen',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    tester.view.physicalSize = const Size(1366, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final apiService = KdsApiService(enableNetwork: false);
    final socketService = KdsSocketService(enableRealtime: false);
    addTearDown(apiService.dispose);
    addTearDown(socketService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: KdsBoardScreen(
          apiService: apiService,
          socketService: socketService,
          tenantId: 'tenant-live-1',
        ),
      ),
    );
    await _pumpTransition(tester);

    // 1. Indikator koneksi navbar berubah dari Offline -> Online via onConnectionChanged
    expect(find.text('Offline'), findsOneWidget);
    socketService.setConnectionStatus(true);
    await tester.pump();
    await tester.pump();
    expect(find.text('Online'), findsOneWidget);

    // 2. Event order:new lalu order:status_updated (COMPLETED) untuk pesanan makanan dapur
    socketService.handleIncomingOrderNew(
      const KitchenTicket(
        id: 'LIVE-202',
        orderCode: '#LIVE-202',
        targetTitle: 'Meja 12 • Dine-In',
        stationCode: 'ST-02',
        stationName: 'Panggangan',
        elapsedSeconds: 5,
        status: KitchenTicketStatus.waiting,
        items: <KitchenTicketItem>[
          KitchenTicketItem(
            id: 'item-202',
            name: 'Sate Maranggi',
            quantity: 2,
            status: KitchenTicketStatus.waiting,
            category: 'Makanan Utama',
            stationCode: 'ST-02',
            stationName: 'Panggangan',
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('#LIVE-202'), findsOneWidget);

    socketService.handleIncomingOrderStatusUpdated(
      const KitchenTicket(
        id: 'LIVE-202',
        orderCode: '#LIVE-202',
        targetTitle: 'Meja 12 • Dine-In',
        stationCode: 'ST-02',
        stationName: 'Panggangan',
        elapsedSeconds: 120,
        status: KitchenTicketStatus.completed,
        items: <KitchenTicketItem>[
          KitchenTicketItem(
            id: 'item-202',
            name: 'Sate Maranggi',
            quantity: 2,
            status: KitchenTicketStatus.completed,
            isCompleted: true,
            category: 'Makanan Utama',
            stationCode: 'ST-02',
            stationName: 'Panggangan',
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('#LIVE-202'), findsNothing);

    // 3. Event menu:stock_changed memperbarui StockManagementScreen secara real-time
    await tester.pumpWidget(
      MaterialApp(
        home: StockManagementScreen(
          initialStocks: const <KitchenMenuStock>[
            KitchenMenuStock(
              menuId: 'MENU-1',
              menuName: 'Kopi Susu',
              stationName: 'Minuman',
              isAvailable: true,
            ),
          ],
          onToggleAvailability: (_, __) async {},
          stockChangeStream: socketService.onMenuStockChanged,
        ),
      ),
    );
    await _pumpTransition(tester);

    final switchBefore = tester.widget<Switch>(
      find.byKey(const ValueKey<String>('stock_switch_MENU-1')),
    );
    expect(switchBefore.value, isTrue);

    socketService.handleIncomingMenuStockChanged('MENU-1', false);
    await tester.pump();
    await tester.pump();

    final switchAfter = tester.widget<Switch>(
      find.byKey(const ValueKey<String>('stock_switch_MENU-1')),
    );
    expect(switchAfter.value, isFalse);
  });

  test('Multi-tenant headers, room naming, and empty/null API response safety',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await ApiConfig.saveAuthSession(
      token: 'jwt-abc',
      tenantId: 't-77',
      storeCode: 'STR-77',
    );

    final headers = ApiConfig.authHeaders();
    expect(headers['Authorization'], 'Bearer jwt-abc');
    expect(headers['X-Tenant-ID'], 't-77');
    expect(headers['X-Store-Code'], 'STR-77');
    expect(ApiConfig.kdsRoomName('t-77'), 'tenant_t-77_kds');

    final emptyClient = MockClient((http.Request request) async {
      expect(request.headers['X-Tenant-ID'], 't-77');
      expect(request.headers['X-Store-Code'], 'STR-77');
      if (request.url.path.endsWith('/kds/orders')) {
        return http.Response('[]', 200);
      }
      if (request.url.path.endsWith('/kds/stations')) {
        return http.Response('{"data": null}', 200);
      }
      if (request.url.path.endsWith('/menus')) {
        return http.Response('{"data": []}', 200);
      }
      return http.Response('{}', 200);
    });

    final api = KdsApiService(
      baseUrl: 'http://localhost:3000/api',
      enableNetwork: true,
      httpClient: emptyClient,
    );
    addTearDown(api.dispose);

    final orders = await api.fetchActiveOrders('t-77', storeCode: 'STR-77');
    final stations = await api.fetchStations('t-77', storeCode: 'STR-77');
    final menus = await api.fetchMenus('t-77', storeCode: 'STR-77');

    expect(orders, isEmpty);
    expect(stations.length, 1);
    expect(stations.first.code, 'ALL');
    expect(menus, isEmpty);

    // Pastikan KitchenTicket.fromJson aman saat items == null atau bukan List
    final safeTicket = KitchenTicket.fromJson(<String, dynamic>{
      'id': 'ord-empty',
      'orderCode': 'ORD-EMPTY',
      'items': null,
    });
    expect(safeTicket.items, isEmpty);
  });

  testWidgets(
      'Rekap Masak Aktif (All-Day Summary) aggregates active portions and updates on check-off and completion',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    tester.view.physicalSize = const Size(1366, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final apiService = KdsApiService(enableNetwork: false);
    final socketService = KdsSocketService(enableRealtime: false);
    addTearDown(apiService.dispose);
    addTearDown(socketService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: KdsBoardScreen(
          apiService: apiService,
          socketService: socketService,
          tenantId: 'tenant-rekap-1',
        ),
      ),
    );
    await _pumpTransition(tester);

    // Tambah 2 tiket aktif via Socket.IO
    socketService.handleIncomingOrderNew(
      const KitchenTicket(
        id: 'RKP-1',
        orderCode: '#RKP-1',
        targetTitle: 'Meja 01 • Dine-In',
        stationCode: 'ST-01',
        stationName: 'Wok',
        elapsedSeconds: 20,
        status: KitchenTicketStatus.waiting,
        items: <KitchenTicketItem>[
          KitchenTicketItem(
            id: 'rkp-i1',
            name: 'Nasi Goreng Spesial',
            quantity: 2,
            status: KitchenTicketStatus.waiting,
          ),
          KitchenTicketItem(
            id: 'rkp-i2',
            name: 'Es Kopi Susu Aren',
            quantity: 1,
            status: KitchenTicketStatus.waiting,
          ),
        ],
      ),
    );
    socketService.handleIncomingOrderNew(
      const KitchenTicket(
        id: 'RKP-2',
        orderCode: '#RKP-2',
        targetTitle: 'Meja 02 • Dine-In',
        stationCode: 'ST-01',
        stationName: 'Wok',
        elapsedSeconds: 15,
        status: KitchenTicketStatus.cooking,
        items: <KitchenTicketItem>[
          KitchenTicketItem(
            id: 'rkp-i3',
            name: 'Nasi Goreng Spesial',
            quantity: 3,
            status: KitchenTicketStatus.cooking,
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();

    // Total porsi aktif = 2 + 1 + 3 = 6
    expect(find.text('Rekap Masak (6)'), findsOneWidget);

    // Buka panel Rekap Masak Aktif
    await tester.tap(
      find.byKey(const ValueKey<String>('toggle_all_day_summary_button')),
    );
    await _pumpTransition(tester);

    expect(
      find.byKey(const ValueKey<String>('all_day_summary_panel')),
      findsOneWidget,
    );
    expect(find.text('Rekap Masak Aktif'), findsOneWidget);
    expect(find.text('6 porsi belum selesai'), findsOneWidget);
    expect(find.text('5x'), findsOneWidget);

    // Centang 1 item (2x Nasi Goreng Spesial pada RKP-1) -> sisa 3x Nasi Goreng Spesial (total 4 porsi)
    await tester.tap(find.byKey(const ValueKey<String>('ticket_item_rkp-i1')));
    await tester.pump();
    expect(find.text('4 porsi belum selesai'), findsOneWidget);
    expect(find.text('5x'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('all_day_summary_panel')),
        matching: find.text('3x'),
      ),
      findsOneWidget,
    );

    // Selesaikan tiket RKP-2 -> sisa 1 porsi (Es Kopi Susu Aren)
    final completeBtn = find.descendant(
      of: find.byKey(const ValueKey<String>('#RKP-2')),
      matching: find.text('SELESAI'),
    );
    await tester.ensureVisible(completeBtn);
    await tester.tap(completeBtn);
    await _pumpTransition(tester);
    expect(find.text('1 porsi belum selesai'), findsOneWidget);
  });

  testWidgets(
      'KDS Dapur ignores drink/bar orders, strips drinks from mixed orders, and removes cancelled orders',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(1366, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final apiService = KdsApiService(enableNetwork: false);
    final socketService = KdsSocketService(enableRealtime: false);
    addTearDown(apiService.dispose);
    addTearDown(socketService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: KdsBoardScreen(
          apiService: apiService,
          socketService: socketService,
          tenantId: 'tenant-food-only',
        ),
      ),
    );
    await _pumpTransition(tester);

    // 1. Pesanan khusus minuman / stasiun bar -> HARUS diabaikan oleh KDS Dapur
    socketService.handleIncomingOrderNew(
      const KitchenTicket(
        id: 'ORD-DRINK-ONLY',
        orderCode: '#ORD-DRINK-ONLY',
        targetTitle: 'Meja 03 • Dine-In',
        stationCode: 'ST-03',
        stationName: 'Bar & Minuman',
        elapsedSeconds: 5,
        status: KitchenTicketStatus.waiting,
        items: <KitchenTicketItem>[
          KitchenTicketItem(
            id: 'dr-1',
            name: 'Es Kopi Susu Aren',
            quantity: 2,
            category: 'Minuman',
            stationCode: 'ST-03',
            stationName: 'Bar & Minuman',
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('#ORD-DRINK-ONLY'), findsNothing);
    expect(find.text('Belum Ada Pesanan Masuk'), findsOneWidget);

    // 2. Pesanan campuran Makanan + Minuman -> hanya item makanan yang muncul di KDS
    socketService.handleIncomingOrderNew(
      const KitchenTicket(
        id: 'ORD-MIXED',
        orderCode: '#ORD-MIXED',
        targetTitle: 'Meja 05 • Dine-In',
        stationCode: 'ST-01',
        stationName: 'Wok',
        elapsedSeconds: 10,
        status: KitchenTicketStatus.waiting,
        items: <KitchenTicketItem>[
          KitchenTicketItem(
            id: 'mx-food',
            name: 'Iga Bakar Madu',
            quantity: 1,
            category: 'Makanan Utama',
            stationCode: 'ST-02',
            stationName: 'Panggangan',
          ),
          KitchenTicketItem(
            id: 'mx-drink',
            name: 'Es Teh Manis',
            quantity: 2,
            category: 'Minuman',
            stationCode: 'ST-03',
            stationName: 'Bar',
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('#ORD-MIXED'), findsOneWidget);
    expect(find.text('Iga Bakar Madu'), findsOneWidget);
    expect(find.text('Es Teh Manis'), findsNothing);

    // 3. Jika kasir membatalkan pesanan (CANCELLED), tiket langsung hilang dari papan KDS
    socketService.handleIncomingOrderStatusUpdated(
      const KitchenTicket(
        id: 'ORD-MIXED',
        orderCode: '#ORD-MIXED',
        targetTitle: 'Meja 05 • Dine-In',
        stationCode: 'ST-01',
        stationName: 'Wok',
        elapsedSeconds: 15,
        status: KitchenTicketStatus.cancelled,
        items: <KitchenTicketItem>[],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('#ORD-MIXED'), findsNothing);
    expect(find.text('Belum Ada Pesanan Masuk'), findsOneWidget);
  });
}
