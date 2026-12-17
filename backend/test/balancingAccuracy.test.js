/**
 * WBS 1.4.2 — Pengujian Akurasi Estimasi Waktu Saji & Responsivitas
 * Perubahan Urutan Katalog Menu pada Balancing Engine (Normal vs Rush Hour).
 *
 * Memvalidasi:
 * 1. Ketepatan kalkulasi waktu tunggu pada 10 skenario operasional (Normal,
 *    Sibuk, Rush Hour Single-Station, Rush Hour Multi-Station, Surge Ekstrem,
 *    Isolasi Stasiun Bar, Pemulihan Bertahap, hingga Pemulihan Penuh) terhadap
 *    Ground Truth Discrete-Event Multi-Burner Kitchen Simulator (MAE, MAPE, RMSE).
 * 2. Responsivitas & ketepatan perubahan urutan katalog menu dinamis
 *    (menu stasiun longgar naik ke atas, menu stasiun padat turun, HABIS di bawah).
 * 3. Latensi broadcast real-time `station:load_updated` via Socket.IO (< 150 ms).
 */

const test = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const { io: Client } = require('socket.io-client');

const { createApp } = require('../src/app');
const { createSocketManager } = require('../src/services/socketManager');
const {
  computeStationDelayMinutes,
  classifyStationLoad,
  rankMenusByBalancingEngine,
  computeKitchenWaitMinutes,
  computeStationLoadSnapshot,
} = require('../src/services/balancingEngine');

/**
 * Discrete-Event Kitchen Ground-Truth Simulator (K = 2 tungku/slot paralel per stasiun).
 * Menghitung estimasi aktual fisik (dalam menit) berapa lama pesanan baru selesai
 * di stasiun target saat sudah ada `queuedQty` porsi menunggu & `cookingQty` porsi
 * yang sedang setengah matang (rata-rata sisa 50% waktu masak).
 */
function simulateGroundTruthWaitMinutes({
  basePrepMinutes,
  queuedQty,
  cookingQty,
  burners = 2,
  avgPortionBatchTime = 2.4,
}) {
  // Waktu selesai setiap tungku/slot (min-heap sederhana)
  const slotFinish = new Array(burners).fill(0);

  // 1. Alokasikan porsi COOKING (sisa ~48% dari waktu batch per porsi)
  for (let i = 0; i < cookingQty; i++) {
    slotFinish.sort((a, b) => a - b);
    slotFinish[0] += avgPortionBatchTime * 0.48;
  }

  // 2. Alokasikan porsi QUEUED secara FIFO ke tungku yang paling cepat kosong
  for (let i = 0; i < queuedQty; i++) {
    slotFinish.sort((a, b) => a - b);
    slotFinish[0] += avgPortionBatchTime;
  }

  // 3. Pesanan baru masuk ke tungku tercepat yang tersedia + durasi masak item baru
  slotFinish.sort((a, b) => a - b);
  const queueWait = slotFinish[0];
  return Number((basePrepMinutes + queueWait).toFixed(2));
}

