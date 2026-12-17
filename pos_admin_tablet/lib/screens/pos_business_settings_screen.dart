import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/pos_models.dart';
import '../services/pos_api_service.dart';
import '../services/pos_session_store.dart';
import '../theme/pos_theme.dart';
import '../utils/qris_generator.dart';
import '../widgets/pos_qr_box.dart';

/// Halaman Pengaturan Perusahaan & Backoffice Outlet:
/// 1. Profil Bisnis & Kode Toko (Pairing KDS + Keluar Akun)
/// 2. Manajemen Stasiun Dapur (KDS)
class PosBusinessSettingsScreen extends StatefulWidget {
  const PosBusinessSettingsScreen({
    super.key,
    required this.api,
    required this.session,
    required this.stations,
    required this.onSessionUpdated,
    required this.onStationsUpdated,
    required this.onRequestCompanyLogout,
  });

  final PosApiService api;
  final PosOutletSession session;
  final List<PosStation> stations;
  final ValueChanged<PosOutletSession> onSessionUpdated;
  final ValueChanged<List<PosStation>> onStationsUpdated;
  final VoidCallback onRequestCompanyLogout;

  @override
  State<PosBusinessSettingsScreen> createState() =>
      _PosBusinessSettingsScreenState();
}

class _PosBusinessSettingsScreenState extends State<PosBusinessSettingsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;

  late PosOutletSession _session;
  late List<PosStation> _stations;
  bool _savingProfile = false;

  late final TextEditingController _outletNameCtrl;
  late final TextEditingController _ownerNameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _bankNameCtrl;
  late final TextEditingController _bankAccountCtrl;
  late final TextEditingController _bankHolderCtrl;
  late final TextEditingController _qrisMerchantCtrl;
  late final TextEditingController _qrisStaticCtrl;
  late String _businessType;

  static const List<String> _businessTypes = <String>[
    'Kafe & Coffee Shop',
    'Restoran / Rumah Makan',
    'Fast Food / QSR',
    'Bakery & Pastry',
    'Cloud Kitchen',
    'Food Court / Kedai',
    'Restoran',
  ];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _session = widget.session;
    _stations = List<PosStation>.from(widget.stations);

    _outletNameCtrl = TextEditingController(text: _session.outletName);
    _ownerNameCtrl = TextEditingController(text: _session.ownerName);
    _phoneCtrl = TextEditingController(text: _session.phone);
    _cityCtrl = TextEditingController(text: _session.city);
    _addressCtrl = TextEditingController(text: _session.address);
    _bankNameCtrl = TextEditingController(text: _session.bankName);
    _bankAccountCtrl = TextEditingController(text: _session.bankAccountNumber);
    _bankHolderCtrl = TextEditingController(text: _session.bankAccountHolder);
    _qrisMerchantCtrl = TextEditingController(text: _session.qrisMerchantId);
    _qrisStaticCtrl = TextEditingController(text: _session.qrisStaticPayload);
    _businessType = _businessTypes.contains(_session.businessType)
        ? _session.businessType
        : _businessTypes.first;

    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      widget.api.fetchTenantProfile(_session.tenantId, _session.storeCode),
      widget.api.fetchStations(_session.tenantId, _session.storeCode),
    ]);
    if (!mounted) return;
    final remoteProfile = results[0] as PosOutletSession?;
    final remoteStations = results[1] as List<PosStation>;

    setState(() {
      if (remoteProfile != null) {
        _session = _session.copyWith(
          outletName: remoteProfile.outletName,
          businessType: remoteProfile.businessType,
          ownerName: remoteProfile.ownerName,
          phone: remoteProfile.phone,
          city: remoteProfile.city,
          email: remoteProfile.email,
          address: remoteProfile.address,
          bankName: remoteProfile.bankName,
          bankAccountNumber: remoteProfile.bankAccountNumber,
          bankAccountHolder: remoteProfile.bankAccountHolder,
          qrisMerchantId: remoteProfile.qrisMerchantId,
          qrisStaticPayload: remoteProfile.qrisStaticPayload,
        );
        _outletNameCtrl.text = _session.outletName;
        _ownerNameCtrl.text = _session.ownerName;
        _phoneCtrl.text = _session.phone;
        _cityCtrl.text = _session.city;
        _addressCtrl.text = _session.address;
        _bankNameCtrl.text = _session.bankName;
        _bankAccountCtrl.text = _session.bankAccountNumber;
        _bankHolderCtrl.text = _session.bankAccountHolder;
        _qrisMerchantCtrl.text = _session.qrisMerchantId;
        _qrisStaticCtrl.text = _session.qrisStaticPayload;
        if (_businessTypes.contains(_session.businessType)) {
          _businessType = _session.businessType;
        }
      }
      if (remoteStations.isNotEmpty) {
        _stations = remoteStations;
      }
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _outletNameCtrl.dispose();
    _ownerNameCtrl.dispose();
    _phoneCtrl.dispose();
    _cityCtrl.dispose();
    _addressCtrl.dispose();
    _bankNameCtrl.dispose();
    _bankAccountCtrl.dispose();
    _bankHolderCtrl.dispose();
    _qrisMerchantCtrl.dispose();
    _qrisStaticCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: PosPalette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: PosPalette.orange),
          ),
          content: Text(
            msg,
            style: const TextStyle(
              color: PosPalette.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
  }

  Future<void> _openDynamicQrisPreview(
    String rawStatic,
    QrisInspectionResult info,
  ) async {
    final testDynamic = QrisPayloadGenerator.convertStaticToDynamic(
      rawStatic,
      10000,
    );
    if (testDynamic == null) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PosPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: PosPalette.border),
        ),
        title: const Text(
          'Uji Scan QRIS Dinamis (Rp 10.000)',
          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                info.merchantName.isEmpty ? _session.outletName : info.merchantName,
                style: const TextStyle(
                  color: PosPalette.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              PosQrBox(payload: testDynamic, size: 220),
              const SizedBox(height: 12),
              const Text(
                'Scan dengan BCA Mobile, BRImo, Livin\', GoPay, DANA, OVO, atau ShopeePay — nominal Rp 10.000 akan langsung terisi otomatis tanpa ketik manual.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: PosPalette.textSecondary,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: PosPalette.orange,
              foregroundColor: const Color(0xFF0B0C0E),
            ),
            child: const Text(
              'Tutup',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveProfile() async {
    if (_outletNameCtrl.text.trim().isEmpty) {
      _toast('Nama usaha tidak boleh kosong.');
      return;
    }
    final rawStatic = _qrisStaticCtrl.text
        .replaceAll(RegExp(r'[\r\n\t]+'), '')
        .trim();
    if (rawStatic.isNotEmpty) {
      final check = QrisPayloadGenerator.inspectStaticQris(rawStatic);
      if (!check.isValid) {
        _toast(
          'String QRIS Statis tidak valid (CRC/EMVCo gagal). Pastikan salin penuh mulai dari 000201...',
        );
        return;
      }
      if (_qrisMerchantCtrl.text.trim().isEmpty && check.nmid.isNotEmpty) {
        _qrisMerchantCtrl.text = check.nmid;
      }
      if (_bankHolderCtrl.text.trim().isEmpty &&
          check.merchantName.isNotEmpty) {
        _bankHolderCtrl.text = check.merchantName;
      }
    }

    setState(() => _savingProfile = true);
    final updated = await widget.api.updateTenantProfile(
      tenantId: _session.tenantId,
      storeCode: _session.storeCode,
      outletName: _outletNameCtrl.text.trim(),
      businessType: _businessType,
      ownerName: _ownerNameCtrl.text.trim(),
      phone: _phoneCtrl.text.trim(),
      city: _cityCtrl.text.trim(),
      address: _addressCtrl.text.trim(),
      bankName: _bankNameCtrl.text.trim(),
      bankAccountNumber: _bankAccountCtrl.text.trim(),
      bankAccountHolder: _bankHolderCtrl.text.trim(),
      qrisMerchantId: _qrisMerchantCtrl.text.trim(),
      qrisStaticPayload: rawStatic,
    );
    if (!mounted) return;
    setState(() => _savingProfile = false);
    if (updated != null) {
      final merged = _session.copyWith(
        outletName: updated.outletName,
        businessType: updated.businessType,
        ownerName: updated.ownerName,
        phone: updated.phone,
        city: updated.city,
        address: updated.address,
        bankName: updated.bankName,
        bankAccountNumber: updated.bankAccountNumber,
        bankAccountHolder: updated.bankAccountHolder,
        qrisMerchantId: updated.qrisMerchantId,
        qrisStaticPayload: updated.qrisStaticPayload,
      );
      _session = merged;
      await PosSessionStore.saveSession(merged, baseUrl: widget.api.baseUrl);
      widget.onSessionUpdated(merged);
      _toast('Profil bisnis & QRIS Statis resmi toko berhasil disimpan.');
    } else {
      _toast('Gagal menyimpan profil. Periksa koneksi backend.');
    }
  }

  Future<void> _openAddStationDialog() async {
    final codeCtrl = TextEditingController(
      text: 'ST-${(_stations.length + 1).toString().padLeft(2, '0')}',
    );
    final nameCtrl = TextEditingController();
    final prepCtrl = TextEditingController(text: '8');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PosPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: PosPalette.border),
        ),
        title: const Text(
          'Tambah Stasiun Dapur (KDS)',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: codeCtrl,
                decoration: const InputDecoration(labelText: 'Kode Stasiun (mis. ST-04)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Nama Stasiun (mis. Pastry)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: prepCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Rata-rata Waktu Masak (menit)',
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: PosPalette.orange,
              foregroundColor: const Color(0xFF0B0C0E),
            ),
            child: const Text('Simpan Stasiun'),
          ),
        ],
      ),
    );

    if (ok == true &&
        codeCtrl.text.trim().isNotEmpty &&
        nameCtrl.text.trim().isNotEmpty) {
      final created = await widget.api.createStation(
        tenantId: _session.tenantId,
        storeCode: _session.storeCode,
        code: codeCtrl.text.trim(),
        name: nameCtrl.text.trim(),
        avgPrepMinutes: int.tryParse(prepCtrl.text.trim()) ?? 8,
      );
      if (!mounted) return;
      if (created != null) {
        final next = <PosStation>[..._stations, created];
        setState(() => _stations = next);
        widget.onStationsUpdated(next);
        _toast('Stasiun "${created.code} ${created.name}" berhasil ditambahkan.');
      } else {
        _toast('Gagal menambahkan stasiun.');
      }
    }
    codeCtrl.dispose();
    nameCtrl.dispose();
    prepCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PosPalette.canvas,
      appBar: AppBar(
        backgroundColor: PosPalette.railBg,
        elevation: 0,
        title: const Text(
          'Pengaturan Bisnis & Backoffice Outlet',
          style: TextStyle(
            color: PosPalette.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: PosPalette.orange,
          labelColor: PosPalette.orange,
          unselectedLabelColor: PosPalette.textSecondary,
          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          tabs: const <Tab>[
            Tab(icon: Icon(Icons.storefront_rounded, size: 18), text: 'Profil Bisnis'),
            Tab(icon: Icon(Icons.soup_kitchen_rounded, size: 18), text: 'Stasiun KDS'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: <Widget>[
          _buildProfileTab(),
          _buildStationsTab(),
        ],
      ),
    );
  }

  Widget _buildProfileTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Store Code Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: PosPalette.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: PosPalette.orangeBorder),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Text(
                            'KODE TOKO PERUSAHAAN (PAIRING KDS & QR)',
                            style: TextStyle(
                              color: PosPalette.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _session.storeCode,
                            style: const TextStyle(
                              color: PosPalette.orange,
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Email terdaftar: ${_session.email.isEmpty ? "-" : _session.email}',
                            style: const TextStyle(
                              color: PosPalette.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: _session.storeCode),
                        );
                        _toast('Kode Toko ${_session.storeCode} disalin.');
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: PosPalette.textPrimary,
                        side: const BorderSide(color: PosPalette.border),
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Salin Kode'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: PosPalette.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: PosPalette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Text(
                      'Informasi Outlet & Identitas Struk',
                      style: TextStyle(
                        color: PosPalette.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _outletNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nama Usaha / Brand',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _businessType,
                      dropdownColor: PosPalette.surface,
                      decoration: const InputDecoration(labelText: 'Kategori Bisnis'),
                      items: _businessTypes
                          .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _businessType = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            controller: _ownerNameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Nama Pemilik',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _phoneCtrl,
                            decoration: const InputDecoration(
                              labelText: 'No. Telepon / WA',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _cityCtrl,
                      decoration: const InputDecoration(labelText: 'Kota'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _addressCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Alamat Lengkap Outlet',
                      ),
                    ),
                    const SizedBox(height: 22),
                    const Divider(color: PosPalette.divider, height: 1),
                    const SizedBox(height: 18),
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.account_balance_rounded,
                          size: 18,
                          color: PosPalette.orange,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Rekening Toko & Koneksi QRIS Otomatis',
                            style: TextStyle(
                              color: PosPalette.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _session.hasBankAccount
                                ? PosPalette.greenBg
                                : PosPalette.elevated,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: _session.hasBankAccount
                                  ? PosPalette.greenBorder
                                  : PosPalette.border,
                            ),
                          ),
                          child: Text(
                            _session.hasBankAccount
                                ? 'Terhubung'
                                : 'Belum Diatur',
                            style: TextStyle(
                              color: _session.hasBankAccount
                                  ? PosPalette.green
                                  : PosPalette.textSecondary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Dana pembayaran QRIS pelanggan akan langsung masuk ke rekening toko ini dan otomatis meneruskan pesanan ke POS & KDS Dapur tanpa perlu verifikasi manual kasir.',
                      style: TextStyle(
                        color: PosPalette.textSecondary,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            key: const ValueKey<String>('settings_bank_name'),
                            controller: _bankNameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Nama Bank / Merchant',
                              hintText: 'Contoh: BCA, Mandiri, BRI, BNI',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            key: const ValueKey<String>('settings_bank_number'),
                            controller: _bankAccountCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Nomor Rekening Toko',
                              hintText: 'Contoh: 8840219988',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            key: const ValueKey<String>('settings_bank_holder'),
                            controller: _bankHolderCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Atas Nama Rekening Toko',
                              hintText: 'Nama pemilik / badan usaha',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            key: const ValueKey<String>('settings_qris_nmid'),
                            controller: _qrisMerchantCtrl,
                            decoration: const InputDecoration(
                              labelText: 'NMID / Kode Merchant QRIS (Opsional)',
                              hintText: 'Contoh: ID1020304050607',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      key: const ValueKey<String>('settings_qris_static'),
                      controller: _qrisStaticCtrl,
                      maxLines: 3,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                      ),
                      decoration: const InputDecoration(
                        labelText:
                            'String QRIS Statis Resmi Toko (Konversi Otomatis ke QRIS Dinamis)',
                        hintText:
                            'Tempel teks hasil scan QRIS resmi toko Anda di sini (diawali 000201010211...)',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Builder(
                      builder: (_) {
                        final raw = _qrisStaticCtrl.text.trim();
                        if (raw.isEmpty) {
                          return Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: PosPalette.elevated,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: PosPalette.border),
                            ),
                            child: const Text(
                              'Tips: Scan gambar QRIS Statis resmi toko Anda (GoPay Merchant / DANA Bisnis / BCA / BRI / Mandiri) menggunakan QR Scanner biasa, salin teksnya (000201...), lalu tempel di atas. Sistem akan mengonversinya menjadi QRIS Dinamis sehingga nominal pesanan otomatis terisi & 100% valid di semua m-Banking/e-Wallet.',
                              style: TextStyle(
                                color: PosPalette.textSecondary,
                                fontSize: 11.5,
                                height: 1.45,
                              ),
                            ),
                          );
                        }
                        final info =
                            QrisPayloadGenerator.inspectStaticQris(raw);
                        if (!info.isValid) {
                          return Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: PosPalette.redBg,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: PosPalette.redBorder),
                            ),
                            child: const Row(
                              children: <Widget>[
                                Icon(
                                  Icons.error_outline_rounded,
                                  size: 16,
                                  color: PosPalette.redText,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Format/Checksum CRC-16 QRIS tidak valid. Pastikan menyalin string QRIS resmi secara utuh tanpa terpotong.',
                                    style: TextStyle(
                                      color: PosPalette.redText,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: PosPalette.greenBg,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: PosPalette.greenBorder),
                          ),
                          child: Row(
                            children: <Widget>[
                              const Icon(
                                Icons.verified_rounded,
                                size: 18,
                                color: PosPalette.green,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'QRIS Resmi Valid • Merchant: ${info.merchantName}${info.merchantCity.isNotEmpty ? " (${info.merchantCity})" : ""}\nNominal pesanan akan otomatis terisi & terkunci saat dipindai pelanggan.',
                                  style: const TextStyle(
                                    color: PosPalette.green,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: () =>
                                    _openDynamicQrisPreview(raw, info),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: PosPalette.textPrimary,
                                  side: const BorderSide(
                                    color: PosPalette.greenBorder,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                ),
                                child: const Text(
                                  'Tes Scan QR',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.onRequestCompanyLogout();
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: PosPalette.redText,
                            side: const BorderSide(color: PosPalette.redSolid),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                          ),
                          icon: const Icon(Icons.logout_rounded, size: 17),
                          label: const Text(
                            'Keluar Akun Perusahaan',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        SizedBox(
                          height: 42,
                          child: ElevatedButton(
                            onPressed: _savingProfile ? null : _saveProfile,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: PosPalette.orange,
                              foregroundColor: const Color(0xFF0B0C0E),
                            ),
                            child: Text(
                              _savingProfile ? 'Menyimpan...' : 'Simpan Perubahan',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStationsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Stasiun Dapur (KDS Routing)',
                          style: TextStyle(
                            color: PosPalette.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Setiap menu dapat diarahkan ke stasiun dapur khusus milik perusahaan Anda.',
                          style: TextStyle(
                            color: PosPalette.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _openAddStationDialog,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: PosPalette.orange,
                      foregroundColor: const Color(0xFF0B0C0E),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text(
                      'Tambah Stasiun',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_stations.isEmpty)
                Container(
                  padding: const EdgeInsets.all(36),
                  decoration: BoxDecoration(
                    color: PosPalette.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: PosPalette.border),
                  ),
                  child: const Center(
                    child: Text(
                      'Belum ada stasiun dapur terdaftar.',
                      style: TextStyle(color: PosPalette.textSecondary),
                    ),
                  ),
                )
              else
                Container(
                  decoration: BoxDecoration(
                    color: PosPalette.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: PosPalette.border),
                  ),
                  child: Column(
                    children: _stations.map((st) {
                      return ListTile(
                        leading: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: PosPalette.orangeSoftBg,
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(color: PosPalette.orangeBorder),
                          ),
                          child: Text(
                            st.code,
                            style: const TextStyle(
                              color: PosPalette.orange,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        title: Text(
                          st.name,
                          style: const TextStyle(
                            color: PosPalette.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          'Estimasi rata-rata: ${st.avgPrepMinutes} menit',
                          style: const TextStyle(
                            color: PosPalette.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        trailing: IconButton(
                          tooltip: 'Hapus Stasiun',
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: PosPalette.redText,
                            size: 20,
                          ),
                          onPressed: () async {
                            final ok = await widget.api.deleteStation(
                              tenantId: _session.tenantId,
                              storeCode: _session.storeCode,
                              stationId: st.id,
                            );
                            if (!mounted) return;
                            if (ok) {
                              final next = _stations
                                  .where((x) => x.id != st.id)
                                  .toList();
                              setState(() => _stations = next);
                              widget.onStationsUpdated(next);
                              _toast('Stasiun "${st.code}" dihapus.');
                            }
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
