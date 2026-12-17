const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('http');

const { createApp } = require('../src/app');
const {
  convertStaticQrisToDynamic,
  inspectStaticQris,
} = require('../src/services/balancingEngine');

function createBlackBoxMockDb() {
  const tenantA = '11111111-1111-4111-8111-111111118616';
  const tenantB = '22222222-2222-4222-8222-222222229999';

  const sampleValidStaticQris = convertStaticQrisToDynamic(
    '00020101021126570011ID.DANA.WWW011893600915312345678902091234567890303UMI51440014ID.CO.QRIS.WWW0215ID10203040506070303UMI5204581253033605802ID5910KOPI SENJA6007BANDUNG63040000',
    0
  );

  const state = {
    tenants: [
      {
        id: tenantA,
        store_code: 'KS-8616',
        outlet_name: 'Tellcome Street Coffee',
        business_type: 'Kafe & Coffee Shop',
        owner_name: 'Pemilik A',
        phone: '081200008616',
        city: 'Bandung',
        email: 'outlet@tellcome.id',
        password_hash: null,
        address: 'Jl. Telekomunikasi No. 1',
        currency: 'IDR',
        timezone: 'Asia/Jakarta',
        bank_name: 'BCA',
        bank_account_number: '8840219988',
        bank_account_holder: 'KOPI SENJA',
        qris_merchant_id: 'ID1020304050607',
        qris_static_payload: sampleValidStaticQris,
        is_active: true,
      },
      {
        id: tenantB,
        store_code: 'OT-9999',
        outlet_name: 'Resto Tetangga',
        business_type: 'Restoran',
        owner_name: 'Pemilik B',
        phone: '081299999999',
        city: 'Jakarta',
        email: 'owner@tetangga.id',
        password_hash: null,
        address: 'Jl. Sudirman',
        currency: 'IDR',
        timezone: 'Asia/Jakarta',
        bank_name: '',
        bank_account_number: '',
        bank_account_holder: '',
        qris_merchant_id: '',
        qris_static_payload: '',
        is_active: true,
      },
    ],
    users: [
      {
        id: '21111111-1111-4111-8111-111111110001',
        tenant_id: tenantA,
        name: 'Kasir Shift 1',
        email: 'kasir@tellcome.id',
        role: 'CASHIER',
        pin_code: '1234',
        is_active: true,
      },
    ],
    stations: [
      {
        id: '31111111-1111-4111-8111-111111110001',
        tenant_id: tenantA,
        code: 'ST-01',
        name: 'Wok & Tumis',
        avg_prep_minutes: 8,
        is_active: true,
      },
      {
        id: '31111111-1111-4111-8111-111111110002',
        tenant_id: tenantA,
        code: 'ST-02',
        name: 'Panggangan',
        avg_prep_minutes: 12,
        is_active: true,
      },
      {
        id: '31111111-1111-4111-8111-111111110003',
        tenant_id: tenantA,
        code: 'ST-03',
        name: 'Bar & Minuman',
        avg_prep_minutes: 4,
        is_active: true,
      },
    ],
    tables: [
      {
        id: '41111111-1111-4111-8111-111111110001',
        tenant_id: tenantA,
        table_number: '01',
        table_label: 'Meja 01',
        table_token: 'qr-ks8616-m01',
        capacity: 4,
        is_active: true,
      },
    ],
    menus: [
      {
        id: '51111111-1111-4111-8111-111111110001',
        tenant_id: tenantA,
        station_id: '31111111-1111-4111-8111-111111110001',
        name: 'Nasi Goreng Spesial',
        category: 'Makanan Utama',
        price: 28000,
        prep_minutes: 8,
        is_available: true,
      },
      {
        id: '51111111-1111-4111-8111-111111110002',
        tenant_id: tenantA,
        station_id: '31111111-1111-4111-8111-111111110002',
        name: 'Ayam Goreng Lengkuas',
        category: 'Makanan Utama',
        price: 32000,
        prep_minutes: 12,
        is_available: false, // Sengaja HABIS untuk uji Black-Box negatif
      },
      {
        id: '51111111-1111-4111-8111-111111110003',
        tenant_id: tenantA,
        station_id: '31111111-1111-4111-8111-111111110003',
        name: 'Es Kopi Susu Aren',
        category: 'Minuman',
        price: 18000,
        prep_minutes: 4,
        is_available: true,
      },
    ],
    orders: [],
    orderItems: [],
  };

  async function query(sql, params = []) {
    const s = sql.replace(/\s+/g, ' ').trim();
    if (s === 'BEGIN' || s === 'COMMIT' || s === 'ROLLBACK') return { rows: [] };
    if (s === 'SELECT 1') return { rows: [{ '?column?': 1 }] };

    if (s.includes('FROM tables tb JOIN tenants t ON t.id = tb.tenant_id')) {
      const [code, tok] = params;
      const t = state.tenants.find(
        (x) => x.store_code.toLowerCase() === String(code).toLowerCase()
      );
      const tb =
        t &&
        state.tables.find(
          (x) =>
            x.tenant_id === t.id &&
            x.table_token.toLowerCase() === String(tok).toLowerCase()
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
            city: t.city,
            bank_name: t.bank_name,
            bank_account_number: t.bank_account_number,
            bank_account_holder: t.bank_account_holder,
            qris_merchant_id: t.qris_merchant_id,
            qris_static_payload: t.qris_static_payload,
            table_id: tb.id,
            table_number: tb.table_number,
            table_label: tb.table_label,
            table_token: tb.table_token,
          },
        ],
      };
    }

    if (s.includes('COUNT(*) FILTER')) {
      const tId = params[0];
      return {
        rows: [
          {
            queued_count: state.orders.filter(
              (o) => o.tenant_id === tId && o.status === 'QUEUED'
            ).length,
            cooking_count: state.orders.filter(
              (o) => o.tenant_id === tId && o.status === 'COOKING'
            ).length,
          },
        ],
      };
    }

    if (s.includes('SELECT COUNT(*)::int AS active_stations FROM stations')) {
      return {
        rows: [
          {
            active_stations: state.stations.filter(
              (st) => st.tenant_id === params[0] && st.is_active
            ).length,
          },
        ],
      };
    }

    if (s.includes('SELECT oi.station_id, COALESCE(SUM(oi.quantity), 0)::int')) {
      return { rows: [] };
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

    if (s.includes('FROM tenants WHERE (LOWER(store_code)')) {
      const input = String(params[0]).toLowerCase();
      return {
        rows: state.tenants.filter(
          (t) =>
            t.store_code.toLowerCase() === input ||
            t.email.toLowerCase() === input
        ),
      };
    }

    if (s.includes('FROM tenants WHERE id = $1')) {
      return { rows: state.tenants.filter((t) => t.id === params[0]) };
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

    if (s.startsWith('INSERT INTO users')) {
      const [id, tenant_id, name, email, password_hash, pin_code] = params;
      state.users.push({
        id,
        tenant_id,
        name,
        email,
        password_hash,
        role: 'OWNER',
        pin_code,
        is_active: true,
      });
      return { rows: [] };
    }

    if (s.includes('FROM users WHERE tenant_id = $1 AND pin_code = $2')) {
      return {
        rows: state.users.filter(
          (u) => u.tenant_id === params[0] && u.pin_code === params[1]
        ),
      };
    }

    if (s.includes('FROM users WHERE tenant_id = $1 AND is_active = TRUE')) {
      return {
        rows: state.users.filter((u) => u.tenant_id === params[0]),
      };
    }

    if (s.startsWith('INSERT INTO stations')) {
      const [id, tenant_id, code, name, avg_prep_minutes] = params;
      const row = { id, tenant_id, code, name, avg_prep_minutes, is_active: true };
      state.stations.push(row);
      return { rows: [row] };
    }

    if (s.includes('FROM stations WHERE tenant_id = $1')) {
      return {
        rows: state.stations.filter(
          (st) => st.tenant_id === params[0] && st.is_active
        ),
      };
    }

    if (s.startsWith('INSERT INTO tables')) {
      const [id, tenant_id, table_number, table_label, table_token] = params;
      const row = {
        id,
        tenant_id,
        table_number,
        table_label,
        table_token,
        capacity: 4,
        is_active: true,
      };
      state.tables.push(row);
      return { rows: [row] };
    }

    if (s.includes('FROM tables WHERE tenant_id = $1 AND LOWER(table_token)')) {
      return {
        rows: state.tables.filter(
          (tb) =>
            tb.tenant_id === params[0] &&
            tb.table_token.toLowerCase() === String(params[1]).toLowerCase()
        ),
      };
    }

    if (s.includes('FROM menus m LEFT JOIN stations s') && s.includes('ANY(')) {
      const [tId, ids] = params;
      return {
        rows: state.menus
          .filter((m) => m.tenant_id === tId && ids.includes(m.id))
          .map((m) => {
            const st = state.stations.find((x) => x.id === m.station_id);
            return {
              ...m,
              station_code: st?.code || '',
              station_name: st?.name || '',
            };
          }),
      };
    }

    if (s.includes('FROM menus m LEFT JOIN stations s')) {
      return {
        rows: state.menus
          .filter((m) => !params[0] || m.tenant_id === params[0])
          .map((m) => {
            const st = state.stations.find((x) => x.id === m.station_id);
            return {
              ...m,
              station_code: st?.code || '',
              station_name: st?.name || '',
            };
          }),
      };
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
      const found = state.orders.find(
        (o) =>
          (o.id === params[0] || o.order_number === params[0]) &&
          (!params[1] || o.tenant_id === params[1])
      );
      return { rows: found ? [found] : [] };
    }

    if (s.includes('FROM orders o')) {
      let rows = [...state.orders];
      if (params[0]) rows = rows.filter((o) => o.tenant_id === params[0]);
      if (s.includes("o.status IN ('QUEUED', 'COOKING')")) {
        rows = rows.filter(
          (o) => o.status === 'QUEUED' || o.status === 'COOKING'
        );
      }
      return { rows };
    }

    if (s.includes('FROM order_items oi LEFT JOIN stations s')) {
      const ids = Array.isArray(params[0]) ? params[0] : [params[0]];
      return {
        rows: state.orderItems
          .filter((oi) => ids.includes(oi.order_id))
          .map((oi) => {
            const st = state.stations.find((x) => x.id === oi.station_id);
            const mn = state.menus.find((x) => x.id === oi.menu_id);
            return {
              ...oi,
              station_code: st?.code || '',
              station_name: st?.name || '',
              menu_category: mn?.category || '',
            };
          }),
      };
    }

    if (
      s.startsWith(
        "UPDATE orders SET status = $1, payment_status = 'PAID', payment_reference = $2"
      )
    ) {
      const [status, ref, id] = params;
      const o = state.orders.find((x) => x.id === id);
      if (o) {
        o.status = status;
        o.payment_status = 'PAID';
        o.payment_reference = ref;
        o.payment_settled_at = new Date().toISOString();
      }
      return { rows: o ? [o] : [] };
    }

    if (s.startsWith("UPDATE orders SET status = 'COOKING'")) {
      const o = state.orders.find((x) => x.id === params[0]);
      if (o) o.status = 'COOKING';
      return { rows: o ? [o] : [] };
    }

    if (s.startsWith('UPDATE orders SET status = $1')) {
      const [status, payStatus, id] = params;
      const o = state.orders.find((x) => x.id === id);
      if (o) {
        o.status = status;
        o.payment_status = payStatus;
      }
      return { rows: o ? [o] : [] };
    }

    if (s.startsWith('UPDATE order_items SET is_completed = $1')) {
      const [isComp, st, itemId, orderId] = params;
      const oi = state.orderItems.find(
        (x) => x.id === itemId && x.order_id === orderId
      );
      if (oi) {
        oi.is_completed = isComp;
        oi.status = st;
      }
      return { rows: [] };
    }

    if (s.startsWith('UPDATE order_items SET is_completed = TRUE')) {
      for (const oi of state.orderItems) {
        if (oi.order_id === params[0]) {
          oi.is_completed = true;
          oi.status = 'COMPLETED';
        }
      }
      return { rows: [] };
    }

    if (s.startsWith("UPDATE order_items SET status = 'COOKING'")) {
      for (const oi of state.orderItems) {
        if (oi.order_id === params[0] && !oi.is_completed) {
          oi.status = 'COOKING';
        }
      }
      return { rows: [] };
    }

    throw new Error(`Unhandled Black-Box mock query: ${s}`);
  }

  return {
    tenantA,
    tenantB,
    sampleValidStaticQris,
    query,
    getClient: async () => ({ query, release: () => {} }),
  };
}