function createScenarioDb({ tenantId, stations, menus, activeOrders }) {
  return {
    async query(sql, params = []) {
      const text = sql.replace(/\s+/g, ' ').trim();

      if (text.includes('COUNT(*) FILTER')) {
        const queued = activeOrders.filter((o) => o.status === 'QUEUED').length;
        const cooking = activeOrders.filter((o) => o.status === 'COOKING').length;
        return { rows: [{ queued_count: queued, cooking_count: cooking }] };
      }

      if (text.startsWith('SELECT COUNT(*)::int AS active_stations FROM stations')) {
        return { rows: [{ active_stations: stations.length }] };
      }

      if (text.startsWith('SELECT id, code, name, avg_prep_minutes FROM stations')) {
        return { rows: stations };
      }

      if (text.includes('FROM order_items oi JOIN orders o')) {
        const byStation = new Map();
        for (const ord of activeOrders) {
          if (ord.status !== 'QUEUED' && ord.status !== 'COOKING') continue;
          for (const it of ord.items) {
            if (it.is_completed) continue;
            const cur = byStation.get(it.station_id) || {
              station_id: it.station_id,
              queued_qty: 0,
              cooking_qty: 0,
              active_qty: 0,
            };
            cur.active_qty += it.quantity;
            if (ord.status === 'QUEUED') cur.queued_qty += it.quantity;
            if (ord.status === 'COOKING') cur.cooking_qty += it.quantity;
            byStation.set(it.station_id, cur);
          }
        }
        return { rows: Array.from(byStation.values()) };
      }

      if (text.includes('FROM menus m LEFT JOIN stations s')) {
        return {
          rows: menus.map((m) => {
            const st = stations.find((s) => s.id === m.station_id);
            return {
              ...m,
              tenant_id: tenantId,
              station_code: st?.code || '',
              station_name: st?.name || '',
            };
          }),
        };
      }

      return { rows: [] };
    },
  };
}

