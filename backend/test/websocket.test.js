const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const { io: createClient } = require('socket.io-client');

const { createApp } = require('../src/app');
const { createSocketManager } = require('../src/services/socketManager');

function createWsMockDb() {
  const tenant1 = '11111111-1111-4111-8111-111111110001';
  const tenant2 = '22222222-2222-4222-8222-222222220002';

  const state = {
    tenants: [
      {
        id: tenant1,
        store_code: 'WS-0001',
        outlet_name: 'Outlet RealTime Satu',
        email: 'satu@realtime.id',
        is_active: true,
      },
      {
        id: tenant2,
        store_code: 'WS-0002',
        outlet_name: 'Outlet Lain Terisolasi',
        email: 'dua@realtime.id',
        is_active: true,
      },
    ],
    stations: [
      {
        id: '31111111-1111-4111-8111-111111110001',
        tenant_id: tenant1,
        code: 'ST-01',
        name: 'Wok',
        avg_prep_minutes: 8,
        is_active: true,
      },
      {
        id: '31111111-1111-4111-8111-111111110002',
        tenant_id: tenant1,
        code: 'ST-02',
        name: 'Bar',
        avg_prep_minutes: 4,
        is_active: true,
      },
    ],
    tables: [
      {
        id: '41111111-1111-4111-8111-111111110001',
        tenant_id: tenant1,
        table_number: '01',
        table_label: 'Meja 01',
        table_token: 'qr-ws0001-m01',
        is_active: true,
      },
    ],
    menus: [
      {
        id: '51111111-1111-4111-8111-111111110001',
        tenant_id: tenant1,
        station_id: '31111111-1111-4111-8111-111111110001',
        name: 'Bakmi Goreng Jawa',
        price: 30000,
        prep_minutes: 8,
        category: 'Makanan Utama',
        is_available: true,
      },
      {
        id: '51111111-1111-4111-8111-111111110002',
        tenant_id: tenant1,
        station_id: '31111111-1111-4111-8111-111111110002',
        name: 'Matcha Latte Dingin',
        price: 22000,
        prep_minutes: 4,
        category: 'Minuman',
        is_available: true,
      },
    ],
    orders: [],
    orderItems: [],
  };

  async function query(sql, params = []) {
    const s = sql.replace(/\s+/g, ' ').trim();
    if (s === 'BEGIN' || s === 'COMMIT' || s === 'ROLLBACK') return { rows: [] };

    if (s.includes('FROM tenants WHERE id = $1')) {
      return { rows: state.tenants.filter((t) => t.id === params[0]) };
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

    if (s.includes('FROM menus m LEFT JOIN stations s ON s.id = m.station_id WHERE m.tenant_id = $1 AND m.id = ANY')) {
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

    if (s.includes("COUNT(*) FILTER (WHERE status = 'QUEUED')")) {
      const tId = params[0];
      const active = state.orders.filter(
        (o) => o.tenant_id === tId && (o.status === 'QUEUED' || o.status === 'COOKING')
      );
      return {
        rows: [
          {
            queued_count: active.filter((o) => o.status === 'QUEUED').length,
            cooking_count: active.filter((o) => o.status === 'COOKING').length,
          },
        ],
      };
    }

    if (s.includes('SELECT COUNT(*)::int AS active_stations FROM stations')) {
      const count = state.stations.filter(
        (st) => st.tenant_id === params[0] && st.is_active
      ).length;
      return { rows: [{ active_stations: count }] };
    }

    if (s.includes('SELECT id, code, name, avg_prep_minutes FROM stations')) {
      return {
        rows: state.stations.filter(
          (st) => st.tenant_id === params[0] && st.is_active
        ),
      };
    }

    if (s.includes('SELECT oi.station_id, COALESCE(SUM(oi.quantity), 0)::int AS active_qty')) {
      const tId = params[0];
      const activeOrderIds = new Set(
        state.orders
          .filter(
            (o) =>
              o.tenant_id === tId &&
              (o.status === 'QUEUED' || o.status === 'COOKING')
          )
          .map((o) => o.id)
      );
      const totals = new Map();
      for (const item of state.orderItems) {
        if (activeOrderIds.has(item.order_id) && !item.is_completed) {
          totals.set(
            item.station_id,
            (totals.get(item.station_id) || 0) + item.quantity
          );
        }
      }
      return {
        rows: Array.from(totals.entries()).map(([station_id, active_qty]) => ({
          station_id,
          active_qty,
        })),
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

    if (s.includes('FROM orders WHERE') && s.includes('order_number = $1')) {
      const found = state.orders.find(
        (o) => o.id === params[0] || o.order_number === params[0]
      );
      return { rows: found ? [found] : [] };
    }

    if (s.includes('FROM order_items oi LEFT JOIN stations s')) {
      const orderIds = Array.isArray(params[0]) ? params[0] : [params[0]];
      return {
        rows: state.orderItems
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
          }),
      };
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

    if (s.startsWith('UPDATE menus SET is_available = $1')) {
      const [isAvail, id] = params;
      const m = state.menus.find((x) => x.id === id);
      if (!m) return { rows: [] };
      m.is_available = isAvail;
      return { rows: [m] };
    }

    throw new Error(`Unhandled WS mock query: ${s}`);
  }

  return {
    tenant1,
    tenant2,
    state,
    query,
    getClient: async () => ({ query, release: () => {} }),
  };
}

function waitForEvent(socket, eventName, timeoutMs = 4000) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      reject(new Error(`Timeout menunggu event WebSocket: ${eventName}`));
    }, timeoutMs);
    socket.once(eventName, (payload) => {
      clearTimeout(timer);
      resolve(payload);
    });
  });
}

