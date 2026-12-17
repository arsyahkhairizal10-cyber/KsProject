/**
 * WBS 1.4.3 — Pengujian Sinkronisasi Data Pesanan Secara Real-Time
 * (Keandalan, Latensi WebSocket, Konkurensi Multi-Perangkat & Konsistensi Data).
 *
 * Menguji 6 skenario kunci secara terotomatisasi:
 * 1. Multi-device WebSocket handshake & room join (POS #1, POS #2, KDS #1, KDS #2, QR Clients, Tenant B)
 * 2. Concurrent burst order creation & QRIS auto-settlement (8 order paralel, 0% packet loss, 0 duplikasi)
 * 3. Concurrent multi-device status mutation (KDS #1, KDS #2 & POS mengubah status bersamaan -> 100% konsisten)
 * 4. Rapid stock toggle synchronization (`menu:stock_changed` 8x berturut-turut -> konvergensi akhir 100%)
 * 5. Disconnect & auto-reconnect resilience (sinkronisasi ulang pasca putus koneksi)
 * 6. Multi-tenant zero-leak isolation di bawah trafik konkuren (0 event bocor ke Tenant B)
 */

const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const crypto = require('node:crypto');
const { io: Client } = require('socket.io-client');

const { createApp } = require('../src/app');
const { createSocketManager } = require('../src/services/socketManager');

