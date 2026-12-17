# Laporan Pengujian Fungsional (Black-Box Testing), Bukti Screenshot Live & Log Perbaikan Bug
## WBS 1.4.1 — Ekosistem Multi-Tenant F&B **KITCHEN SYNCH**

- **Tanggal Pengujian:** 15 Desember 2026
- **Lingkungan Pengujian Live (Remote Browser di Laptop):** Google Chrome + Live Backend Node.js/Socket.IO (`localhost:3000`) + Live PostgreSQL (`kitchen_synch`) + 3 Aplikasi Web Aktif (`POS :5081`, `KDS :5082`, `QR Client :5083`)
- **Transaksi End-to-End Teruji Live:** Order **`#QR-408AE`** (`Tellcome Street Coffee • KS-8616` | `Meja 01` | Pemesan `Budi Santoso` | `2x Nasi Goreng Spesial` + `1x Es Kopi Susu Aren` | Total `Rp 74.000` 0% Pajak)
- **Keaslian Bukti Visual:** **16/16 tangkapan layar asli (100% real Chrome screenshots, tanpa gambar AI)** tersimpan di `docs/evidence_wbs_141/`
- **Ringkasan Hasil:** **32/32 Skenario LULUS (100% PASS)** • **0 Gagal** • **12/12 Bug Ditemukan & Diperbaiki (100% FIXED, termasuk 2 bug live baru `BUG-11` & `BUG-12`)**

---

## 1. Ringkasan Eksekusi Automated Test Suite & Pengujian Remote Live
| Modul / Lapisan | Perintah / Lingkungan Uji | Hasil Eksekusi Aktual | Status |
| :--- | :--- | :--- | :---: |
| **Live Remote Chrome E2E (3 Modul + PostgreSQL)** | Chrome Remote (`:5083` QR, `:5081` POS, `:5082` KDS -> `:3000` API/PG) | 16/16 checkpoint visual lulus, order live `#QR-408AE` tersinkron real-time 3 modul, 2 bug live (`BUG-11`, `BUG-12`) ditemukan & diperbaiki | **PASS** |
| **Backend API, WebSocket & Black-Box (`backend/`)** | `npm test` (`schema`, `api`, `blackbox`, `websocket`) | `4/4` test suite lulus (`0` fail) setelah perbaikan `BUG-11` & `BUG-12` | **PASS** |
| **Kasir POS & Admin (`pos_admin_tablet/`)** | `flutter build web` & `flutter test` | Build web sukses, `2/2` E2E widget test lulus | **PASS** |
| **KDS Dapur (`kds_kitchen_tablet/`)** | `flutter build web` & `flutter test` | Build web sukses, `7/7` widget test lulus | **PASS** |
| **Web QR Client (`qr_client_web/`)** | `flutter build web` & `flutter test` | Build web sukses, `3/3` widget test lulus | **PASS** |

---