test('WBS 1.3.7 — End-to-End Multi-Device Socket.IO Sync (QR Client, POS Kasir, KDS Dapur & Tenant Isolation)', async () => {
  const db = createWsMockDb();
  const socketManager = createSocketManager();
  const { app } = createApp({ db, socketManager });

  const server = http.createServer(app);
  socketManager.initSocket(server);

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  const baseUrl = `http://127.0.0.1:${port}`;

  const connectDevice = (role, tenantId) =>
    new Promise((resolve, reject) => {
      const client = createClient(baseUrl, {
        transports: ['websocket'],
        forceNew: true,
        query: { tenant_id: tenantId },
      });
      client.on('connect', () => {
        client.emit('join_tenant_room', { tenant_id: tenantId, role });
        setTimeout(() => resolve(client), 60);
      });
      client.on('connect_error', reject);
    });

  const qrClient = await connectDevice('QR_CLIENT', db.tenant1);
  const posClient = await connectDevice('POS', db.tenant1);
  const kdsClient = await connectDevice('KDS', db.tenant1);
  const isolatedTenantClient = await connectDevice('KDS', db.tenant2);

  const isolatedLeaks = [];
  isolatedTenantClient.onAny((eventName, payload) => {
    isolatedLeaks.push({ eventName, payload });
  });

  // Hitung duplikasi event pada POS & KDS
  let posCreatedCount = 0;
  posClient.on('order:created', () => {
    posCreatedCount++;
  });
  let kdsNewTicketCount = 0;
  kdsClient.on('order:new', () => {
    kdsNewTicketCount++;
  });

  try {
    // 1. Pelanggan QR membuat pesanan Bayar Tunai di Kasir -> POS Kasir menerima order:created (tepat 1x)
    const posOrderCreatedPromise = waitForEvent(posClient, 'order:created');
    const createRes = await fetch(`${baseUrl}/api/public/orders`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        tenant_id: db.tenant1,
        table_token: 'qr-ws0001-m01',
        customer_name: 'Nadia',
        payment_method: 'CASHIER',
        items: [
          {
            menu_id: '51111111-1111-4111-8111-111111110001',
            quantity: 2,
            note: 'Pedas sedang',
          },
        ],
      }),
    });
    assert.equal(createRes.status, 201);
    const createdOrder = await createRes.json();

    const posReceivedOrder = await posOrderCreatedPromise;
    assert.equal(posReceivedOrder.id, createdOrder.id);
    assert.equal(posReceivedOrder.total_amount, 60000);

    // Pelanggan bergabung ke room pelacakan spesifik order
    qrClient.emit('join_room', {
      tenant_id: db.tenant1,
      order_id: createdOrder.id,
    });
    await new Promise((r) => setTimeout(r, 60));

    // 2. Kasir konfirmasi bayar (QUEUED) -> KDS menerima order:new + QR & POS menerima station:load_updated!
    const kdsNewPromise = waitForEvent(kdsClient, 'order:new');
    const qrStatusPaidPromise = waitForEvent(qrClient, 'order:status_updated');
    const qrLoadQueuedPromise = waitForEvent(qrClient, 'station:load_updated');

    const payRes = await fetch(`${baseUrl}/api/orders/${createdOrder.id}/status`, {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ status: 'QUEUED' }),
    });
    assert.equal(payRes.status, 200);

    const [kdsTicket, qrStatusPaid, qrLoadQueued] = await Promise.all([
      kdsNewPromise,
      qrStatusPaidPromise,
      qrLoadQueuedPromise,
    ]);
    assert.equal(kdsTicket.id, createdOrder.id);
    assert.equal(qrStatusPaid.status, 'QUEUED');
    assert.equal(qrStatusPaid.payment_status, 'PAID');
    assert.equal(qrLoadQueued.active_orders_count, 1);
    assert.equal(qrLoadQueued.queued_count, 1);
    assert.ok(qrLoadQueued.estimated_wait_minutes > 0);

    // 3. Koki klik MULAI MASAK (COOKING) -> QR Client & POS menerima update seketika
    const qrCookingPromise = waitForEvent(qrClient, 'order:status_updated');
    const posLoadCookingPromise = waitForEvent(posClient, 'station:load_updated');

    const cookRes = await fetch(
      `${baseUrl}/api/kds/orders/${createdOrder.id}/status`,
      {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ status: 'COOKING' }),
      }
    );
    assert.equal(cookRes.status, 200);

    const [qrCooking, posLoadCooking] = await Promise.all([
      qrCookingPromise,
      posLoadCookingPromise,
    ]);
    assert.equal(qrCooking.status, 'COOKING');
    assert.equal(posLoadCooking.cooking_count, 1);

    // 4. Koki klik SELESAI (COMPLETED) -> beban stasiun kembali ke 0 di semua perangkat
    const qrDonePromise = waitForEvent(qrClient, 'order:status_updated');
    const qrLoadDonePromise = waitForEvent(qrClient, 'station:load_updated');

    const doneRes = await fetch(
      `${baseUrl}/api/kds/orders/${createdOrder.id}/status`,
      {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ status: 'COMPLETED' }),
      }
    );
    assert.equal(doneRes.status, 200);

    const [qrDone, qrLoadDone] = await Promise.all([
      qrDonePromise,
      qrLoadDonePromise,
    ]);
    assert.equal(qrDone.status, 'COMPLETED');
    assert.equal(qrLoadDone.active_orders_count, 0);
    assert.equal(qrLoadDone.estimated_wait_minutes, 0);

    // 5. Koki menandai menu HABIS -> QR Client, POS, dan KDS langsung tersinkronisasi
    const qrStockPromise = waitForEvent(qrClient, 'menu:stock_changed');
    const posStockPromise = waitForEvent(posClient, 'menu:stock_changed');

    const stockRes = await fetch(
      `${baseUrl}/api/kds/menus/51111111-1111-4111-8111-111111110001/stock`,
      {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ is_available: false }),
      }
    );
    assert.equal(stockRes.status, 200);

    const [qrStock, posStock] = await Promise.all([
      qrStockPromise,
      posStockPromise,
    ]);
    assert.equal(qrStock.is_available, false);
    assert.equal(posStock.is_available, false);

    // 6. Pesanan khusus MINUMAN dari QR Meja (QRIS Otomatis) -> COOKING ("Sedang Disiapkan di Bar")
    //    & TIDAK masuk KDS Dapur; sementara minuman dari POS Manual -> langsung COMPLETED (0 klik tambahan)!
    const drinkQrRes = await fetch(`${baseUrl}/api/public/orders`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        tenant_id: db.tenant1,
        table_token: 'qr-ws0001-m01',
        customer_name: 'Barista QR Customer',
        payment_method: 'QRIS',
        order_source: 'QR',
        items: [
          {
            menu_id: '51111111-1111-4111-8111-111111110002',
            quantity: 2,
          },
        ],
      }),
    });
    assert.equal(drinkQrRes.status, 201);
    const drinkQrOrder = await drinkQrRes.json();

    // Verifikasi QRIS otomatis ke rekening toko (tanpa menunggu kasir!)
    const posAutoDrinkPromise = waitForEvent(posClient, 'order:status_updated');
    const verifyDrinkRes = await fetch(
      `${baseUrl}/api/public/orders/${drinkQrOrder.id}/verify-qris`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ payment_reference: 'QRIS-BAR-01' }),
      }
    );
    assert.equal(verifyDrinkRes.status, 200);
    const settledQrDrink = await verifyDrinkRes.json();
    assert.equal(settledQrDrink.status, 'COOKING'); // Sedang Disiapkan di Bar (bukan langsung selesai!)
    assert.equal(settledQrDrink.is_bar_only, true);
    const posAutoDrink = await posAutoDrinkPromise;
    assert.equal(posAutoDrink.id, drinkQrOrder.id);

    // Pesanan minuman manual di POS Kasir -> langsung COMPLETED (0 klik tambahan saat ramai)
    const drinkPosRes = await fetch(`${baseUrl}/api/public/orders`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        tenant_id: db.tenant1,
        customer_name: 'Walk-In Coffee',
        payment_method: 'CASHIER',
        order_source: 'POS',
        items: [
          {
            menu_id: '51111111-1111-4111-8111-111111110002',
            quantity: 1,
          },
        ],
      }),
    });
    assert.equal(drinkPosRes.status, 201);
    const drinkPosOrder = await drinkPosRes.json();
    const payPosDrinkRes = await fetch(
      `${baseUrl}/api/orders/${drinkPosOrder.id}/status`,
      {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ status: 'QUEUED' }),
      }
    );
    assert.equal(payPosDrinkRes.status, 200);
    const paidPosDrink = await payPosDrinkRes.json();
    assert.equal(paidPosDrink.status, 'COMPLETED');

    // 7. Pembatalan transaksi (CANCELLED) tersinkronisasi real-time ke KDS & POS
    const cancelEventPromise = waitForEvent(kdsClient, 'order:status_updated');
    const cancelRes = await fetch(
      `${baseUrl}/api/orders/${drinkQrOrder.id}/status`,
      {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ status: 'CANCELLED' }),
      }
    );
    assert.equal(cancelRes.status, 200);
    const cancelledOrder = await cancelRes.json();
    assert.equal(cancelledOrder.status, 'CANCELLED');
    assert.equal(cancelledOrder.payment_status, 'CANCELLED');
    const kdsCancelEvt = await cancelEventPromise;
    assert.equal(kdsCancelEvt.status, 'CANCELLED');

    // Verifikasi: posCreatedCount=1 (hanya QR CASHIER yang masuk antrean verifikasi manual),
    // kdsNewTicketCount=1 (minuman TIDAK pernah masuk KDS!), & 0 kebocoran lintas tenant
    await new Promise((r) => setTimeout(r, 120));
    assert.equal(posCreatedCount, 1);
    assert.equal(kdsNewTicketCount, 1);
    assert.equal(isolatedLeaks.length, 0);
  } finally {
    qrClient.disconnect();
    posClient.disconnect();
    kdsClient.disconnect();
    isolatedTenantClient.disconnect();
    await new Promise((resolve) => server.close(resolve));
  }
});