function createConcurrentMockDb() {
  const tenantAId = '11111111-1111-4111-8111-111111118616';
  const tenantBId = '22222222-2222-4222-8222-222222229999';
  const stWokId = '31111111-1111-4111-8111-111111110001';
  const stBarId = '31111111-1111-4111-8111-111111110003';
  const menuFoodId = '51111111-1111-4111-8111-111111110001';
  const menuDrinkId = '51111111-1111-4111-8111-111111110004';
  const tableId = '41111111-1111-4111-8111-111111110001';

  const state = {
    tenants: [
      {
        id: tenantAId,
        store_code: 'KS-8616',
        outlet_name: 'Tellcome Street Coffee',
        city: 'Bandung',
        bank_name: 'BCA',
        bank_account_number: '8840219988',
        bank_account_holder: 'PT Tellcome Kuliner Nusantara',
        qris_merchant_id: 'ID10203040508616',
        qris_static_payload: '',
        is_active: true,
      },
    ],
    stations: [
      { id: stWokId, tenant_id: tenantAId, code: 'ST-01', name: 'Wok', avg_prep_minutes: 8, is_active: true },
      { id: stBarId, tenant_id: tenantAId, code: 'ST-03', name: 'Bar', avg_prep_minutes: 4, is_active: true },
    ],
    menus: [
      { id: menuFoodId, tenant_id: tenantAId, station_id: stWokId, name: 'Nasi Goreng Spesial', category: 'Makanan Utama', price: 28000, prep_minutes: 8, is_available: true },
      { id: menuDrinkId, tenant_id: tenantAId, station_id: stBarId, name: 'Es Kopi Susu Aren', category: 'Minuman', price: 18000, prep_minutes: 4, is_available: true },
    ],
    tables: [
      { id: tableId, tenant_id: tenantAId, table_number: '01', table_label: 'Meja 01', table_token: 'qr-ks8616-m01', capacity: 4, is_active: true },
    ],
    orders: [],
    orderItems: [],
  };

  async function query(sql, params = []) {
    const q = sql.replace(/\s+/g, ' ').trim();
    if (q === 'BEGIN' || q === 'COMMIT' || q === 'ROLLBACK' || q === 'SELECT 1') {
      return { rows: [] };
    }
    if (q.includes('FROM tenants WHERE id = $1')) {
      return { rows: state.tenants.filter((t) => t.id === params[0]) };
    }
    if (q.includes('FROM tables WHERE tenant_id = $1 AND LOWER(table_token)')) {
      return {
        rows: state.tables.filter(
          (tb) => tb.tenant_id === params[0] && tb.table_token.toLowerCase() === String(params[1] || '').toLowerCase()
        ),
      };
    }
    if (q.includes('FROM menus m LEFT JOIN stations s ON s.id = m.station_id WHERE m.tenant_id = $1 AND m.id = ANY')) {
      const ids = new Set(params[1] || []);
      return {
        rows: state.menus
          .filter((m) => m.tenant_id === params[0] && ids.has(m.id))
          .map((m) => {
            const st = state.stations.find((s) => s.id === m.station_id);
            return { ...m, station_code: st?.code || '', station_name: st?.name || '' };
          }),
      };
    }
    if (q.includes('COUNT(*) FILTER')) {
      const tOrders = state.orders.filter((o) => o.tenant_id === params[0]);
      return {
        rows: [
          {
            queued_count: tOrders.filter((o) => o.status === 'QUEUED').length,
            cooking_count: tOrders.filter((o) => o.status === 'COOKING').length,
          },
        ],
      };
    }
    if (q.startsWith('SELECT COUNT(*)::int AS active_stations FROM stations')) {
      return { rows: [{ active_stations: state.stations.filter((s) => s.tenant_id === params[0] && s.is_active).length }] };
    }
    if (q.startsWith('SELECT id, code, name, avg_prep_minutes FROM stations')) {
      return { rows: state.stations.filter((s) => s.tenant_id === params[0] && s.is_active) };
    }
    if (q.includes('FROM order_items oi JOIN orders o ON o.id = oi.order_id')) {
      const byStation = new Map();
      for (const ord of state.orders) {
        if (ord.tenant_id !== params[0]) continue;
        if (ord.status !== 'QUEUED' && ord.status !== 'COOKING') continue;
        for (const it of state.orderItems.filter((i) => i.order_id === ord.id && !i.is_completed)) {
          const cur = byStation.get(it.station_id) || { station_id: it.station_id, queued_qty: 0, cooking_qty: 0, active_qty: 0 };
          cur.active_qty += it.quantity;
          if (ord.status === 'QUEUED') cur.queued_qty += it.quantity;
          if (ord.status === 'COOKING') cur.cooking_qty += it.quantity;
          byStation.set(it.station_id, cur);
        }
      }
      return { rows: Array.from(byStation.values()) };
    }
    if (q.startsWith('INSERT INTO orders')) {
      const ord = {
        id: params[0],
        tenant_id: params[1],
        table_id: params[2],
        order_number: params[3],
        invoice_number: params[4],
        customer_name: params[5],
        table_label: params[6],
        payment_method: params[7],
        payment_status: 'UNPAID',
        status: 'PENDING_PAYMENT',
        total_amount: params[8],
        estimated_wait_minutes: params[9],
        qris_payload: params[10],
        station_summary: params[11],
        order_source: params[12] || 'QR',
        payment_reference: '',
        payment_settled_at: null,
        created_at: new Date().toISOString(),
        updated_at: new Date().toISOString(),
      };
      state.orders.push(ord);
      return { rows: [ord] };
    }
    if (q.startsWith('INSERT INTO order_items')) {
      const it = {
        id: params[0],
        order_id: params[1],
        menu_id: params[2],
        station_id: params[3],
        menu_name: params[4],
        quantity: params[5],
        unit_price: params[6],
        line_total: params[7],
        note: params[8],
        is_completed: false,
        status: 'QUEUED',
      };
      state.orderItems.push(it);
      return { rows: [it] };
    }
    if (q.startsWith('SELECT * FROM orders WHERE id::text = $1')) {
      const target = String(params[0] || '').toLowerCase();
      return {
        rows: state.orders.filter(
          (o) => o.id.toLowerCase() === target || o.order_number.toLowerCase() === target
        ),
      };
    }
    if (q.includes('FROM order_items oi LEFT JOIN stations s ON s.id = oi.station_id') && q.includes('WHERE oi.order_id = $1')) {
      return {
        rows: state.orderItems
          .filter((i) => i.order_id === params[0])
          .map((i) => {
            const st = state.stations.find((s) => s.id === i.station_id);
            const menu = state.menus.find((m) => m.id === i.menu_id);
            return { ...i, station_code: st?.code || '', station_name: st?.name || '', menu_category: menu?.category || '' };
          }),
      };
    }
    if (q.startsWith('UPDATE orders SET status = $1, payment_status = \'PAID\'')) {
      const ord = state.orders.find((o) => o.id === params[2]);
      if (ord) {
        ord.status = params[0];
        ord.payment_status = 'PAID';
        ord.payment_reference = params[1];
        ord.payment_settled_at = new Date().toISOString();
        ord.updated_at = new Date().toISOString();
      }
      return { rows: ord ? [ord] : [] };
    }
    if (q.startsWith('UPDATE orders SET status = $1, payment_status = $2')) {
      const ord = state.orders.find((o) => o.id === params[2]);
      if (ord) {
        ord.status = params[0];
        ord.payment_status = params[1];
        if (params[1] === 'PAID' && !ord.payment_settled_at) {
          ord.payment_settled_at = new Date().toISOString();
        }
        ord.updated_at = new Date().toISOString();
      }
      return { rows: ord ? [ord] : [] };
    }
    if (q.startsWith('UPDATE order_items SET is_completed = TRUE')) {
      for (const it of state.orderItems) {
        if (it.order_id === params[0]) {
          it.is_completed = true;
          it.status = 'COMPLETED';
        }
      }
      return { rows: [] };
    }
    if (q.startsWith('UPDATE order_items SET status = \'COOKING\'')) {
      for (const it of state.orderItems) {
        if (it.order_id === params[0] && !it.is_completed) {
          it.status = 'COOKING';
        }
      }
      return { rows: [] };
    }
    if (q.startsWith('UPDATE order_items SET is_completed = $1')) {
      const it = state.orderItems.find((i) => i.id === params[2] && i.order_id === params[3]);
      if (it) {
        it.is_completed = Boolean(params[0]);
        it.status = params[1];
      }
      return { rows: it ? [it] : [] };
    }
    if (q.startsWith('UPDATE menus SET is_available = $1')) {
      const menu = state.menus.find((m) => m.id === params[1]);
      if (menu) {
        menu.is_available = Boolean(params[0]);
        return { rows: [menu] };
      }
      return { rows: [] };
    }
    return { rows: [] };
  }

  return {
    ids: { tenantAId, tenantBId, menuFoodId, menuDrinkId, tableId },
    state,
    query,
    async getClient() {
      return { query, release() {} };
    },
  };
}