## 2. Matriks Hasil Black-Box Testing (32 Skenario Input-Output)
| ID | Modul | Fitur / Skenario | Input / Data Uji | Output Diharapkan | Output Aktual Terverifikasi | Bukti | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :---: | :---: |
| **BB-01** | Pelanggan (QR Client) | Akses Root URL Tanpa Parameter Meja | Buka root URL tanpa storeCode & tableToken | Menampilkan halaman Scan/Input QR resmi tanpa data outlet/menu dummy | Tampil logo resmi, judul 'Pindai QR Code Meja Outlet', 0 data dummy | `Automated Widget` | **PASS** |
| **BB-02** | Pelanggan (QR Client) | Validasi QR Meja Tidak Valid (Negatif) | Buka http://localhost:5083/order/KS-8616/qr-tidak-valid di Chrome | Server menolak HTTP 404 & UI menampilkan pesan QR tidak valid | HTTP 404 OUTLET_TABLE_NOT_FOUND & kartu error bersih tampil | `SS-01` | **PASS** |
| **BB-03** | Pelanggan (QR Client) | Katalog Live PostgreSQL & Kunci Menu HABIS | Buka /order/KS-8616/qr-ks8616-m01 (Ayam Goreng Lengkuas is_available=false) | Tampil outlet & Meja 01 asli, tombol '+' gelap netral, menu HABIS terkunci | Tampil 'Tellcome Street Coffee • Meja 01', badge merah HABIS & tombol 'Stok Habis' nonaktif | `SS-02` | **PASS** |
| **BB-04** | Pelanggan (QR Client) | Tambah Menu, Stepper Non-Oranye & Validasi Nama | Tambah 2x Nasi Goreng Spesial + 1x Es Kopi Susu Aren, buka keranjang, isi 'Budi Santoso' | Tombol '+' gelap netral (non-oranye), keranjang hitung 3 Item Rp 74.000, nama pemesan wajib | Floating bar '3 Item • Rp 74.000', nama 'Budi Santoso' diterima, tombol '+' != #F97316 | `SS-02, SS-03` | **PASS** |
| **BB-05** | Pelanggan (QR Client) | Pemesanan Menu Berstatus HABIS via API (Negatif) | Kirim POST /api/public/orders berisi menu is_available=false | API menolak dengan HTTP 409 MENU_OUT_OF_STOCK & tidak membuat order | API mengembalikan HTTP 409 MENU_OUT_OF_STOCK; kartu UI tetap terkunci | `SS-02 + blackbox.test.js` | **PASS** |
| **BB-06** | Pelanggan (QR Client) | Total 0% Pajak & Slide-to-Confirm Checkout QRIS | Verifikasi subtotal Rp 56.000 + Rp 18.000 lalu geser kontrol 'Geser untuk Bayar via QRIS' | Total murni Rp 74.000 (0% PB1/PPN), POST /api/public/orders -> 201 Created | Order live #QR-408AE terbuat (total_amount=74000, tanpa baris pajak) | `SS-03, SS-04` | **PASS** |
| **BB-07** | Pelanggan (QR Client) | QRIS Dinamis EMVCo, Rekening Toko & Auto-Settlement | Cek QRIS #QR-408AE lalu geser 'Geser Konfirmasi Bayar QRIS' | Tampil badge Rekening Toko (BCA • 8840219988), QR ISO valid, lunas otomatis tanpa tunggu kasir | POST /verify-qris 200 OK -> langsung masuk Status Pesanan 'Lunas Otomatis (QRIS)' | `SS-04, SS-05` | **PASS** |
| **BB-08** | Pelanggan (QR Client) | Sinkronisasi Real-Time Status Masak Tanpa Refresh | Koki klik SELESAI pada #QR-408AE di KDS; cek Tab QR Client tanpa refresh | Status Pesanan berubah otomatis ke 'Siap Disajikan' & 4 tahap centang hijau | Tab QR Client langsung menampilkan 'Siap Disajikan' & 4/4 checklist hijau via Socket.IO | `SS-14` | **PASS** |
| **BB-09** | Kasir POS & Admin | Auth Full-Screen & Tolak PIN Salah (Negatif) | Buka http://localhost:5081, pilih PIN Staf, isi KS-8616 + PIN salah 0000 | Form full-screen tanpa teks kiri; server tolak HTTP 401 & banner error tampil | HTTP 401; banner merah 'PIN staf tidak valid untuk outlet ini.' tampil jelas | `SS-06` | **PASS** |
| **BB-10** | Kasir POS & Admin | Registrasi Multi-Tenant SaaS & Kunci PIN Reopen | Uji daftar bisnis baru valid/negatif (PIN 2 digit, email duplikat) & reopen app | Input valid -> HTTP 201 + Kode Toko unik; reopen langsung minta PIN 4 digit | Validasi registrasi akurat (201/400/409); sesi reopen terkunci PIN 4 digit | `blackbox.test.js + POS E2E` | **PASS** |
| **BB-11** | Kasir POS & Admin | Dashboard POS Kasir Live & Sinkronisasi Stok HABIS | Login OWNER PIN 9999 di KS-8616, verifikasi katalog & indikator koneksi | Indikator hijau aktif, 5 menu live tampil, Ayam Goreng Lengkuas HABIS, badge antrean aktif | Dashboard tampil 'Tellcome Street Coffee • KS-8616', HABIS terkunci, badge antrean '2' | `SS-07` | **PASS** |
| **BB-12** | Kasir POS & Admin | Checkout Kasir Tunai/QRIS & Kontrol Slide-to-Confirm | Uji validasi uang kurang, hitung kembalian, dan dialog QRIS Slide-to-Confirm | Slider nonaktif saat uang kurang; QRIS tampil QrImageView + Slide Konfirmasi Lunas | Perhitungan kembalian & Slide-to-Confirm QRIS terverifikasi akurat | `SS-08 + POS E2E` | **PASS** |
| **BB-13** | Kasir POS & Admin | Pesanan QRIS Lunas Masuk Antrean Aktif (Tidak Auto-Selesai) | Buka menu 'Pesanan Masuk & Aktif' setelah #QR-408AE lunas otomatis QRIS | #QR-408AE tampil di 'Pesanan Lunas & Sedang Diproses' bertag DAPUR KDS & BAR, belum ke Laporan | #QR-408AE tampil di antrean aktif bertag [DAPUR KDS] & [BAR • INFO BARISTA] | `SS-08` | **PASS** |
| **BB-14** | Kasir POS & Admin | Pemisahan Pesanan Aktif vs Laporan Penjualan Harian | Cek Laporan saat order aktif vs setelah KDS menekan SELESAI (COMPLETED) | Order berjalan tidak masuk omzet; setelah COMPLETED otomatis tercatat di Laporan | #QR-408AE masuk Laporan Harian persis setelah KDS menyelesaikan tiket | `SS-08, SS-15a` | **PASS** |
| **BB-15** | Kasir POS & Admin | Manajemen Meja, QR ISO Scannable & Status Terisi Live | Buka menu Manajemen Meja & QR saat #QR-408AE aktif di Meja 01 | Meja 01–04 tampil QR Code standar ISO yang bisa dipindai; Meja 01 berstatus 'Terisi' | 4 QR Code tajam dengan URL /order/KS-8616/qr-ks8616-m01..m04; Meja 01 badge 'Terisi' | `SS-09` | **PASS** |
| **BB-16** | Kasir POS & Admin | Laporan Penjualan Nominal Rp, Navigasi Hari & Detail/Batal | Buka Laporan Penjualan Harian, cek KPI QRIS/Tunai, klik Detail #QR-408AE | KPI nominal Rp (tanpa %), tombol < Hari Ini >, modal detail item & tombol Batalkan Transaksi | KPI Rp 74.000 QRIS / Rp 0 Tunai, navigasi tanggal aktif, modal detail & Batalkan Transaksi tampil | `SS-15a, SS-15b` | **PASS** |
| **BB-17** | Kasir POS & Admin | Pengaturan Rekening Toko & Konverter QRIS Statis->Dinamis | Buka ikon Pengaturan (Gear), periksa tab & konfigurasi rekening QRIS toko | Hanya tab Profil Bisnis & Stasiun KDS (tanpa Server & Akun); BCA 8840219988 & konverter QRIS aktif | Tab bersih (2 tab), status QRIS 'Terhubung' (BCA 8840219988) & input konverter QRIS tampil | `SS-10` | **PASS** |
| **BB-18** | Kasir POS & Admin | Pembatalan Transaksi (CANCELLED) & Proteksi Replay Webhook | Batalkan transaksi dari modal detail & uji webhook ulang pada order batal | Status menjadi DIBATALKAN, omzet terkoreksi, replay webhook ditolak HTTP 409 | Status CANCELLED tersinkron & webhook replay ditolak HTTP 409 ORDER_CANCELLED | `SS-15b + blackbox.test.js` | **PASS** |
| **BB-19** | KDS Dapur | Pairing KDS via Kode Toko + PIN & Status Online Real-Time | Buka http://localhost:5082, pairing KS-8616 + PIN 1234 (HEAD_CHEF) | Token & tenant tersimpan; papan KDS menampilkan indikator hijau Online & jam live | Login berhasil, navbar tampil titik hijau 'Online', '1 Antrean • ~10 mnt' | `SS-11` | **PASS** |
| **BB-20** | KDS Dapur | Filter Khusus Makanan (Minuman / Stasiun Bar Tidak Masuk KDS) | Periksa tiket #QR-408AE (2x Nasi Goreng + 1x Es Kopi Susu Aren) di KDS | Tiket KDS hanya menampilkan '2x Nasi Goreng Spesial' (ST-01 Wok); Es Kopi (Bar) tidak tampil | #QR-408AE hanya menampilkan '2x Nasi Goreng Spesial' (0/1 siap); minuman Bar terfilter 100% | `SS-11` | **PASS** |
| **BB-21** | KDS Dapur | Alur MULAI MASAK -> Status COOKING & Deteksi SLA Terlambat | Klik tombol 'MULAI MASAK' pada tiket #QR-408AE | PATCH /api/kds/orders/:id/status HTTP 200 OK, status COOKING, badge SLA aktif bila lewat target | Setelah perbaikan BUG-11, HTTP 200 OK, tab Sedang Dimasak=1, badge OVERDUE tampil akurat | `SS-12` | **PASS** |
| **BB-22** | KDS Dapur | Item Check-Off, Rekap Masak Real-Time & SELESAI (Semua Siap) | Ketuk baris '2x Nasi Goreng Spesial' lalu klik 'SELESAI (Semua Siap)' | Centang hijau + coret teks, Rekap Masak turun 2 -> 0, tombol jadi hijau 'SELESAI (Semua Siap)' | PATCH item HTTP 200 OK, 1/1 siap, Rekap Masak (0), tombol SELESAI selesaikan tiket ke POS & QR | `SS-12` | **PASS** |
| **BB-23** | KDS Dapur | Halaman Penuh Kendali Stok Menu (Khusus Kepala Koki) | Buka Sidebar Kiri -> pilih 'Kendali Stok Menu' | Halaman penuh menampilkan daftar menu live (Tersedia 4, Habis 1) dengan switch real-time | Tampil 'Tersedia 4 | Habis 1', Ayam Goreng Lengkuas posisi OFF (Habis), 4 menu lain ON | `SS-13` | **PASS** |
| **BB-24** | KDS Dapur | Sinkronisasi Penghapusan Tiket Batal (CANCELLED) via Socket | Kasir membatalkan pesanan aktif -> Socket kirim status CANCELLED ke KDS | Tiket langsung hilang dari papan KDS dan tidak tercatat di Riwayat Selesai | Kartu terhapus seketika & papan kembali bersih (terverifikasi widget test) | `KDS Widget Test` | **PASS** |
| **BB-25** | KDS Dapur | Empty State Produksi (0 Dummy) & Keamanan Parsing Null | Buka papan saat 0 antrean & parse payload API dengan items: null | Tampil '0 Antrean • ~0 mnt' tanpa 1 pun tiket dummy dan bebas crash TypeError | Board kosong bersih (0 antrean) setelah #QR-408AE selesai; parsing null aman | `KDS Widget Test` | **PASS** |
| **BB-26** | KDS Dapur | Logout Akun Outlet & Bersihkan Sesi SharedPreferences | Buka Profil Usaha -> tekan Keluar Akun Outlet | Seluruh kredensial/token terhapus & aplikasi kembali ke layar Pairing/Auth | SharedPreferences bersih & redirect kembali ke KdsLoginScreen | `KDS Widget Test` | **PASS** |
| **BB-27** | Backend & Database | Inisialisasi Skema PostgreSQL (7 Tabel & Migrasi Aman) | Jalankan server & cek GET /api/health serta tabel PostgreSQL live | 7 tabel relasional aktif, kolom qris_static_payload & status CANCELLED termigrasi aman | database='connected', seluruh 7 tabel & data live KS-8616 berjalan mulus | `Live Server + schema.test` | **PASS** |
| **BB-28** | Backend & Database | Konverter EMVCo QRIS Statis -> Dinamis & Validasi CRC-16 | Konversi string QRIS Statis valid (010211) dengan nominal 74000 | Output berubah menjadi 010212, sisipkan Tag 54 nominal, valid CRC-16/CCITT-FALSE | inspectStaticQris(output).is_valid === true, Tag 540574000 akurat | `SS-04 + blackbox.test.js` | **PASS** |
| **BB-29** | Backend & Database | Alur Hybrid Minuman (QR -> Bar COOKING vs POS -> COMPLETED) | Lunasi order khusus minuman sumber QR & sumber POS Manual | QR -> status COOKING (Bar) + auto-complete; POS -> langsung COMPLETED; 0 tiket KDS | QR drink='COOKING', POS drink='COMPLETED', GET /api/kds/orders kosong | `blackbox.test.js` | **PASS** |
| **BB-30** | Backend & Database | Webhook QRIS Auto-Settlement (POST /api/payments/qris/webhook) | Kirim webhook status SETTLED untuk order QRIS; uji replay order batal | Order QRIS lunas otomatis -> POS & KDS (makanan); replay order batal ditolak HTTP 409 | auto_settled=true, notifyNewKdsTicket=true, replay order batal -> HTTP 409 | `SS-05 + blackbox.test.js` | **PASS** |
| **BB-31** | Backend & Database | Balancing Engine & Broadcast station:load_updated | Ubah status order QUEUED -> COOKING -> COMPLETED | Estimasi tunggu naik sesuai antrean aktif & turun saat pesanan selesai | Event station:load_updated diterima serentak di QR Client & POS | `SS-02, SS-11 + ws.test` | **PASS** |
| **BB-32** | Backend & Database | Isolasi Keamanan Data Multi-Tenant (REST & WebSocket) | Buat & update transaksi pada Tenant A sambil mendengarkan di klien Tenant B | Query GET /api/orders Tenant B kosong & 0 event WebSocket bocor lintas tenant | tenantBOrders.length === 0 dan isolatedLeaks.length === 0 | `blackbox.test + ws.test` | **PASS** |

