const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');

const { createApp } = require('../src/app');
const {
  convertStaticQrisToDynamic,
  inspectStaticQris,
} = require('../src/services/balancingEngine');

function createMockDb() {
  const tenantId = '11111111-1111-4111-8111-111111118616';
  const state = {
    tenants: [
      {
        id: tenantId,
        store_code: 'KS-8616',
        outlet_name: 'Tellcome F&B Outlet',
        email: 'outlet@tellcome.id',
        address: 'Jl. Telekomunikasi No. 1, Bandung',
        is_active: true,
      },
    ],
    users: [
      {
        id: '21111111-1111-4111-8111-111111110001',
        tenant_id: tenantId,
        name: 'Kepala Koki',
        role: 'HEAD_CHEF',
        pin_code: '1234',
        is_active: true,
      },
    ],
    stations: [
      {
        id: '31111111-1111-4111-8111-111111110001',
        tenant_id: tenantId,
        code: 'ST-01',
        name: 'Wok',
        avg_prep_minutes: 8,
        is_active: true,
      },
      {
        id: '31111111-1111-4111-8111-111111110002',
        tenant_id: tenantId,
        code: 'ST-02',
        name: 'Grill & Fryer',
        avg_prep_minutes: 12,
        is_active: true,
      },
      {
        id: '31111111-1111-4111-8111-111111110003',
        tenant_id: tenantId,
        code: 'ST-03',
        name: 'Bar',
        avg_prep_minutes: 4,
        is_active: true,
      },
    ],
    tables: [
      {
        id: '41111111-1111-4111-8111-111111110004',
        tenant_id: tenantId,
        table_number: '04',
        table_label: 'Meja 04',
        table_token: 'qr-ks8616-m04',
        is_active: true,
      },
    ],
    menus: [
      {
        id: '51111111-1111-4111-8111-111111110001',
        tenant_id: tenantId,
        station_id: '31111111-1111-4111-8111-111111110001',
        name: 'Nasi Goreng Spesial',
        description: 'Nasi goreng rempah',
        category: 'Makanan Utama',
        price: 28000,
        prep_minutes: 8,
        image_url: null,
        is_available: true,
      },
      {
        id: '51111111-1111-4111-8111-111111110003',
        tenant_id: tenantId,
        station_id: '31111111-1111-4111-8111-111111110002',
        name: 'Ayam Goreng Lengkuas',
        description: 'Ayam ungkep lengkuas',
        category: 'Makanan Utama',
        price: 32000,
        prep_minutes: 12,
        image_url: null,
        is_available: false,
      },
      {
        id: '51111111-1111-4111-8111-111111110004',
        tenant_id: tenantId,
        station_id: '31111111-1111-4111-8111-111111110003',
        name: 'Es Kopi Susu Aren',
        description: 'Es kopi susu gula aren',
        category: 'Minuman',
        price: 18000,
        prep_minutes: 4,
        image_url: null,
        is_available: true,
      },
    ],
    orders: [],
    orderItems: [],
  };

  async function query(sql, params = []) {
    const s = sql.replace(/\s+/g, ' ').trim();

    if (s === 'SELECT 1') return { rows: [{ '?column?': 1 }] };
    if (s === 'BEGIN' || s === 'COMMIT' || s === 'ROLLBACK') return { rows: [] };

    if (s.includes('FROM tables tb JOIN tenants t')) {
      const [storeCode, tableToken] = params;
      const tb = state.tables.find(
        (x) => x.table_token.toLowerCase() === tableToken.toLowerCase()
      );
      const t =
        tb &&
        state.tenants.find(
          (x) =>
            x.id === tb.tenant_id &&
            x.store_code.toLowerCase() === storeCode.toLowerCase()
        );
      if (!t || !tb) return { rows: [] };
      return {
        rows: [
          {
            tenant_id: t.id,
            store_code: t.store_code,
            outlet_name: t.outlet_name,
            email: t.email,
            address: t.address,
            table_id: tb.id,
            table_number: tb.table_number,
            table_label: tb.table_label,
            table_token: tb.table_token,
          },
        ],
      };
    }

    if (s.includes('COUNT(*) FILTER')) {
      const [tId] = params;
      const queued_count = state.orders.filter(
        (o) => o.tenant_id === tId && o.status === 'QUEUED'
      ).length;
      const cooking_count = state.orders.filter(
        (o) => o.tenant_id === tId && o.status === 'COOKING'
      ).length;
      return { rows: [{ queued_count, cooking_count }] };
    }

    if (s.includes('SELECT COUNT(*)::int AS active_stations FROM stations')) {
      const [tId] = params;
      return {
        rows: [
          {
            active_stations: state.stations.filter((st) => st.tenant_id === tId)
              .length,
          },
        ],
      };
    }

    if (s.includes('FROM menus m LEFT JOIN stations s') && !s.includes('ANY(')) {
      const rows = (params[0]
        ? state.menus.filter((m) => m.tenant_id === params[0])
        : state.menus
      ).map((m) => {
        const st = state.stations.find((x) => x.id === m.station_id);
        return {
          ...m,
          station_code: st?.code || '',
          station_name: st?.name || '',
        };
      });
      return { rows };
    }

    if (s.includes('FROM tenants WHERE id = $1')) {
      return { rows: state.tenants.filter((t) => t.id === params[0]) };
    }

    if (s.includes('FROM tables WHERE tenant_id = $1 AND LOWER(table_token)')) {
      return {
        rows: state.tables.filter(
          (tb) =>
            tb.tenant_id === params[0] &&
            tb.table_token.toLowerCase() === params[1].toLowerCase()
        ),
      };
    }

    if (s.includes('FROM menus m LEFT JOIN stations s') && s.includes('ANY(')) {
      const [tId, ids] = params;
      const rows = state.menus
        .filter((m) => m.tenant_id === tId && ids.includes(m.id))
        .map((m) => {
          const st = state.stations.find((x) => x.id === m.station_id);
          return {
            ...m,
            station_code: st?.code || '',
            station_name: st?.name || '',
          };
        });
      return { rows };
    }

    if (s.startsWith('INSERT INTO orders')) {
      const [
        id,
        tenant_id,
        table_id,
        order_number,
        invoice_number,
        customer_name,
        table_label,
        payment_method,
        total_amount,
        estimated_wait_minutes,
        qris_payload,
        station_summary,
        order_source,
      ] = params;
      const row = {
        id,
        tenant_id,
        table_id,
        order_number,
        invoice_number,
        customer_name,
        table_label,
        payment_method,
        payment_status: 'UNPAID',
        status: 'PENDING_PAYMENT',
        total_amount,
        estimated_wait_minutes,
        qris_payload,
        station_summary,
        order_source: order_source || 'QR',
        payment_reference: '',
        payment_settled_at: null,
        created_at: new Date().toISOString(),
        updated_at: new Date().toISOString(),
      };
      state.orders.push(row);
      return { rows: [row] };
    }

    if (s.startsWith('INSERT INTO order_items')) {
      const [
        id,
        order_id,
        menu_id,
        station_id,
        menu_name,
        quantity,
        unit_price,
        line_total,
        note,
      ] = params;
      const row = {
        id,
        order_id,
        menu_id,
        station_id,
        menu_name,
        quantity,
        unit_price,
        line_total,
        note,
        is_completed: false,
        status: 'QUEUED',
      };
      state.orderItems.push(row);
      return { rows: [row] };
    }

    if (s.includes('SELECT * FROM orders WHERE')) {
      const key = params[0];
      const found = state.orders.find(
        (o) => o.id === key || o.order_number === key
      );
      return { rows: found ? [found] : [] };
    }

    if (s.includes('FROM orders o')) {
      let rows = [...state.orders];
      if (params[0]) {
        rows = rows.filter((o) => o.tenant_id === params[0]);
      }
      return { rows };
    }

    if (s.includes('FROM order_items oi LEFT JOIN stations s')) {
      const orderIds = Array.isArray(params[0]) ? params[0] : [params[0]];
      const rows = state.orderItems
        .filter((oi) => orderIds.includes(oi.order_id))
        .map((oi) => {
          const st = state.stations.find((x) => x.id === oi.station_id);
          const mn = state.menus.find((x) => x.id === oi.menu_id);
          return {
            ...oi,
            station_code: st?.code || '',
            station_name: st?.name || '',
            menu_category: mn?.category || '',
          };
        });
      return { rows };
    }

    if (s.startsWith("UPDATE orders SET status = $1, payment_status = 'PAID', payment_reference = $2")) {
      const [status, paymentRef, id] = params;
      const o = state.orders.find((x) => x.id === id);
      if (o) {
        o.status = status;
        o.payment_status = 'PAID';
        o.payment_reference = paymentRef;
        o.payment_settled_at = new Date().toISOString();
        o.updated_at = new Date().toISOString();
      }
      return { rows: o ? [o] : [] };
    }

    if (s.startsWith('UPDATE orders SET status = $1')) {
      const [status, paymentStatus, id] = params;
      const o = state.orders.find((x) => x.id === id);
      if (o) {
        o.status = status;
        o.payment_status = paymentStatus;
        if (paymentStatus === 'PAID' && !o.payment_settled_at) {
          o.payment_settled_at = new Date().toISOString();
        }
        o.updated_at = new Date().toISOString();
      }
      return { rows: o ? [o] : [] };
    }

    if (s.startsWith('UPDATE order_items')) {
      return { rows: [] };
    }

    if (s.startsWith('UPDATE menus SET is_available = $1')) {
      const [isAvail, id] = params;
      const m = state.menus.find((x) => x.id === id);
      if (!m) return { rows: [] };
      m.is_available = isAvail;
      return { rows: [m] };
    }

    if (s.includes('FROM tenants WHERE (LOWER(store_code)')) {
      const [input] = params;
      return {
        rows: state.tenants.filter(
          (t) =>
            t.store_code.toLowerCase() === input.toLowerCase() ||
            t.email.toLowerCase() === input.toLowerCase()
        ),
      };
    }

    if (s.includes('FROM users WHERE tenant_id = $1 AND pin_code = $2')) {
      const [tId, pin] = params;
      return {
        rows: state.users.filter(
          (u) => u.tenant_id === tId && u.pin_code === pin
        ),
      };
    }

    if (s.includes('FROM stations WHERE tenant_id = $1')) {
      return { rows: state.stations.filter((st) => st.tenant_id === params[0]) };
    }

    if (s.includes('SELECT id FROM tenants WHERE LOWER(email) = LOWER($1)')) {
      return {
        rows: state.tenants.filter(
          (t) => t.email.toLowerCase() === String(params[0]).toLowerCase()
        ),
      };
    }

    if (s.includes('SELECT id FROM tenants WHERE store_code = $1')) {
      return {
        rows: state.tenants.filter((t) => t.store_code === params[0]),
      };
    }

    if (s.includes('FROM tenants WHERE LOWER(email) = LOWER($1) AND is_active = TRUE')) {
      return {
        rows: state.tenants.filter(
          (t) =>
            t.email.toLowerCase() === String(params[0]).toLowerCase() &&
            t.is_active
        ),
      };
    }

    if (s.includes('FROM tenants WHERE id = $1 AND is_active = TRUE')) {
      return {
        rows: state.tenants.filter((t) => t.id === params[0] && t.is_active),
      };
    }

    if (s.startsWith('INSERT INTO tenants')) {
      const [
        id,
        store_code,
        outlet_name,
        business_type,
        owner_name,
        phone,
        city,
        email,
        password_hash,
        address,
        bank_name,
        bank_account_number,
        bank_account_holder,
        qris_merchant_id,
        qris_static_payload,
      ] = params;
      state.tenants.push({
        id,
        store_code,
        outlet_name,
        business_type,
        owner_name,
        phone,
        city,
        email,
        password_hash,
        address,
        bank_name: bank_name || '',
        bank_account_number: bank_account_number || '',
        bank_account_holder: bank_account_holder || '',
        qris_merchant_id: qris_merchant_id || '',
        qris_static_payload: qris_static_payload || '',
        currency: 'IDR',
        timezone: 'Asia/Jakarta',
        is_active: true,
      });
      return { rows: [] };
    }

    if (s.startsWith('UPDATE tenants SET')) {
      const [
        outlet_name,
        business_type,
        owner_name,
        phone,
        city,
        address,
        bank_name,
        bank_account_number,
        bank_account_holder,
        qris_merchant_id,
        qris_static_payload,
        id,
      ] = params;
      const t = state.tenants.find((x) => x.id === id);
      if (!t) return { rows: [] };
      if (outlet_name != null) t.outlet_name = outlet_name;
      if (business_type != null) t.business_type = business_type;
      if (owner_name != null) t.owner_name = owner_name;
      if (phone != null) t.phone = phone;
      if (city != null) t.city = city;
      if (address != null) t.address = address;
      if (bank_name != null) t.bank_name = bank_name;
      if (bank_account_number != null) t.bank_account_number = bank_account_number;
      if (bank_account_holder != null) t.bank_account_holder = bank_account_holder;
      if (qris_merchant_id != null) t.qris_merchant_id = qris_merchant_id;
      if (qris_static_payload != null) t.qris_static_payload = qris_static_payload;
      return { rows: [t] };
    }

    if (s.startsWith('INSERT INTO users') && params.length === 6) {
      const [id, tenant_id, name, email, password_hash, pin_code] = params;
      const u = {
        id,
        tenant_id,
        name,
        email,
        password_hash,
        role: 'OWNER',
        pin_code,
        is_active: true,
      };
      state.users.push(u);
      return { rows: [u] };
    }

    if (s.startsWith('INSERT INTO users') && params.length === 5) {
      const [id, tenant_id, name, role, pin_code] = params;
      const u = {
        id,
        tenant_id,
        name,
        email: null,
        role,
        pin_code,
        is_active: true,
        created_at: new Date().toISOString(),
      };
      state.users.push(u);
      return { rows: [u] };
    }

    if (s.includes('FROM users WHERE tenant_id = $1 AND is_active = TRUE')) {
      return {
        rows: state.users.filter((u) => u.tenant_id === params[0] && u.is_active),
      };
    }

    if (s.startsWith('INSERT INTO stations')) {
      const [id, tenant_id, code, name, avg_prep_minutes] = params;
      const st = { id, tenant_id, code, name, avg_prep_minutes, is_active: true };
      state.stations.push(st);
      return { rows: [st] };
    }

    if (s.startsWith('INSERT INTO tables')) {
      const [id, tenant_id, table_number, table_label, table_token] = params;
      const tb = {
        id,
        tenant_id,
        table_number,
        table_label,
        table_token,
        capacity: params[5] || 4,
        is_active: true,
      };
      state.tables.push(tb);
      return { rows: [tb] };
    }

    throw new Error(`Unhandled mock query: ${s}`);
  }

  return {
    state,
    query,
    getClient: async () => ({
      query,
      release: () => {},
    }),
  };
}

