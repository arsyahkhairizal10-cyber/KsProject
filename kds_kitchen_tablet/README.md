# Kitchen Synch — KDS Dapur (`kds_kitchen_tablet`)

Aplikasi tablet Flutter Landscape untuk **WBS 1.3.4 (Kitchen Display System / KDS Dapur)** dalam ekosistem **Kitchen Synch**.

## Fitur Utama
- **Orientasi Tablet Landscape Terkunci**: Menggunakan `DeviceOrientation.landscapeLeft` & `landscapeRight` serta `sensorLandscape` pada Android Manifest.
- **Light Clean Theme**: Latar `#F8FAFC`, kartu `#FFFFFF` berborder `#E5E7EB`, aksen utama Oranye `#EA580C`, dan tipografi gelap `#111827`.
- **Papan Tiket Real-Time (Grid 3–4 Kolom Equal-Height)**:
  - Strip status atas: Merah (`OVERDUE • TERLAMBAT`), Biru (`SEDANG DIMASAK`), Kuning-Oranye (`MENUNGGU ANTREAN`).
  - Timer berjalan otomatis (`MM:SS`) per tiket dengan deteksi otomatis status terlambat.
  - Badge stasiun penuh (mis. `ST-02 Penggorengan`, `ST-03 Panggangan`).
  - Daftar item makanan lengkap dengan kotak catatan khusus berwarna kuning lembut.
  - Satu tombol aksi besar di bagian bawah (`MULAI MASAK` -> `SELESAI`) + fitur urungkan (Undo).
- **Filter Stasiun & Status Pil**: Dropdown stasiun dapur, ringkasan jumlah antrean & estimasi menit, serta bar filter pil (`Semua`, `Menunggu`, `Sedang Dimasak`, `Terlambat`).
- **Panel Stok Menu Dapur (Khusus Kepala Koki)**: Drawer geser untuk mengubah status `Tersedia` <-> `Habis` tiap menu secara instan.
- **Siap Integrasi REST API & Socket.IO**:
  - `GET /api/kitchen/tickets`
  - `PATCH /api/order-items/:id/status`
  - `PATCH /api/menus/:id/availability`
  - Fallback state lokal realistis aktif otomatis jika server backend belum dijalankan.

## Menjalankan Proyek

```bash
cd kds_kitchen_tablet
flutter pub get
flutter analyze
flutter run
```

## Build APK (Android Tablet)

```bash
flutter build apk --release
```

Untuk menghubungkan ke backend lokal/staging:

```bash
flutter run --dart-define=KDS_API_BASE_URL=http://192.168.1.10:3000 --dart-define=KDS_ENABLE_NETWORK=true
```