test('WBS 1.4.1 — Black-Box Functional Testing (Positive & Negative Input-Output Matrix)', async () => {
  const db = createBlackBoxMockDb();
  const emitted = [];
  const socketManager = {
    emitOrderCreated: (tId, p) => emitted.push({ type: 'order:created', tId, p }),
    emitOrderStatusUpdated: (tId, oId, p, opts) =>
      emitted.push({ type: 'order:status_updated', tId, oId, p, opts }),
    emitMenuStockChanged: (tId, p) =>
      emitted.push({ type: 'menu:stock_changed', tId, p }),
    emitStationLoadUpdated: () => {},
  };

  const { app } = createApp({ db, socketManager });
  const server = http.createServer(app);
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;

  try {
    // BB-01 (Negatif): Registrasi dengan PIN tidak 4 digit ditolak HTTP 400
    const badPinReg = await fetch(`${baseUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        outlet_name: 'Kafe Uji',
        owner_name: 'Rafi',
        email: 'rafi@kafeuji.id',
        password: 'password123',
        pin_code: '12',
      }),
    });
    assert.equal(badPinReg.status, 400);
    assert.equal((await badPinReg.json()).error, 'INVALID_PIN_FORMAT');

    // BB-02 (Positif): Registrasi Multi-Tenant valid -> HTTP 201 + Kode Toko unik
    const okReg = await fetch(`${baseUrl}/api/auth/register`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        outlet_name: 'Bistro Merdeka',
        owner_name: 'Sinta',
        email: 'sinta@bistromerdeka.id',
        password: 'password123',
        pin_code: '4455',
        initial_table_count: 2,
      }),
    });
    assert.equal(okReg.status, 201);
    const regData = await okReg.json();
    assert.ok(regData.outlet.store_code);

    // BB-03 (Negatif): Login password salah -> HTTP 401; PIN salah -> HTTP 401
    const badLogin = await fetch(`${baseUrl}/api/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email: 'sinta@bistromerdeka.id',
        password: 'wrongpassword',
      }),
    });
    assert.equal(badLogin.status, 401);

    const badPinLogin = await fetch(`${baseUrl}/api/auth/device-login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ storeCodeOrEmail: 'KS-8616', pin: '0000' }),
    });
    assert.equal(badPinLogin.status, 401);

    // BB-04 (Negatif): Scan QR Meja token tidak valid -> HTTP 404
    const badQrTable = await fetch(
      `${baseUrl}/api/public/outlet-table/KS-8616/token-palsu`
    );
    assert.equal(badQrTable.status, 404);

    // BB-05 (Positif): Scan QR Meja valid -> kembalikan profil outlet, meja, & merchant_bank
    const okQrTable = await fetch(
      `${baseUrl}/api/public/outlet-table/KS-8616/qr-ks8616-m01`
    );
    assert.equal(okQrTable.status, 200);
    const qrTableJson = await okQrTable.json();
    assert.equal(qrTableJson.table_label, 'Meja 01');
    assert.equal(qrTableJson.merchant_bank.qris_static_configured, true);

    // BB-06 (Negatif): Pesan menu berstatus HABIS -> ditolak HTTP 409 MENU_OUT_OF_STOCK
    const oosRes = await fetch(`${baseUrl}/api/public/orders`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        tenant_id: db.tenantA,
        table_token: 'qr-ks8616-m01',
        customer_name: 'Andi',
        payment_method: 'QRIS',
        items: [
          { menu_id: '51111111-1111-4111-8111-111111110002', quantity: 1 },
        ],
      }),
    });
    assert.equal(oosRes.status, 409);
    assert.equal((await oosRes.json()).error, 'MENU_OUT_OF_STOCK');

    // BB-07 (Positif): Pesanan campuran Makanan + Minuman QRIS -> 0% pajak + EMVCo Dynamic QRIS valid (Tag 54 = 74000)
    const mixedRes = await fetch(`${baseUrl}/api/public/orders`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        tenant_id: db.tenantA,
        table_token: 'qr-ks8616-m01',
        customer_name: 'Arsyah',
        payment_method: 'QRIS',
        order_source: 'QR',
        items: [
          { menu_id: '51111111-1111-4111-8111-111111110001', quantity: 2 }, // 56.000 (Makanan)
          { menu_id: '51111111-1111-4111-8111-111111110003', quantity: 1 }, // 18.000 (Minuman)
        ],
      }),
    });
    assert.equal(mixedRes.status, 201);
    const mixedOrder = await mixedRes.json();
    assert.equal(mixedOrder.total_amount, 74000);
    assert.ok(mixedOrder.qris_payload.includes('010212'));
    assert.ok(mixedOrder.qris_payload.includes('5405740005802ID'));
    assert.equal(inspectStaticQris(mixedOrder.qris_payload).is_valid, true);

    // BB-08 (Positif): Webhook QRIS Auto-Settlement -> lunas otomatis tanpa kasir, KDS hanya terima item makanan!
    const settleRes = await fetch(`${baseUrl}/api/payments/qris/webhook`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        order_id: mixedOrder.id,
        status: 'SETTLED',
        payment_reference: 'QRIS-BB-01',
      }),
    });
    assert.equal(settleRes.status, 200);
    const kdsListRes = await fetch(`${baseUrl}/api/kds/orders`, {
      headers: { 'X-Tenant-ID': db.tenantA },
    });
    const kdsTickets = await kdsListRes.json();
    assert.equal(kdsTickets.length, 1);
    assert.equal(kdsTickets[0].items.length, 1); // Hanya Nasi Goreng (Es Kopi disaring keluar!)
    assert.equal(kdsTickets[0].items[0].name, 'Nasi Goreng Spesial');

    // BB-09 (Positif): Check-off item di KDS menaikkan status tiket menjadi COOKING, lalu COMPLETED mengosongkan antrean KDS
    const foodItemId = kdsTickets[0].items[0].id;
    const checkOffRes = await fetch(
      `${baseUrl}/api/kds/orders/${mixedOrder.id}/items/${foodItemId}`,
      {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ isCompleted: true }),
      }
    );
    assert.equal(checkOffRes.status, 200);
    assert.equal((await checkOffRes.json()).status, 'COOKING');

    const finishRes = await fetch(
      `${baseUrl}/api/kds/orders/${mixedOrder.id}/status`,
      {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ status: 'COMPLETED' }),
      }
    );
    assert.equal(finishRes.status, 200);
    assert.equal((await finishRes.json()).status, 'COMPLETED');

    // BB-10 (Positif): Filter Khusus Minuman (QR -> COOKING di Bar, POS Manual -> COMPLETED, keduanya TIDAK masuk KDS)
    const qrDrinkRes = await fetch(`${baseUrl}/api/public/orders`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        tenant_id: db.tenantA,
        table_token: 'qr-ks8616-m01',
        customer_name: 'Nia',
        payment_method: 'QRIS',
        order_source: 'QR',
        items: [{ menu_id: '51111111-1111-4111-8111-111111110003', quantity: 2 }],
      }),
    });
    const qrDrink = await qrDrinkRes.json();
    const verifyQrDrink = await fetch(
      `${baseUrl}/api/public/orders/${qrDrink.id}/verify-qris`,
      { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' }
    );
    const settledQrDrink = await verifyQrDrink.json();
    assert.equal(settledQrDrink.status, 'COOKING');
    assert.equal(settledQrDrink.is_bar_only, true);

    const posDrinkRes = await fetch(`${baseUrl}/api/public/orders`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        tenant_id: db.tenantA,
        customer_name: 'Walk-In',
        payment_method: 'CASHIER',
        order_source: 'POS',
        items: [{ menu_id: '51111111-1111-4111-8111-111111110003', quantity: 1 }],
      }),
    });
    const posDrink = await posDrinkRes.json();
    const payPosDrink = await fetch(`${baseUrl}/api/orders/${posDrink.id}/status`, {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ status: 'QUEUED' }),
    });
    assert.equal((await payPosDrink.json()).status, 'COMPLETED');

    // KDS orders & stations tidak menampilkan minuman / stasiun Bar
    const kdsAfterDrinks = await (
      await fetch(`${baseUrl}/api/kds/orders`, {
        headers: { 'X-Tenant-ID': db.tenantA },
      })
    ).json();
    assert.equal(kdsAfterDrinks.length, 0);

    const kdsStations = await (
      await fetch(`${baseUrl}/api/kds/stations`, {
        headers: { 'X-Tenant-ID': db.tenantA },
      })
    ).json();
    assert.equal(kdsStations.some((s) => s.code === 'ST-03'), false);

    // BB-11 (Positif & Negatif): Pembatalan pesanan (CANCELLED) + pencegahan pelunasan ulang (HTTP 409)
    const cancelRes = await fetch(`${baseUrl}/api/orders/${qrDrink.id}/status`, {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ status: 'CANCELLED' }),
    });
    assert.equal(cancelRes.status, 200);
    assert.equal((await cancelRes.json()).status, 'CANCELLED');

    const replayWebhook = await fetch(`${baseUrl}/api/payments/qris/webhook`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ order_id: qrDrink.id, status: 'SETTLED' }),
    });
    assert.equal(replayWebhook.status, 409);

    // BB-12 (Positif): Isolasi Multi-Tenant — Tenant B tidak dapat melihat order milik Tenant A
    const tenantBOrders = await (
      await fetch(`${baseUrl}/api/orders`, {
        headers: { 'X-Tenant-ID': db.tenantB },
      })
    ).json();
    assert.equal(tenantBOrders.length, 0);
  } finally {
    await new Promise((r) => server.close(r));
  }
});