---

## 3. Log Temuan & Perbaikan Bug (12 Bug Fix Log)
| ID Bug | Tingkat | Modul | Deskripsi Temuan Bug | Tindakan Perbaikan & Verifikasi | Status |
| :--- | :---: | :--- | :--- | :--- | :---: |
| **BUG-01** | Critical | Backend & POS / QRIS | Kode QRIS hasil rakitan lokal ditolak aplikasi m-Banking & e-Wallet dengan pesan 'QRIS tidak valid'. | Membangun parser & konverter resmi EMVCo TLV (Static QRIS -> Dynamic QRIS: ubah 010211 ke 010212, sisipkan Tag 54 nominal otomatis, hitung ulang CRC-16/CCITT-FALSE) serta form validasi + tombol Tes Scan QR di Pengaturan POS. | **FIXED & VERIFIED** |
| **BUG-02** | High | POS Kasir | Pesanan QRIS yang terbayar otomatis langsung masuk ke Laporan Penjualan sehingga kasir tidak sadar ada pesanan masuk dan omzet terhitung prematur. | Memisahkan alur ke 3 bucket (Menunggu Tunai, Pesanan Aktif Diproses, Laporan Selesai), menambahkan lonceng + banner alert POS, tag divisi [DAPUR KDS]/[BAR], dan membatasi Laporan khusus COMPLETED/CANCELLED (terbukti di SS-08 & SS-15a). | **FIXED & VERIFIED** |
| **BUG-03** | High | Backend & KDS Dapur | Pesanan minuman / Stasiun Bar sebelumnya ikut masuk ke papan KDS Dapur dan membuat minuman langsung selesai seketika saat bayar QR. | Menerapkan filter makanan murni di Backend & KDS (terbukti di SS-11: hanya 2x Nasi Goreng Spesial tampil di KDS), serta membedakan minuman POS Manual (COMPLETED) vs QR Meja (COOKING Bar + auto-complete). | **FIXED & VERIFIED** |
| **BUG-04** | High | KDS Dapur | Pesanan yang dibatalkan kasir (CANCELLED) sempat terjatuh ke branch default waiting sehingga tiket batal tetap tampil di KDS. | Menambahkan status KitchenTicketStatus.cancelled di kds_models.dart dan logika penghapusan tiket seketika tanpa masuk riwayat selesai pada kds_board_screen.dart. | **FIXED & VERIFIED** |
| **BUG-05** | Medium | POS & QR Client | QR Code meja POS dan QRIS pada QR Client sebelumnya digambar dengan hash painter non-standar sehingga tidak dapat dipindai kamera HP. | Mengganti komponen QR dengan package qr_flutter (QrImageView standar ISO/IEC 18004) lengkap dengan URL penuh, konfigurasi IP Wi-Fi, dan dialog perbesar QR (terbukti di SS-04 & SS-09). | **FIXED & VERIFIED** |
| **BUG-06** | Medium | QR Client (Mobile UI) | Terjadi RenderFlex overflow sebesar 72px pada badge 'TERHUBUNG LANGSUNG KE REKENING TOKO' di layar HP berlebar sempit. | Membungkus widget Text menggunakan Flexible dengan textAlign.center pada qr_payment_screen.dart sehingga rapi di viewport mobile 460x900 (terbukti di SS-04). | **FIXED & VERIFIED** |
| **BUG-07** | Medium | POS & QR Client | Animasi infinite repeat pada ikon panah kontrol Slide-to-Confirm menyebabkan timeout pengujian dan beban render berlebih di tablet 24/7. | Mengganti animasi repeat tak terbatas menjadi 3 ikon chevron bertingkat statis yang reaktif saat digeser dengan spring-back deterministik (terbukti di SS-03, SS-04, SS-08). | **FIXED & VERIFIED** |
| **BUG-08** | Medium | POS Kasir | Laporan Penjualan menampilkan metode bayar dalam persentase (%), tanpa perpindahan hari, tanpa detail item dan tanpa aksi pembatalan transaksi. | Merombak KPI ke nominal Rupiah QRIS & Tunai, menambahkan navigasi < Back / Next > + kalender, modal detail item, dan aksi Batalkan Transaksi (terbukti di SS-15a & SS-15b). | **FIXED & VERIFIED** |
| **BUG-09** | Low | QR Client & POS UI | Tombol '+' katalog QR Client terlalu mencolok berwarna oranye, form login terbagi panel teks kiri, dan tab Server & Akun / Staf & PIN di Pengaturan POS tidak diperlukan. | Mengubah tombol '+' QR Client ke gelap netral (SS-02), form Auth full-screen (SS-06), mengganti tombol bayar ke Slide-to-Confirm, dan membersihkan Pengaturan POS menjadi 2 tab (SS-10). | **FIXED & VERIFIED** |
| **BUG-10** | Medium | Backend & Flutter | Potensi crash TypeError saat API mengembalikan array kosong/null serta risiko duplikasi event WebSocket lintas tenant. | Menambahkan defensive parsing pada seluruh model Flutter serta mengunci room Socket.IO berbasis tenant_<id>_<role> (lulus uji 0 duplikasi & 0 kebocoran lintas tenant). | **FIXED & VERIFIED** |
| **BUG-11** | Critical | Backend PostgreSQL (Temuan Live Testing) | Saat pengujian live di KDS menekan 'MULAI MASAK' pada #QR-408AE, PATCH /api/kds/orders/:id/status gagal HTTP 500 ('inconsistent types deduced for parameter $2') karena parameter $2 dipakai bersamaan untuk kolom VARCHAR(24) dan perbandingan TEXT. | Menambahkan cast eksplisit $2::varchar pada query UPDATE orders serta st_f.code::text pada filter stasiun di backend/src/routes/orderRoutes.js. Diuji ulang secara live -> HTTP 200 OK (terbukti di SS-12) & npm test 4/4 PASS. | **FIXED & VERIFIED** |
| **BUG-12** | High | Backend KDS API & Socket (Temuan Live Testing) | Saat pengujian live SS-12, response HTTP dari PATCH /api/kds/orders/:id/status & PATCH .../items/:itemId mengembalikan array items lengkap termasuk minuman Bar ('Es Kopi Susu Aren') sebelum KDS melakukan Muat Ulang. | Menerapkan filterOrderForKds(updated) pada seluruh response endpoint /api/kds/... di backend/src/routes/orderRoutes.js serta memfilter ulang broadcast order:status_updated ke room tenantKdsRoom di socketManager.js. Lulus npm test 4/4 PASS. | **FIXED & VERIFIED** |

