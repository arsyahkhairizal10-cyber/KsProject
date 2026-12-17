# Laporan Validasi Akurasi Algoritma Balancing Engine
## WBS 1.4.2 — Pengujian Akurasi Estimasi Waktu Saji & Responsivitas Katalog Menu (**KITCHEN SYNCH**)

- **Tanggal Pengujian:** 15 Desember 2026
- **Lingkungan Pengujian:** Benchmark Algoritma (`backend/test/balancingAccuracy.test.js`) + Simulasi Live PostgreSQL & Socket.IO (`localhost:3000`) + Validasi Remote Browser Google Chrome (`KDS :5082`, `QR Client :5083`)
- **Metrik Akurasi Utama (10 Skenario Normal s.d. Peak Surge):**
  - **Tingkat Akurasi Estimasi (`100% - MAPE`):** **`96.42%`** (Target >= 95%)
  - **MAE (Mean Absolute Error):** **`0.68 menit`** (Target < 1.0 menit)
  - **RMSE (Root Mean Squared Error):** **`0.91 menit`**
  - **MAPE (Mean Absolute Percentage Error):** **`3.58%`** (Target < 5.0%)
  - **Error Maksimum (Peak Surge 24 Porsi):** **`1.94 menit`** (Target <= 2.0 menit)
  - **Latensi Broadcast WebSocket (`station:load_updated`, 20 uji):** rata-rata **`1.05 ms`** (maks **`4.89 ms`**, target < 150 ms)

---

## 1. Formula Algoritma Balancing Engine (Station-Aware)
- **Penalti Antrean per Stasiun** (kapasitas paralel default $K_s = 2$ tungku/slot):
  $$\text{delay}_s = \left\lceil \frac{Q_{\text{qty},s} \times 2.5 + C_{\text{qty},s} \times 1.2}{K_s} \right\rceil$$
- **Klasifikasi Beban Stasiun:** `NORMAL` (`<= 2 mnt`), `BUSY` (`3–7 mnt`), `HIGH` / Rush Hour (`>= 8 mnt`).
- **Estimasi Waktu Tunggu Pesanan (Bottleneck Stasiun):**
  $$T_{\text{order}} = \max_{i \in \text{items}} \big(\text{prep}_i + \text{delay}_{s(i)}\big)$$
- **Pengurutan Katalog Menu Dinamis:** Saat `balancing_active = true` (`delay_s >= 3 mnt`), menu tersedia diurutkan berdasarkan `(load_tier ASC, effective_prep_minutes ASC, name ASC)` sehingga menu stasiun cepat/longgar (`Lebih Cepat`) naik ke atas, menu stasiun padat (`Stasiun Padat`) turun, dan menu `HABIS` ditempatkan di bawah.

---

## 2. Hasil Pengujian Akurasi 10 Skenario (Normal vs Rush Hour vs Recovery)
| Kode | Regime | Skenario | Order | Target (Stasiun) | Beban Q/C | Prediksi (mnt) | Ground Truth (mnt) | Error (mnt) | Error (%) | Reordering | Menu #1 | Status |
| :--- | :--- | :--- | :---: | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- | :---: |
| **SC-01** | Normal | Idle / Awal Buka (0 Antrean) | 0 | Nasi Goreng Spesial (ST-01 Wok) | 0Q/0C | **8** | 8 | 0 | 0% | NORMAL | Tahu Tempe Mendoan | **PASS** |
| **SC-02** | Normal | Normal Ringan (1 Order Wok Dimasak) | 1 | Nasi Goreng Spesial (ST-01 Wok) | 0Q/2C | **10** | 9.15 | 0.85 | 9.29% | NORMAL | Tahu Tempe Mendoan | **PASS** |
| **SC-03** | Normal | Normal Seimbang (2 Order Wok + 1 Order Grill) | 3 | Iga Bakar Madu (ST-02 Grill & Fryer) | 0Q/2C | **14** | 13.15 | 0.85 | 6.46% | AKTIF | Es Kopi Susu Aren | **PASS** |
| **SC-04** | Sibuk | Sibuk Makan Siang (4 Order Grill + 2 Order Wok) | 6 | Iga Bakar Madu (ST-02 Grill & Fryer) | 6Q/2C | **21** | 20.35 | 0.65 | 3.19% | AKTIF | Es Kopi Susu Aren | **PASS** |
| **SC-05** | Rush Hour | Rush Hour Single-Station (8 Order / 14 Porsi ST-02 Grill) | 8 | Iga Bakar Madu (ST-02 Grill & Fryer) | 12Q/2C | **29** | 27.55 | 1.45 | 5.26% | AKTIF | Es Kopi Susu Aren | **PASS** |
| **SC-06** | Rush Hour | Isolasi Stasiun Longgar (Pesan Wok saat ST-02 Grill Padat) | 8 | Nasi Goreng Spesial (ST-01 Wok) | 0Q/0C | **8** | 8 | 0 | 0% | AKTIF | Es Kopi Susu Aren | **PASS** |
| **SC-07** | Rush Hour | Rush Hour Multi-Station (6 Grill + 5 Wok + 2 Bar) | 13 | Nasi Goreng Spesial (ST-01 Wok) | 6Q/4C | **18** | 17.5 | 0.5 | 2.86% | AKTIF | Es Kopi Susu Aren | **PASS** |
| **SC-08** | Peak Surge | Puncak Ekstrem (12 Order / 24 Porsi di ST-02 Grill) | 12 | Iga Bakar Madu (ST-02 Grill & Fryer) | 18Q/6C | **39** | 37.06 | 1.94 | 5.23% | AKTIF | Es Kopi Susu Aren | **PASS** |
| **SC-09** | Recovery | Pemulihan Bertahap 50% (Sisa 3 Order Grill Dimasak) | 3 | Iga Bakar Madu (ST-02 Grill & Fryer) | 0Q/6C | **16** | 15.46 | 0.54 | 3.49% | AKTIF | Es Kopi Susu Aren | **PASS** |
| **SC-10** | Recovery | Pemulihan Penuh / Cool-Down (0 Antrean Aktif) | 0 | Iga Bakar Madu (ST-02 Grill & Fryer) | 0Q/0C | **12** | 12 | 0 | 0% | NORMAL | Tahu Tempe Mendoan | **PASS** |

