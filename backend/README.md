# KITCHEN SYNCH Backend (Node.js + Express + Socket.IO + PostgreSQL)

Backend multi-tenant untuk ekosistem F&B **KITCHEN SYNCH** (`qr_client_web`, `pos_admin_tablet`, dan `kds_kitchen_tablet`).

## Persiapan & Menjalankan Server

1. Pastikan PostgreSQL berjalan dan buat database `kitchen_synch`:
   ```sql
   CREATE DATABASE kitchen_synch;
   ```
2. Sesuaikan koneksi database di `.env` (`PORT=3000`, `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD`, `DB_NAME=kitchen_synch`).
3. Instal dependencies:
   ```bash
   npm install
   ```
4. Inisialisasi skema (7 tabel) & seed data outlet `KS-8616` (*Tellcome F&B Outlet*):
   ```bash
   npm run db:init
   ```
5. Jalankan server:
   ```bash
   npm run dev
   ```

## Daftar Endpoint Utama

- `GET /api/public/outlet-table/:storeCode/:tableToken`
- `GET /api/public/menus?tenant_id=...`
- `POST /api/public/orders`
- `GET /api/public/orders/:orderId`
- `POST /api/auth/device-login`
- `GET /api/stations` & `GET /api/kds/stations`
- `GET /api/orders` & `GET /api/kds/orders`
- `PATCH /api/orders/:id/status` & `PATCH /api/kds/orders/:id/status`
- `PATCH /api/kds/orders/:orderId/items/:itemId`
- `GET /api/menus`
- `PATCH /api/menus/:id/stock` & `PATCH /api/kds/menus/:id/stock`

## Event Real-Time Socket.IO

- Room tenant: `tenant_${tenantId}`, `tenant_${tenantId}_kds`, `tenant_${tenantId}_pos`, `tenant_${tenantId}_public`
- Room pelacakan pesanan: `tenant_${tenantId}_order_${orderId}`
- Event: `order:created`, `order:new`, `order:status_updated`, `menu:stock_changed`