test('WBS 1.4.2 — Validasi Akurasi Estimasi Waktu Saji (10 Skenario Normal–Rush Hour) & Responsivitas Katalog', async () => {
  const TENANT = '11111111-1111-4111-8111-111111118616';
  const ST_WOK = '31111111-1111-4111-8111-111111110001';
  const ST_GRILL = '31111111-1111-4111-8111-111111110002';
  const ST_BAR = '31111111-1111-4111-8111-111111110003';

  const stations = [
    { id: ST_WOK, code: 'ST-01', name: 'Wok', avg_prep_minutes: 8 },
    { id: ST_GRILL, code: 'ST-02', name: 'Grill & Fryer', avg_prep_minutes: 12 },
    { id: ST_BAR, code: 'ST-03', name: 'Bar', avg_prep_minutes: 4 },
  ];

  const menus = [
    { id: 'm-mendoan', name: 'Tahu Tempe Mendoan', category: 'Camilan', price: 16000, prep_minutes: 6, station_id: ST_GRILL, is_available: true },
    { id: 'm-ayam', name: 'Ayam Goreng Lengkuas', category: 'Makanan Utama', price: 32000, prep_minutes: 12, station_id: ST_GRILL, is_available: false },
    { id: 'm-iga', name: 'Iga Bakar Madu', category: 'Makanan Utama', price: 45000, prep_minutes: 12, station_id: ST_GRILL, is_available: true },
    { id: 'm-nasgor', name: 'Nasi Goreng Spesial', category: 'Makanan Utama', price: 28000, prep_minutes: 8, station_id: ST_WOK, is_available: true },
    { id: 'm-kopi', name: 'Es Kopi Susu Aren', category: 'Minuman', price: 18000, prep_minutes: 4, station_id: ST_BAR, is_available: true },
  ];

  const makeOrders = (spec) => {
    const out = [];
    let idx = 1;
    for (const entry of spec) {
      for (let i = 0; i < entry.count; i++) {
        out.push({
          id: `ord-${idx++}`,
          status: entry.status,
          items: [{ station_id: entry.station, quantity: entry.qtyPerOrder, is_completed: false }],
        });
      }
    }
    return out;
  };

  // 10 Skenario Uji: Normal -> Sibuk -> Rush Hour Single/Multi Station -> Surge -> Recovery
  const scenarios = [
    {
      code: 'SC-01',
      name: 'Idle / Awal Buka (0 Antrean)',
      targetMenu: menus[3], // Nasi Goreng (ST-01, 8m)
      orders: [],
      expectBalancingActive: false,
      expectRushHour: false,
      expectTopMenu: 'Tahu Tempe Mendoan', // Urutan katalog default (Camilan -> Makanan Utama -> Minuman)
    },
    {
      code: 'SC-02',
      name: 'Normal Ringan (1 Order Wok Dimasak)',
      targetMenu: menus[3], // Nasi Goreng (ST-01, 8m)
      orders: makeOrders([{ status: 'COOKING', station: ST_WOK, count: 1, qtyPerOrder: 2 }]),
      expectBalancingActive: false,
      expectRushHour: false,
      expectTopMenu: 'Tahu Tempe Mendoan',
    },
    {
      code: 'SC-03',
      name: 'Normal Seimbang (2 Order Wok + 1 Order Grill)',
      targetMenu: menus[2], // Iga Bakar (ST-02, 12m)
      orders: makeOrders([
        { status: 'QUEUED', station: ST_WOK, count: 2, qtyPerOrder: 1 },
        { status: 'COOKING', station: ST_GRILL, count: 1, qtyPerOrder: 2 },
      ]),
      expectBalancingActive: true, // ST-01 delay = ceil(5/2) = 3
      expectRushHour: false,
      expectTopMenu: 'Es Kopi Susu Aren', // ST-03 Bar (NORMAL, 4m) naik ke #1
    },
    {
      code: 'SC-04',
      name: 'Sibuk Makan Siang (4 Order Grill + 2 Order Wok)',
      targetMenu: menus[2], // Iga Bakar (ST-02, 12m)
      orders: makeOrders([
        { status: 'QUEUED', station: ST_GRILL, count: 3, qtyPerOrder: 2 },
        { status: 'COOKING', station: ST_GRILL, count: 1, qtyPerOrder: 2 },
        { status: 'COOKING', station: ST_WOK, count: 2, qtyPerOrder: 1 },
      ]),
      expectBalancingActive: true,
      expectRushHour: true,
      expectTopMenu: 'Es Kopi Susu Aren',
    },
    {
      code: 'SC-05',
      name: 'Rush Hour Single-Station (8 Order Menumpuk di ST-02 Grill)',
      targetMenu: menus[2], // Iga Bakar (ST-02, 12m)
      orders: makeOrders([
        { status: 'QUEUED', station: ST_GRILL, count: 6, qtyPerOrder: 2 }, // 12 porsi QUEUED
        { status: 'COOKING', station: ST_GRILL, count: 2, qtyPerOrder: 1 }, // 2 porsi COOKING
      ]),
      expectBalancingActive: true,
      expectRushHour: true,
      expectTopMenu: 'Es Kopi Susu Aren', // ST-03 Bar (4m) #1, Nasi Goreng (8m) #2, ST-02 turun ke #3 & #4
    },
    {
      code: 'SC-06',
      name: 'Rush Hour Isolasi Stasiun Longgar (Pesan Wok saat Grill Padat)',
      targetMenu: menus[3], // Nasi Goreng (ST-01, 8m) ketika ST-02 padat 14 porsi
      orders: makeOrders([
        { status: 'QUEUED', station: ST_GRILL, count: 6, qtyPerOrder: 2 },
        { status: 'COOKING', station: ST_GRILL, count: 2, qtyPerOrder: 1 },
      ]),
      expectBalancingActive: true,
      expectRushHour: true,
      expectTopMenu: 'Es Kopi Susu Aren',
    },
    {
      code: 'SC-07',
      name: 'Rush Hour Multi-Station (6 Grill + 5 Wok + 2 Bar)',
      targetMenu: menus[3], // Nasi Goreng (ST-01)
      orders: makeOrders([
        { status: 'QUEUED', station: ST_GRILL, count: 4, qtyPerOrder: 2 },
        { status: 'COOKING', station: ST_GRILL, count: 2, qtyPerOrder: 2 },
        { status: 'QUEUED', station: ST_WOK, count: 3, qtyPerOrder: 2 },
        { status: 'COOKING', station: ST_WOK, count: 2, qtyPerOrder: 2 },
        { status: 'COOKING', station: ST_BAR, count: 2, qtyPerOrder: 1 },
      ]),
      expectBalancingActive: true,
      expectRushHour: true,
      expectTopMenu: 'Es Kopi Susu Aren',
    },
    {
      code: 'SC-08',
      name: 'Puncak Ekstrem / Peak Surge (12 Order Grill = 20 Porsi)',
      targetMenu: menus[2], // Iga Bakar (ST-02)
      orders: makeOrders([
        { status: 'QUEUED', station: ST_GRILL, count: 9, qtyPerOrder: 2 }, // 18 porsi QUEUED
        { status: 'COOKING', station: ST_GRILL, count: 3, qtyPerOrder: 2 }, // 6 porsi COOKING
      ]),
      expectBalancingActive: true,
      expectRushHour: true,
      expectTopMenu: 'Es Kopi Susu Aren',
    },
    {
      code: 'SC-09',
      name: 'Pemulihan Bertahap 50% (Sisa 3 Order Grill Dimasak)',
      targetMenu: menus[2], // Iga Bakar (ST-02)
      orders: makeOrders([
        { status: 'COOKING', station: ST_GRILL, count: 3, qtyPerOrder: 2 }, // 6 porsi COOKING
      ]),
      expectBalancingActive: true,
      expectRushHour: false,
      expectTopMenu: 'Es Kopi Susu Aren',
    },
    {
      code: 'SC-10',
      name: 'Pemulihan Penuh / Cool-Down (0 Antrean Aktif)',
      targetMenu: menus[2], // Iga Bakar (ST-02)
      orders: [],
      expectBalancingActive: false,
      expectRushHour: false,
      expectTopMenu: 'Tahu Tempe Mendoan',
    },
  ];

  const absErrors = [];
  const pctErrors = [];
  const sqErrors = [];

  for (const sc of scenarios) {
    const db = createScenarioDb({ tenantId: TENANT, stations, menus, activeOrders: sc.orders });

    const snapshot = await computeStationLoadSnapshot(db, TENANT);
    const predictedWait = await computeKitchenWaitMinutes(db, TENANT, [sc.targetMenu]);

    // Ground Truth fisik pada stasiun target
    let qQty = 0;
    let cQty = 0;
    for (const o of sc.orders) {
      for (const it of o.items) {
        if (it.station_id === sc.targetMenu.station_id) {
          if (o.status === 'QUEUED') qQty += it.quantity;
          if (o.status === 'COOKING') cQty += it.quantity;
        }
      }
    }
    const groundTruth = simulateGroundTruthWaitMinutes({
      basePrepMinutes: sc.targetMenu.prep_minutes,
      queuedQty: qQty,
      cookingQty: cQty,
    });

    const absErr = Math.abs(predictedWait - groundTruth);
    const pctErr = groundTruth > 0 ? (absErr / groundTruth) * 100 : 0;
    absErrors.push(absErr);
    pctErrors.push(pctErr);
    sqErrors.push(absErr * absErr);

    // Validasi status Rush Hour & Balancing Engine
    assert.equal(snapshot.balancing_active, sc.expectBalancingActive, `${sc.code} balancing_active`);
    assert.equal(snapshot.is_rush_hour, sc.expectRushHour, `${sc.code} is_rush_hour`);

    // Validasi dynamic catalog reordering
    const ranked = rankMenusByBalancingEngine(
      menus.map((m) => ({
        ...m,
        station_name: `${stations.find((s) => s.id === m.station_id)?.code} ${stations.find((s) => s.id === m.station_id)?.name}`,
      })),
      snapshot
    );

    assert.equal(ranked[0].name, sc.expectTopMenu, `${sc.code} top ranked menu`);

    if (sc.expectBalancingActive) {
      // Pastikan menu HABIS selalu berada di urutan terakhir saat balancing aktif
      assert.equal(ranked[ranked.length - 1].is_available, false, `${sc.code} HABIS must be last`);
      // Pastikan menu dari stasiun HIGH berada di bawah menu NORMAL
      if (sc.code === 'SC-05') {
        const idxKopi = ranked.findIndex((m) => m.name === 'Es Kopi Susu Aren');
        const idxNasgor = ranked.findIndex((m) => m.name === 'Nasi Goreng Spesial');
        const idxIga = ranked.findIndex((m) => m.name === 'Iga Bakar Madu');
        assert.ok(idxKopi < idxIga && idxNasgor < idxIga, 'SC-05 fast stations must outrank congested ST-02');
        assert.equal(ranked[idxIga].balancing_badge, 'Stasiun Padat');
        assert.equal(ranked[idxNasgor].balancing_badge, 'Lebih Cepat');
      }
    }

    // SC-06: pesan ST-01 Wok saat ST-02 padat TIDAK boleh kena penalti ST-02!
    if (sc.code === 'SC-06') {
      assert.equal(predictedWait, 8, 'SC-06 uncongested station Wok stays at base 8 min');
    }

    // Error individual harus selalu <= 2.0 menit
    assert.ok(absErr <= 2.0, `${sc.code} absErr=${absErr} exceeded 2.0 min tolerance`);
  }

  const mae = absErrors.reduce((a, b) => a + b, 0) / absErrors.length;
  const mape = pctErrors.reduce((a, b) => a + b, 0) / pctErrors.length;
  const rmse = Math.sqrt(sqErrors.reduce((a, b) => a + b, 0) / sqErrors.length);
  const accuracyPct = 100 - mape;

  assert.ok(mae < 1.0, `MAE (${mae.toFixed(2)} mnt) harus < 1.0 menit`);
  assert.ok(mape < 5.0, `MAPE (${mape.toFixed(2)}%) harus < 5.0%`);
  assert.ok(accuracyPct >= 95.0, `Akurasi (${accuracyPct.toFixed(2)}%) harus >= 95%`);

  // Uji klasifikasi beban & latensi broadcast real-time station:load_updated
  assert.equal(classifyStationLoad(0), 'NORMAL');
  assert.equal(classifyStationLoad(4), 'BUSY');
  assert.equal(classifyStationLoad(10), 'HIGH');
  assert.equal(computeStationDelayMinutes(0, 0), 0);
  assert.equal(computeStationDelayMinutes(12, 2), 17); // ceil((30 + 2.4)/2) = 17 mnt

  const socketManager = createSocketManager();
  const app = createApp({
    db: createScenarioDb({ tenantId: TENANT, stations, menus, activeOrders: [] }),
    socketManager,
  });
  const server = http.createServer(app);
  socketManager.initSocket(server);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const port = server.address().port;

  const client = Client(`http://127.0.0.1:${port}`, {
    transports: ['websocket'],
    query: { tenant_id: TENANT },
  });

  try {
    await new Promise((resolve, reject) => {
      client.once('connect', resolve);
      client.once('connect_error', reject);
    });
    client.emit('join_tenant_room', { tenant_id: TENANT, role: 'QR_CLIENT' });
    await new Promise((r) => setTimeout(r, 40));

    const t0 = performance.now();
    const received = new Promise((resolve) => {
      client.once('station:load_updated', (payload) => {
        resolve({ payload, latencyMs: performance.now() - t0 });
      });
    });

    socketManager.emitStationLoadUpdated(TENANT, {
      tenant_id: TENANT,
      queued_count: 8,
      cooking_count: 2,
      active_orders_count: 10,
      estimated_wait_minutes: 29,
      is_rush_hour: true,
      balancing_active: true,
    });

    const { payload, latencyMs } = await received;
    assert.equal(payload.is_rush_hour, true);
    assert.equal(payload.balancing_active, true);
    assert.equal(payload.estimated_wait_minutes, 29);
    assert.ok(latencyMs < 150, `WebSocket broadcast latency (${latencyMs.toFixed(1)} ms) harus < 150 ms`);
  } finally {
    client.disconnect();
    await new Promise((resolve) => server.close(resolve));
  }
});