function connectSocket(url, tenantId, role) {
  return new Promise((resolve, reject) => {
    const t0 = performance.now();
    const sock = Client(url, {
      transports: ['websocket'],
      reconnection: true,
      reconnectionDelay: 50,
      query: { tenant_id: tenantId },
    });
    sock.once('connect', () => {
      const connectMs = performance.now() - t0;
      sock.emit('join_tenant_room', { tenant_id: tenantId, role });
      resolve({ sock, connectMs });
    });
    sock.once('connect_error', reject);
  });
}

test('WBS 1.4.3 — Pengujian Keandalan, Latensi, Konkurensi Multi-Perangkat & Konsistensi WebSocket', async () => {
  const db = createConcurrentMockDb();
  const { tenantAId, tenantBId, menuFoodId, menuDrinkId } = db.ids;
  const socketManager = createSocketManager();
  const { app } = createApp({ db, socketManager });
  const server = http.createServer(app);
  socketManager.initSocket(server);

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const baseUrl = `http://127.0.0.1:${server.address().port}`;

  // 1. Hubungkan 6 perangkat bersamaan: 2 POS, 2 KDS, 1 QR Client, 1 Tenant B (isolasi)
  const [pos1, pos2, kds1, kds2, qr1, tenantB] = await Promise.all([
    connectSocket(baseUrl, tenantAId, 'POS'),
    connectSocket(baseUrl, tenantAId, 'POS'),
    connectSocket(baseUrl, tenantAId, 'KDS'),
    connectSocket(baseUrl, tenantAId, 'KDS'),
    connectSocket(baseUrl, tenantAId, 'QR_CLIENT'),
    connectSocket(baseUrl, tenantBId, 'KDS'),
  ]);
  await new Promise((r) => setTimeout(r, 60));

  const tenantBLeaks = [];
  for (const evt of ['order:created', 'order:new', 'order:status_updated', 'menu:stock_changed', 'station:load_updated']) {
    tenantB.sock.on(evt, (p) => tenantBLeaks.push({ evt, p }));
  }

  const pos1Settled = new Map();
  const pos2Settled = new Map();
  const kds1Tickets = new Map();
  const kds2Tickets = new Map();
  const pos1Status = new Map();
  const kds1Status = new Map();
  const kds2Status = new Map();
  const kdsLeakDrinks = [];

  pos1.sock.on('order:status_updated', (o) => {
    if (o.payment_status === 'PAID' && o.status === 'QUEUED') pos1Settled.set(o.id, o);
    pos1Status.set(o.id, o.status);
  });
  pos2.sock.on('order:status_updated', (o) => {
    if (o.payment_status === 'PAID' && o.status === 'QUEUED') pos2Settled.set(o.id, o);
  });
  kds1.sock.on('order:new', (o) => {
    kds1Tickets.set(o.id, o);
    if ((o.items || []).some((it) => String(it.menu_name).includes('Es Kopi'))) kdsLeakDrinks.push(o.id);
  });
  kds2.sock.on('order:new', (o) => kds2Tickets.set(o.id, o));
  kds1.sock.on('order:status_updated', (o) => kds1Status.set(o.id, o.status));
  kds2.sock.on('order:status_updated', (o) => kds2Status.set(o.id, o.status));

  try {
    // 2. Concurrent Burst: 8 pesanan campuran (Makanan + Minuman) dibuat & dilunasi paralel
    const BURST = 8;
    const createdOrders = await Promise.all(
      Array.from({ length: BURST }, (_, idx) =>
        fetch(`${baseUrl}/api/public/orders`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            tenant_id: tenantAId,
            customer_name: `Pelanggan Concurrent #${idx + 1}`,
            table_label: `Meja 0${(idx % 4) + 1}`,
            payment_method: 'QRIS',
            items: [
              { menu_id: menuFoodId, quantity: 1 },
              { menu_id: menuDrinkId, quantity: 1 },
            ],
          }),
        }).then((r) => r.json())
      )
    );

    const orderIds = createdOrders.map((res) => res.order_id || res.id || res.order?.id);
    assert.ok(orderIds.every(Boolean), 'Semua 8 ID order harus terisi');
    assert.equal(new Set(orderIds).size, BURST, 'Semua 8 ID order harus unik');

    // Lunasi 8 pesanan secara konkuren melalui webhook QRIS
    const settleStart = performance.now();
    await Promise.all(
      orderIds.map((id) =>
        fetch(`${baseUrl}/api/payments/qris/webhook`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ order_id: id, transaction_status: 'SETTLED' }),
        }).then((r) => {
          assert.equal(r.status, 200);
          return r.json();
        })
      )
    );
    await new Promise((r) => setTimeout(r, 120));
    const burstElapsedMs = performance.now() - settleStart;

    assert.equal(pos1Settled.size, BURST, 'POS #1 harus menerima 8/8 QRIS paid order:status_updated');
    assert.equal(pos2Settled.size, BURST, 'POS #2 harus menerima 8/8 QRIS paid order:status_updated');
    assert.equal(kds1Tickets.size, BURST, 'KDS #1 harus menerima 8/8 order:new');
    assert.equal(kds2Tickets.size, BURST, 'KDS #2 harus menerima 8/8 order:new');
    assert.equal(kdsLeakDrinks.length, 0, 'KDS tidak boleh menerima item minuman Bar');
    assert.ok(burstElapsedMs < 2000, `Burst 8 order konkuren harus selesai < 2000 ms (aktual ${burstElapsedMs.toFixed(1)} ms)`);

    // 3. Concurrent Multi-Device State Mutation: ubah 8 order bersamaan -> COOKING lalu COMPLETED
    await Promise.all(
      orderIds.map((id) =>
        fetch(`${baseUrl}/api/kds/orders/${id}/status`, {
          method: 'PATCH',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ status: 'COOKING' }),
        }).then((r) => assert.equal(r.status, 200))
      )
    );
    await Promise.all(
      orderIds.map((id) =>
        fetch(`${baseUrl}/api/kds/orders/${id}/status`, {
          method: 'PATCH',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ status: 'COMPLETED' }),
        }).then((r) => assert.equal(r.status, 200))
      )
    );
    await new Promise((r) => setTimeout(r, 120));

    // Verifikasi 100% konsistensi status akhir antara DB, POS #1, KDS #1, dan KDS #2
    for (const id of orderIds) {
      const dbOrd = db.state.orders.find((o) => o.id === id);
      assert.equal(dbOrd.status, 'COMPLETED', `DB order ${id} harus COMPLETED`);
      assert.equal(pos1Status.get(id), 'COMPLETED', `POS #1 order ${id} harus COMPLETED`);
      assert.equal(kds1Status.get(id), 'COMPLETED', `KDS #1 order ${id} harus COMPLETED`);
      assert.equal(kds2Status.get(id), 'COMPLETED', `KDS #2 order ${id} harus COMPLETED`);
    }

    // 4. Rapid Stock Toggle Consistency (8 perubahan stok cepat berturut-turut)
    const qrStockStates = [];
    const posStockStates = [];
    qr1.sock.on('menu:stock_changed', (p) => qrStockStates.push(p.is_available));
    pos1.sock.on('menu:stock_changed', (p) => posStockStates.push(p.is_available));

    const toggleSeq = [false, true, false, true, false, true, false, true];
    for (const avail of toggleSeq) {
      const r = await fetch(`${baseUrl}/api/menus/${menuFoodId}/stock`, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ is_available: avail }),
      });
      assert.equal(r.status, 200);
    }
    await new Promise((r) => setTimeout(r, 100));
    assert.equal(qrStockStates.length, toggleSeq.length, 'QR Client harus terima 8/8 stock event');
    assert.equal(posStockStates.length, toggleSeq.length, 'POS #1 harus terima 8/8 stock event');
    assert.equal(qrStockStates[qrStockStates.length - 1], true, 'Status stok akhir di QR harus konvergen TRUE');
    assert.equal(posStockStates[posStockStates.length - 1], true, 'Status stok akhir di POS harus konvergen TRUE');

    // 5. Reconnection Resilience Test (KDS #2 disconnect -> reconnect -> tetap menerima event berikutnya)
    kds2.sock.disconnect();
    await new Promise((r) => setTimeout(r, 50));
    const reconnected = new Promise((resolve) => {
      const t0 = performance.now();
      kds2.sock.once('connect', () => {
        kds2.sock.emit('join_tenant_room', { tenant_id: tenantAId, role: 'KDS' });
        resolve(performance.now() - t0);
      });
    });
    kds2.sock.connect();
    const reconnectMs = await reconnected;
    await new Promise((r) => setTimeout(r, 50));
    assert.ok(reconnectMs < 500, `Auto-reconnect KDS harus < 500 ms (aktual ${reconnectMs.toFixed(1)} ms)`);

    const postReconnectEvent = new Promise((resolve) => {
      kds2.sock.once('menu:stock_changed', resolve);
    });
    await fetch(`${baseUrl}/api/menus/${menuFoodId}/stock`, {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ is_available: false }),
    });
    const ev = await postReconnectEvent;
    assert.equal(ev.is_available, false, 'KDS #2 harus kembali menerima broadcast real-time pasca reconnect');

    // 6. Zero Cross-Tenant Leakage
    assert.equal(tenantBLeaks.length, 0, 'Tenant B tidak boleh menerima 1 pun event dari Tenant A');
  } finally {
    for (const c of [pos1, pos2, kds1, kds2, qr1, tenantB]) {
      c.sock.io.opts.reconnection = false;
      c.sock.removeAllListeners();
      c.sock.disconnect();
    }
    const ioInst = socketManager.getIo();
    if (ioInst) {
      await new Promise((resolve) => ioInst.close(() => resolve()));
    } else {
      await new Promise((resolve) => server.close(() => resolve()));
    }
  }
});