---

## 4. Lampiran 16 Bukti Screenshot Pengujian Live Remote (Chrome Asli)
### SS-01 (BB-02 (Negatif)) — QR Client — Tolak QR Meja Tidak Valid (HTTP 404)
URL: /order/KS-8616/qr-tidak-valid -> Server balas 404 & tampil kartu error resmi tanpa data dummy.

![SS-01 — QR Client — Tolak QR Meja Tidak Valid (HTTP 404)](./evidence_wbs_141/01_qr_invalid_table_404.png)

### SS-02 (BB-03 & BB-04) — QR Client — Katalog Live, Kunci HABIS & Keranjang
Tellcome Street Coffee • Meja 01; Ayam Goreng Lengkuas HABIS terkunci; tombol '+' gelap netral; 3 Item Rp 74.000.

![SS-02 — QR Client — Katalog Live, Kunci HABIS & Keranjang](./evidence_wbs_141/02_qr_catalog_habis_and_cart.png)

### SS-03 (BB-04 & BB-06) — QR Client — Keranjang 0% Pajak & Slide-to-Confirm
Nama Pemesan 'Budi Santoso', 2x Nasi Goreng + 1x Es Kopi, Total Rp 74.000 (0% PB1/PPN), QRIS + kontrol geser.

![SS-03 — QR Client — Keranjang 0% Pajak & Slide-to-Confirm](./evidence_wbs_141/03_qr_checkout_zero_tax_slide.png)