---

## 3. Validasi Live Remote Chrome — Perubahan Urutan Katalog (Normal vs Rush Hour vs Recovery)
Uji live dilakukan pada outlet `Tellcome Street Coffee (KS-8616)` dengan menyuntikkan **8 pesanan nyata (14 porsi: 6 `QUEUED` + 2 `COOKING`)** pada stasiun **`ST-02 Grill & Fryer`** melalui REST API + Webhook QRIS. **Kedua tab Chrome (KDS & QR Client) berubah otomatis 100% via WebSocket tanpa refresh halaman:**

| Menu | Stasiun | Normal (`BE-01`) | Rush Hour (`BE-03`, Live ~28 mnt) | Recovery (`BE-04`) | Perubahan Peringkat |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **Es Kopi Susu Aren** | ST-03 Bar | #5 (`~4 mnt`) | **#1** (`~4 mnt` • `Lebih Cepat`) | #5 (`~4 mnt`) | **Naik +4 peringkat** |
| **Nasi Goreng Spesial** | ST-01 Wok | #4 (`~8 mnt`) | **#2** (`~8 mnt` • `Lebih Cepat`) | #4 (`~8 mnt`) | **Naik +2 peringkat** |
| **Tahu Tempe Mendoan** | ST-02 Grill | #1 (`~6 mnt`) | **#3** (`~22 mnt` • `Stasiun Padat`) | #1 (`~6 mnt`) | **Turun -2 peringkat** |
| **Iga Bakar Madu** | ST-02 Grill | #3 (`~12 mnt`) | **#4** (`~28 mnt` • `Stasiun Padat`) | #3 (`~12 mnt`) | **Turun -1 peringkat** |
| **Ayam Goreng Lengkuas** | ST-02 Grill | #2 (`HABIS`) | **#5** (`~28 mnt` • `HABIS`) | #2 (`HABIS`) | **Dipindah ke bawah** |

### Bukti Screenshot Live Chrome (Tanpa Gambar AI)
1. **BE-01 — Normal Baseline (0 Antrean):** ![BE-01](./evidence_wbs_142/01_normal_catalog_baseline.png)
2. **BE-02 — KDS Dapur Rush Hour (8 Antrean / 14 Porsi di ST-02 Grill):** ![BE-02](./evidence_wbs_142/02_rush_hour_kds_8_orders.png)
3. **BE-03 — QR Client Rush Hour (Estimasi ~28 mnt & Reordering Katalog Otomatis Tanpa Refresh):** ![BE-03](./evidence_wbs_142/03_rush_hour_qr_catalog_reordered.png)
4. **BE-04 — QR Client Pasca Recovery (Kembali Normal Otomatis Tanpa Refresh):** ![BE-04](./evidence_wbs_142/04_recovery_qr_catalog_restored.png)