-- =============================================================================
-- KITCHEN SYNCH Multi-Tenant F&B Ecosystem — PostgreSQL Schema (7 Tables)
-- Tanpa Pajak PB1/PPN: total_amount murni penjumlahan harga item.
-- =============================================================================

-- 1. Tenants (Outlet / Usaha Kafe & Restoran)
CREATE TABLE IF NOT EXISTS tenants (
  id UUID PRIMARY KEY,
  store_code VARCHAR(32) UNIQUE NOT NULL,
  outlet_name VARCHAR(120) NOT NULL,
  email VARCHAR(120) NOT NULL,
  address TEXT DEFAULT '',
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. Users (Staf Outlet dengan PIN 4 Digit)
CREATE TABLE IF NOT EXISTS users (
  id UUID PRIMARY KEY,
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
  name VARCHAR(100) NOT NULL,
  role VARCHAR(24) NOT NULL CHECK (role IN ('OWNER', 'CASHIER', 'HEAD_CHEF', 'CHEF')),
  pin_code VARCHAR(10) NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. Stations (Stasiun Dapur per Tenant)
CREATE TABLE IF NOT EXISTS stations (
  id UUID PRIMARY KEY,
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
  code VARCHAR(16) NOT NULL,
  name VARCHAR(80) NOT NULL,
  avg_prep_minutes INT NOT NULL DEFAULT 8,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  UNIQUE (tenant_id, code)
);

-- 4. Menus (Katalog Menu & Status Ketersediaan Stok)
CREATE TABLE IF NOT EXISTS menus (
  id UUID PRIMARY KEY,
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
  station_id UUID REFERENCES stations(id) ON DELETE SET NULL,
  name VARCHAR(120) NOT NULL,
  description TEXT DEFAULT '',
  category VARCHAR(60) NOT NULL DEFAULT 'Makanan Utama',
  price INT NOT NULL CHECK (price >= 0),
  prep_minutes INT NOT NULL DEFAULT 8,
  image_url TEXT,
  is_available BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 5. Tables (Meja Dine-In & Token QR Unik)
CREATE TABLE IF NOT EXISTS tables (
  id UUID PRIMARY KEY,
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
  table_number VARCHAR(20) NOT NULL,
  table_label VARCHAR(40) NOT NULL,
  table_token VARCHAR(80) UNIQUE NOT NULL,
  capacity INT NOT NULL DEFAULT 4,
  is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- 6. Orders (Pesanan Dine-In / POS — Tanpa Pajak PB1/PPN)
CREATE TABLE IF NOT EXISTS orders (
  id UUID PRIMARY KEY,
  tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
  table_id UUID REFERENCES tables(id) ON DELETE SET NULL,
  order_number VARCHAR(32) UNIQUE NOT NULL,
  invoice_number VARCHAR(64),
  customer_name VARCHAR(100) NOT NULL,
  table_label VARCHAR(40) NOT NULL DEFAULT 'Dine-In',
  payment_method VARCHAR(24) NOT NULL CHECK (payment_method IN ('QRIS', 'CASHIER')),
  payment_status VARCHAR(24) NOT NULL DEFAULT 'UNPAID' CHECK (payment_status IN ('UNPAID', 'PAID', 'CANCELLED')),
  status VARCHAR(24) NOT NULL DEFAULT 'PENDING_PAYMENT' CHECK (status IN ('PENDING_PAYMENT', 'QUEUED', 'COOKING', 'READY', 'COMPLETED')),
  total_amount INT NOT NULL CHECK (total_amount >= 0),
  estimated_wait_minutes INT NOT NULL DEFAULT 0,
  qris_payload TEXT,
  station_summary TEXT DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 7. Order Items (Detail Item per Pesanan + Status Check-Off Koki)
CREATE TABLE IF NOT EXISTS order_items (
  id UUID PRIMARY KEY,
  order_id UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  menu_id UUID REFERENCES menus(id) ON DELETE SET NULL,
  station_id UUID REFERENCES stations(id) ON DELETE SET NULL,
  menu_name VARCHAR(120) NOT NULL,
  quantity INT NOT NULL CHECK (quantity > 0),
  unit_price INT NOT NULL CHECK (unit_price >= 0),
  line_total INT NOT NULL CHECK (line_total >= 0),
  note TEXT,
  is_completed BOOLEAN NOT NULL DEFAULT FALSE,
  status VARCHAR(24) NOT NULL DEFAULT 'QUEUED' CHECK (status IN ('QUEUED', 'COOKING', 'COMPLETED'))
);

-- Indexes untuk performa query multi-tenant
CREATE INDEX IF NOT EXISTS idx_users_tenant_id ON users(tenant_id);
CREATE INDEX IF NOT EXISTS idx_stations_tenant_id ON stations(tenant_id);
CREATE INDEX IF NOT EXISTS idx_menus_tenant_available ON menus(tenant_id, is_available);
CREATE INDEX IF NOT EXISTS idx_tables_token ON tables(table_token);
CREATE INDEX IF NOT EXISTS idx_orders_tenant_status ON orders(tenant_id, status);
CREATE INDEX IF NOT EXISTS idx_order_items_order_id ON order_items(order_id);

-- =============================================================================
-- Seed Data Awal (Idempoten dengan ON CONFLICT DO NOTHING)
-- Outlet: KS-8616 — Tellcome F&B Outlet
-- =============================================================================

INSERT INTO tenants (id, store_code, outlet_name, email, address, is_active)
VALUES (
  '11111111-1111-4111-8111-111111118616',
  'KS-8616',
  'Tellcome F&B Outlet',
  'outlet@tellcome.id',
  'Jl. Telekomunikasi No. 1, Bandung',
  TRUE
)
ON CONFLICT (id) DO NOTHING;

-- Staf dengan PIN 4 digit
INSERT INTO users (id, tenant_id, name, role, pin_code, is_active)
VALUES
  ('21111111-1111-4111-8111-111111110001', '11111111-1111-4111-8111-111111118616', 'Kepala Koki', 'HEAD_CHEF', '1234', TRUE),
  ('21111111-1111-4111-8111-111111110002', '11111111-1111-4111-8111-111111118616', 'Koki Shift', 'CHEF', '2345', TRUE),
  ('21111111-1111-4111-8111-111111110003', '11111111-1111-4111-8111-111111118616', 'Kasir POS', 'CASHIER', '3456', TRUE),
  ('21111111-1111-4111-8111-111111110004', '11111111-1111-4111-8111-111111118616', 'Pemilik Outlet', 'OWNER', '9999', TRUE)
ON CONFLICT (id) DO NOTHING;

-- Stasiun Dapur (ST-01, ST-02, ST-03)
INSERT INTO stations (id, tenant_id, code, name, avg_prep_minutes, is_active)
VALUES
  ('31111111-1111-4111-8111-111111110001', '11111111-1111-4111-8111-111111118616', 'ST-01', 'Wok', 8, TRUE),
  ('31111111-1111-4111-8111-111111110002', '11111111-1111-4111-8111-111111118616', 'ST-02', 'Grill & Fryer', 12, TRUE),
  ('31111111-1111-4111-8111-111111110003', '11111111-1111-4111-8111-111111118616', 'ST-03', 'Bar', 4, TRUE)
ON CONFLICT (id) DO NOTHING;

-- Meja Dine-In (qr-ks8616-m01 s/d qr-ks8616-m04)
INSERT INTO tables (id, tenant_id, table_number, table_label, table_token, capacity, is_active)
VALUES
  ('41111111-1111-4111-8111-111111110001', '11111111-1111-4111-8111-111111118616', '01', 'Meja 01', 'qr-ks8616-m01', 4, TRUE),
  ('41111111-1111-4111-8111-111111110002', '11111111-1111-4111-8111-111111118616', '02', 'Meja 02', 'qr-ks8616-m02', 4, TRUE),
  ('41111111-1111-4111-8111-111111110003', '11111111-1111-4111-8111-111111118616', '03', 'Meja 03', 'qr-ks8616-m03', 4, TRUE),
  ('41111111-1111-4111-8111-111111110004', '11111111-1111-4111-8111-111111118616', '04', 'Meja 04', 'qr-ks8616-m04', 4, TRUE)
ON CONFLICT (id) DO NOTHING;

-- Daftar Menu Awal (Tanpa Pajak PB1/PPN)
INSERT INTO menus (id, tenant_id, station_id, name, description, category, price, prep_minutes, image_url, is_available)
VALUES
  (
    '51111111-1111-4111-8111-111111110001',
    '11111111-1111-4111-8111-111111118616',
    '31111111-1111-4111-8111-111111110001',
    'Nasi Goreng Spesial',
    'Nasi goreng bumbu rempah spesial dengan telur mata sapi, acar, dan kerupuk udang.',
    'Makanan Utama',
    28000,
    8,
    NULL,
    TRUE
  ),
  (
    '51111111-1111-4111-8111-111111110002',
    '11111111-1111-4111-8111-111111118616',
    '31111111-1111-4111-8111-111111110002',
    'Iga Bakar Madu',
    'Iga sapi panggang olesan madu dan rempah pilihan lengkap dengan kuah kaldu.',
    'Makanan Utama',
    45000,
    12,
    NULL,
    TRUE
  ),
  (
    '51111111-1111-4111-8111-111111110003',
    '11111111-1111-4111-8111-111111118616',
    '31111111-1111-4111-8111-111111110002',
    'Ayam Goreng Lengkuas',
    'Ayam kampung ungkep rempah lengkuas gurih dengan serundeng dan sambal terasi.',
    'Makanan Utama',
    32000,
    12,
    NULL,
    FALSE
  ),
  (
    '51111111-1111-4111-8111-111111110004',
    '11111111-1111-4111-8111-111111118616',
    '31111111-1111-4111-8111-111111110003',
    'Es Kopi Susu Aren',
    'Espresso biji Arabika dengan susu segar dingin dan gula aren organik.',
    'Minuman',
    18000,
    4,
    NULL,
    TRUE
  ),
  (
    '51111111-1111-4111-8111-111111110005',
    '11111111-1111-4111-8111-111111118616',
    '31111111-1111-4111-8111-111111110002',
    'Tahu Tempe Mendoan',
    'Camilan hangat tahu dan tempe mendoan renyah dengan sambal kecap rawit.',
    'Camilan',
    16000,
    6,
    NULL,
    TRUE
  )
ON CONFLICT (id) DO NOTHING;
