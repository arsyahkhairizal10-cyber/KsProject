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

    await tester.pumpWidget(const KdsKitchenApp());
    await _pumpTransition(tester);

    // 1. Aktivasi outlet awal dengan input murni pengguna
    expect(find.text('Aktivasi Perangkat KDS'), findsOneWidget);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'dapur@bistroku.id');
    await tester.enterText(fields.at(1), '4829');
    await tester.tap(find.text('Hubungkan & Simpan Perangkat'));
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

    // 6. Kunci Layar (Ganti Shift PIN) -> masuk kembali dengan PIN 4829
    await tester.tap(find.byKey(const ValueKey<String>('open_sidebar_button')));
    await _pumpTransition(tester);
    await tester.tap(find.text('Kunci Layar (Ganti Shift PIN)'));
    await _pumpTransition(tester);

    expect(find.text('Masukkan PIN 4 Digit Koki'), findsOneWidget);
    for (final digit in <String>['4', '8', '2', '9']) {
      await tester.tap(find.text(digit));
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

    expect(find.text('Aktivasi Perangkat KDS'), findsOneWidget);
    expect(prefs.getString(KdsDeviceBindingKeys.storeCode), isNull);
    expect(prefs.getString(ApiConfig.prefToken), isNull);
    expect(prefs.getString(ApiConfig.prefTenantId), isNull);
  });

  testWidgets('Buat Akun Outlet Baru registers cafe and shows in Sidebar',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const KdsKitchenApp());
    await _pumpTransition(tester);

    await tester.tap(find.text('Buat Akun Outlet Baru'));
    await _pumpTransition(tester);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Warung Nusantara');
    await tester.enterText(fields.at(1), 'warung@kitchensynch.id');
    await tester.enterText(fields.at(2), 'Jl. Braga No. 15, Bandung');
    await tester.enterText(fields.at(3), '5678');

    await tester.tap(find.text('Daftarkan & Masuk ke KDS'));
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

    final socketService = KdsSocketService(enableRealtime: false);
    addTearDown(socketService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: KdsBoardScreen(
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

    final socketService = KdsSocketService(enableRealtime: false);
    addTearDown(socketService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: KdsBoardScreen(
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

    // 2. Event order:new lalu order:status_updated (COMPLETED)
    socketService.handleIncomingOrderNew(
      const KitchenTicket(
        id: 'LIVE-202',
        orderCode: '#LIVE-202',
        targetTitle: 'Meja 12 • Dine-In',
        stationCode: 'K2',
        stationName: 'Minuman',
        elapsedSeconds: 5,
        status: KitchenTicketStatus.waiting,
        items: <KitchenTicketItem>[
          KitchenTicketItem(
            id: 'item-202',
            name: 'Kopi Susu',
            quantity: 2,
            status: KitchenTicketStatus.waiting,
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
        stationCode: 'K2',
        stationName: 'Minuman',
        elapsedSeconds: 120,
        status: KitchenTicketStatus.completed,
        items: <KitchenTicketItem>[
          KitchenTicketItem(
            id: 'item-202',
            name: 'Kopi Susu',
            quantity: 2,
            status: KitchenTicketStatus.completed,
            isCompleted: true,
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
}