### SS-04 (BB-06 & BB-07) — QR Client — QRIS Dinamis EMVCo & Rekening Toko
Order #QR-408AE Rp 74.000, badge hijau Rekening Toko (BCA • 8840219988), QR standar ISO & slide konfirmasi.

![SS-04 — QR Client — QRIS Dinamis EMVCo & Rekening Toko](./evidence_wbs_141/04_qr_dynamic_qris_merchant_bank.png)

### SS-05 (BB-07 & BB-30) — QR Client — Auto-Settlement Lunas Otomatis QRIS
Setelah geser bayar, langsung Lunas Otomatis (13:13 WIB) & masuk tahap 'Diterima Dapur' tanpa tunggu kasir.

![SS-05 — QR Client — Auto-Settlement Lunas Otomatis QRIS](./evidence_wbs_141/05_qr_auto_settled_status.png)

### SS-14 (BB-08 (Real-Time)) — QR Client — Sync WebSocket 'Siap Disajikan' (No Refresh)
Otomatis berubah ke 'Siap Disajikan' (4/4 centang hijau) seketika saat KDS klik SELESAI tanpa reload browser.

![SS-14 — QR Client — Sync WebSocket 'Siap Disajikan' (No Refresh)](./evidence_wbs_141/14_qr_realtime_ready_websocket.png)