function createSpySocketManager() {
  const events = [];
  return {
    events,
    emitOrderCreated(tenantId, payload) {
      events.push({ type: 'order:created', tenantId, payload });
    },
    emitOrderStatusUpdated(tenantId, orderId, payload, opts) {
      events.push({ type: 'order:status_updated', tenantId, orderId, payload, opts });
    },
    emitMenuStockChanged(tenantId, payload) {
      events.push({ type: 'menu:stock_changed', tenantId, payload });
    },
  };
}

test('schema.sql defines all 7 relational tables and KS-8616 seed data', () => {
  const sql = fs.readFileSync(
    path.resolve(__dirname, '../schema.sql'),
    'utf8'
  );
  for (const table of [
    'tenants',
    'users',
    'stations',
    'menus',
    'tables',
    'orders',
    'order_items',
  ]) {
    assert.match(sql, new RegExp(`CREATE TABLE IF NOT EXISTS ${table}\\b`));
  }
  assert.match(sql, /KS-8616/);
  assert.match(sql, /Tellcome F&B Outlet/);
  assert.match(sql, /qr-ks8616-m01/);
  assert.match(sql, /qr-ks8616-m04/);
});

test('REST API endpoints, CORS, Pay-First without tax, Balancing Engine, and Socket events', async () => {
  const db = createMockDb();
  const socketManager = createSpySocketManager();
  const { app } = createApp({ db, socketManager });

  const server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, resolve));
  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;

  try {
    // 1. CORS & Outlet-Table lookup
    const tableRes = await fetch(
      `${baseUrl}/api/public/outlet-table/KS-8616/qr-ks8616-m04`
    );
    assert.equal(tableRes.status, 200);
    assert.equal(tableRes.headers.get('access-control-allow-origin'), '*');
    const tableJson = await tableRes.json();
    assert.equal(tableJson.outlet_name, 'Tellcome F&B Outlet');
    assert.equal(tableJson.table_label, 'Meja 04');
    const tenantId = tableJson.tenant_id;

    // 404 for unknown table
    const badTableRes = await fetch(
      `${baseUrl}/api/public/outlet-table/KS-8616/unknown`
    );
    assert.equal(badTableRes.status, 404);

    // 2. GET /api/public/menus?tenant_id=...
    const menusRes = await fetch(
      `${baseUrl}/api/public/menus?tenant_id=${tenantId}`
    );
    assert.equal(menusRes.status, 200);
    const menusJson = await menusRes.json();
    assert.equal(menusJson.menus.length, 3);
    assert.ok(menusJson.categories.includes('Makanan Utama'));

    // 3. Reject out-of-stock item on POST /api/public/orders
    const oosRes = await fetch(`${baseUrl}/api/public/orders`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        tenant_id: tenantId,
        customer_name: 'Pelanggan',
        payment_method: 'QRIS',
        items: [
          { menu_id: '51111111-1111-4111-8111-111111110003', quantity: 1 },
        ],
      }),
    });
    assert.equal(oosRes.status, 409);

    // 4. POST /api/public/orders (2x 28.000 + 1x 18.000 = 74.000, NO TAX)
    const createOrderRes = await fetch(`${baseUrl}/api/public/orders`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        tenant_id: tenantId,
        table_token: 'qr-ks8616-m04',
        customer_name: 'Budi',
        payment_method: 'QRIS',
        items: [
          {
            menu_id: '51111111-1111-4111-8111-111111110001',
            quantity: 2,
            note: 'Pedas sedang',
          },
          {
            menu_id: '51111111-1111-4111-8111-111111110004',
            quantity: 1,
            note: 'Less sugar',
          },
        ],
      }),
    });
    assert.equal(createOrderRes.status, 201);
    const createdOrder = await createOrderRes.json();
    assert.equal(createdOrder.total_amount, 74000);
    assert.equal(createdOrder.status, 'PENDING_PAYMENT');
    assert.equal(createdOrder.estimated_wait_minutes, 8);
    assert.ok(createdOrder.qris_payload);
    assert.ok(createdOrder.merchant_bank);
    // Pesanan QRIS tidak masuk antrean verifikasi manual kasir — menunggu webhook/auto-settlement rekening toko
    assert.equal(socketManager.events.length, 0);

    // 5. Webhook/Auto-settlement QRIS ke rekening toko -> otomatis PAID, masuk POS & KDS tanpa kasir!
    const listOrdersRes = await fetch(`${baseUrl}/api/orders`, {
      headers: { 'X-Tenant-ID': tenantId },
    });
    assert.equal(listOrdersRes.status, 200);
    const listedOrders = await listOrdersRes.json();
    assert.equal(listedOrders.length, 1);

    const webhookRes = await fetch(`${baseUrl}/api/payments/qris/webhook`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        order_id: createdOrder.id,
        status: 'SETTLED',
        payment_reference: 'BCA-QRIS-9901',
      }),
    });
    assert.equal(webhookRes.status, 200);
    const webhookJson = await webhookRes.json();
    assert.equal(webhookJson.auto_settled, true);
    assert.equal(webhookJson.order.status, 'QUEUED');
    assert.equal(webhookJson.order.payment_status, 'PAID');
    assert.equal(socketManager.events[0].type, 'order:status_updated');
    assert.equal(socketManager.events[0].opts.notifyNewKdsTicket, true);

    // 6. PATCH /api/menus/:id/stock -> emits menu:stock_changed
    const stockRes = await fetch(
      `${baseUrl}/api/menus/51111111-1111-4111-8111-111111110001/stock`,
      {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ is_available: false }),
      }
    );
    assert.equal(stockRes.status, 200);
    const stockJson = await stockRes.json();
    assert.equal(stockJson.is_available, false);
    assert.equal(socketManager.events[1].type, 'menu:stock_changed');

    // 7. POST /api/auth/device-login
    const loginRes = await fetch(`${baseUrl}/api/auth/device-login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ storeCodeOrEmail: 'KS-8616', pin: '1234' }),
    });
    assert.equal(loginRes.status, 200);
    const loginJson = await loginRes.json();
    assert.equal(loginJson.outlet.outlet_name, 'Tellcome F&B Outlet');
    assert.equal(loginJson.stations.length, 3);

    // 8. Multi-Tenant SaaS: POST /api/auth/register -> new company onboarding
    const regRes = await fetch(`${baseUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        outlet_name: 'Kopi Nusantara Bistro',
        business_type: 'Kafe & Coffee Shop',
        owner_name: 'Dimas Pratama',
        email: 'owner@kopinusantara.id',
        password: 'password123',
        phone: '081234567890',
        city: 'Jakarta Selatan',
        address: 'Jl. Senopati No. 88',
        pin_code: '4321',
        initial_table_count: 3,
      }),
    });
    assert.equal(regRes.status, 201);
    const regJson = await regRes.json();
    assert.equal(regJson.outlet.outlet_name, 'Kopi Nusantara Bistro');
    assert.ok(regJson.outlet.store_code);
    assert.equal(regJson.tables.length, 3);
    assert.equal(regJson.stations.length, 2);

    // 9. Duplicate email rejected with 409
    const dupRes = await fetch(`${baseUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        outlet_name: 'Duplicate Cafe',
        owner_name: 'Other',
        email: 'owner@kopinusantara.id',
        password: 'password123',
        pin_code: '1111',
      }),
    });
    assert.equal(dupRes.status, 409);

    // 10. POST /api/auth/login with email & password
    const emailLoginRes = await fetch(`${baseUrl}/api/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'owner@kopinusantara.id',
        password: 'password123',
      }),
    });
    assert.equal(emailLoginRes.status, 200);
    const emailLoginJson = await emailLoginRes.json();
    assert.equal(emailLoginJson.tenant_id, regJson.tenant_id);

    // 11. POST /api/staff & PIN device-login for the newly created cashier
    const addStaffRes = await fetch(`${baseUrl}/api/staff`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Tenant-ID': regJson.tenant_id,
      },
      body: JSON.stringify({
        name: 'Rina Kasir',
        role: 'CASHIER',
        pin_code: '5678',
      }),
    });
    assert.equal(addStaffRes.status, 201);

    const pinShiftRes = await fetch(`${baseUrl}/api/auth/device-login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        storeCodeOrEmail: regJson.outlet.store_code,
        pin: '5678',
      }),
    });
    assert.equal(pinShiftRes.status, 200);
    const pinShiftJson = await pinShiftRes.json();
    assert.equal(pinShiftJson.user.name, 'Rina Kasir');
    assert.equal(pinShiftJson.user.role, 'CASHIER');

    // 12. EMVCo Static QRIS -> Dynamic QRIS converter injects Tag 54 amount & valid CRC-16
    const sampleStaticBase =
      '00020101021126570011ID.DANA.WWW011893600915312345678902091234567890303UMI51440014ID.CO.QRIS.WWW0215ID10203040506070303UMI5204581253033605802ID5910KOPI SENJA6007BANDUNG6304';
    const convertedZero = convertStaticQrisToDynamic(sampleStaticBase + '0000', 0);
    const inspectedStatic = inspectStaticQris(convertedZero);
    assert.equal(inspectedStatic.is_valid, true);
    assert.equal(inspectedStatic.merchant_name, 'KOPI SENJA');
    assert.equal(inspectedStatic.merchant_city, 'BANDUNG');
    assert.equal(inspectedStatic.nmid, 'ID1020304050607');

    const dynamic74k = convertStaticQrisToDynamic(convertedZero, 74000);
    assert.ok(dynamic74k.includes('010212')); // Dynamic indicator
    assert.ok(dynamic74k.includes('5405740005802ID')); // Tag 54 exact nominal before 5802ID
    assert.equal(inspectStaticQris(dynamic74k).is_valid, true); // Fresh valid CRC-16
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});