### SS-06 (BB-09 (Negatif)) — POS Auth — Form Full-Screen & Tolak PIN Salah (401)
Form login full-screen tanpa teks samping; KS-8616 + PIN salah 0000 ditolak HTTP 401 dengan banner merah jelas.

![SS-06 — POS Auth — Form Full-Screen & Tolak PIN Salah (401)](./evidence_wbs_141/06_pos_auth_wrong_pin_401.png)

### SS-07 (BB-11) — POS Kasir — Dashboard Live PostgreSQL & Badge Antrean
Login OWNER (9999): indikator hijau live, katalog tersinkron (Ayam Goreng HABIS), badge aktif '2' pada sidebar.

![SS-07 — POS Kasir — Dashboard Live PostgreSQL & Badge Antrean](./evidence_wbs_141/07_pos_kasir_dashboard_live.png)

### SS-08 (BB-13 & BB-14) — POS Antrean Aktif — QRIS #QR-408AE Belum ke Laporan
#QR-408AE tampil di 'Pesanan Lunas & Sedang Diproses' dengan tag [DAPUR KDS] & [BAR • INFO BARISTA].

![SS-08 — POS Antrean Aktif — QRIS #QR-408AE Belum ke Laporan](./evidence_wbs_141/08_pos_active_qris_not_auto_completed.png)

### SS-09 (BB-15) — POS Manajemen Meja — QR ISO Scannable & Meja Terisi
4 QR Code meja standar ISO dengan route /order/KS-8616/qr-ks8616-m01..m04; Meja 01 otomatis berstatus 'Terisi'.

![SS-09 — POS Manajemen Meja — QR ISO Scannable & Meja Terisi](./evidence_wbs_141/09_pos_table_qr_scannable_occupied.png)

### SS-10 (BB-17) — POS Pengaturan — Rekening Toko & Konverter QRIS
Hanya 2 tab bersih (Profil Bisnis & Stasiun KDS, tanpa Server & Akun); Rekening BCA & konverter QRIS Statis->Dinamis.

![SS-10 — POS Pengaturan — Rekening Toko & Konverter QRIS](./evidence_wbs_141/10_pos_settings_bank_qris_converter.png)

### SS-15a (BB-16) — POS Laporan Harian — Nominal Rp QRIS/Tunai & Navigasi
#QR-408AE tercatat setelah KDS SELESAI: Omzet Rp 74.000, QRIS Rp 74.000, Tunai Rp 0 (tanpa %), tombol < Hari Ini >.

![SS-15a — POS Laporan Harian — Nominal Rp QRIS/Tunai & Navigasi](./evidence_wbs_141/15_pos_daily_sales_report_rupiah.png)

### SS-15b (BB-16 & BB-18) — POS Detail Transaksi — Rincian Item & Batalkan Transaksi
Modal Detail #QR-408AE menampilkan 2x Nasi Goreng (Rp 56.000), 1x Es Kopi (Rp 18.000) & tombol 'Batalkan Transaksi'.

![SS-15b — POS Detail Transaksi — Rincian Item & Batalkan Transaksi](./evidence_wbs_141/16_pos_transaction_detail_cancel.png)

### SS-11 (BB-19 & BB-20) — KDS Dapur — Online & Filter Makanan (Tanpa Minuman Bar)
Pairing KS-8616 + PIN 1234: indikator hijau Online, tiket #QR-408AE HANYA menampilkan 2x Nasi Goreng (ST-01 Wok).

![SS-11 — KDS Dapur — Online & Filter Makanan (Tanpa Minuman Bar)](./evidence_wbs_141/11_kds_food_only_board.png)

### SS-12 (BB-21 & BB-22) — KDS Dapur — Sedang Dimasak, Overdue & Item Check-Off
Setelah fix BUG-11: MULAI MASAK HTTP 200 OK, item dicentang hijau + coret (1/1 siap), Rekap (0), tombol SELESAI hijau.

![SS-12 — KDS Dapur — Sedang Dimasak, Overdue & Item Check-Off](./evidence_wbs_141/12_kds_cooking_overdue_checkoff.png)

### SS-13 (BB-23) — KDS Kepala Koki — Halaman Penuh Kendali Stok Menu
Tersedia 4 | Habis 1 tersinkron live PostgreSQL; Ayam Goreng Lengkuas posisi OFF (Habis) sejajar dengan POS & QR Client.

![SS-13 — KDS Kepala Koki — Halaman Penuh Kendali Stok Menu](./evidence_wbs_141/13_kds_stock_control_live.png)

---

## 5. Kesimpulan Kelulusan
Seluruh alur fungsional input-output pada modul **Pelanggan (QR Client)**, **Kasir POS & Admin**, **KDS Dapur**, dan **Backend Real-Time (REST API + Socket.IO + PostgreSQL)** telah diuji secara otomatis maupun langsung (*live remote browser testing*) dengan **16 bukti screenshot asli** dan dinyatakan **100% LULUS (32/32 PASS)** serta **12/12 bug diperbaiki & diverifikasi ulang**.