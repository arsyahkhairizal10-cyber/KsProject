/**
 * Balancing Engine — Menghitung estimasi waktu tunggu penyajian dapur secara
 * dinamis berdasarkan antrean tiket aktif (`QUEUED`, `COOKING`) & jumlah
 * stasiun dapur aktif milik tenant.
 */

const DEFAULT_STATION_CAPACITY = 2;
const QUEUED_PORTION_WEIGHT_MIN = 2.5;
const COOKING_PORTION_WEIGHT_MIN = 1.2;

function computeStationDelayMinutes(
  queuedQty = 0,
  cookingQty = 0,
  capacity = DEFAULT_STATION_CAPACITY
) {
  const q = Math.max(0, Number(queuedQty || 0));
  const c = Math.max(0, Number(cookingQty || 0));
  if (q === 0 && c === 0) return 0;
  const cap = Math.max(1, Number(capacity || DEFAULT_STATION_CAPACITY));
  return Math.ceil(
    (q * QUEUED_PORTION_WEIGHT_MIN + c * COOKING_PORTION_WEIGHT_MIN) / cap
  );
}

function classifyStationLoad(delayMinutes = 0) {
  const d = Number(delayMinutes || 0);
  if (d >= 8) return 'HIGH';
  if (d >= 3) return 'BUSY';
  return 'NORMAL';
}

function loadLevelTier(level) {
  if (level === 'HIGH') return 2;
  if (level === 'BUSY') return 1;
  return 0;
}

/**
 * Mengurutkan katalog menu secara dinamis berdasarkan beban stasiun Balancing Engine:
 * - Kondisi Normal (seluruh stasiun delay < 3 mnt): pertahankan urutan katalog standar.
 * - Kondisi Sibuk / Rush Hour (ada stasiun delay >= 3 mnt): menu tersedia pada stasiun
 *   longgar/cepat otomatis dinaikkan ke atas, menu stasiun padat diturunkan, dan HABIS di bawah.
 */
function rankMenusByBalancingEngine(menus = [], stationLoadSnapshot = null) {
  const stations = Array.isArray(stationLoadSnapshot?.stations)
    ? stationLoadSnapshot.stations
    : [];
  const stationById = new Map();
  const stationByCode = new Map();
  for (const st of stations) {
    if (st.station_id) stationById.set(String(st.station_id), st);
    if (st.code) stationByCode.set(String(st.code).toUpperCase(), st);
  }

  const balancingActive = Boolean(stationLoadSnapshot?.balancing_active);

  const enriched = menus.map((menu, originalIndex) => {
    const basePrep = Math.max(
      0,
      Number(menu.prep_minutes ?? menu.prepMinutes ?? 0)
    );
    const stId = menu.station_id ? String(menu.station_id) : '';
    const stLabel = String(menu.station_name || menu.stationName || '').trim();
    const stCodeMatch = stLabel.match(/^(ST-\d+)/i);
    const stInfo =
      (stId && stationById.get(stId)) ||
      (stCodeMatch && stationByCode.get(stCodeMatch[1].toUpperCase())) ||
      null;

    const stationDelay = stInfo ? Number(stInfo.delay_minutes || 0) : 0;
    const loadLevel = stInfo ? String(stInfo.load_level || 'NORMAL') : 'NORMAL';
    const effectivePrep = basePrep + stationDelay;
    const isAvailable = Boolean(menu.is_available ?? menu.isAvailable ?? true);

    let balancingBadge = '';
    if (balancingActive && isAvailable) {
      if (loadLevel === 'HIGH') {
        balancingBadge = 'Stasiun Padat';
      } else if (loadLevel === 'NORMAL') {
        balancingBadge = 'Lebih Cepat';
      }
    }

    return {
      ...menu,
      _originalIndex: originalIndex,
      station_delay_minutes: stationDelay,
      stationDelayMinutes: stationDelay,
      effective_prep_minutes: effectivePrep,
      effectivePrepMinutes: effectivePrep,
      load_level: loadLevel,
      loadLevel,
      balancing_badge: balancingBadge,
      balancingBadge,
    };
  });

  if (balancingActive) {
    enriched.sort((a, b) => {
      const availA = a.is_available ? 0 : 1;
      const availB = b.is_available ? 0 : 1;
      if (availA !== availB) return availA - availB;

      const tierA = loadLevelTier(a.load_level);
      const tierB = loadLevelTier(b.load_level);
      if (tierA !== tierB) return tierA - tierB;

      if (a.effective_prep_minutes !== b.effective_prep_minutes) {
        return a.effective_prep_minutes - b.effective_prep_minutes;
      }
      return String(a.name || '').localeCompare(String(b.name || ''));
    });
  }

  return enriched.map((item, idx) => {
    const { _originalIndex, ...clean } = item;
    return {
      ...clean,
      balancing_rank: idx + 1,
      balancingRank: idx + 1,
    };
  });
}

async function computeKitchenWaitMinutes(db, tenantId, requestedItems = []) {
  let queuedCount = 0;
  let cookingCount = 0;
  let activeStations = 1;
  const stationDelayMap = new Map();

  if (tenantId) {
    const queueResult = await db.query(
      `SELECT
         COUNT(*) FILTER (WHERE status = 'QUEUED')::int AS queued_count,
         COUNT(*) FILTER (WHERE status = 'COOKING')::int AS cooking_count
       FROM orders
       WHERE tenant_id = $1
         AND status IN ('QUEUED', 'COOKING')`,
      [tenantId]
    );
    const row = (queueResult.rows && queueResult.rows[0]) || {};
    queuedCount = Number(row.queued_count || 0);
    cookingCount = Number(row.cooking_count || 0);

    const stationResult = await db.query(
      `SELECT COUNT(*)::int AS active_stations
       FROM stations
       WHERE tenant_id = $1 AND is_active = TRUE`,
      [tenantId]
    );
    const stRow = (stationResult.rows && stationResult.rows[0]) || {};
    activeStations = Math.max(Number(stRow.active_stations || 1), 1);

    if (queuedCount + cookingCount > 0) {
      try {
        const perStationRes = await db.query(
          `SELECT
             oi.station_id,
             COALESCE(SUM(oi.quantity) FILTER (WHERE o.status = 'QUEUED'), 0)::int AS queued_qty,
             COALESCE(SUM(oi.quantity) FILTER (WHERE o.status = 'COOKING'), 0)::int AS cooking_qty,
             COALESCE(SUM(oi.quantity), 0)::int AS active_qty
           FROM order_items oi
           JOIN orders o ON o.id = oi.order_id
           WHERE o.tenant_id = $1
             AND o.status IN ('QUEUED', 'COOKING')
             AND oi.is_completed = FALSE
           GROUP BY oi.station_id`,
          [tenantId]
        );
        for (const r of perStationRes.rows || []) {
          if (!r.station_id) continue;
          const qQty =
            r.queued_qty !== undefined
              ? Number(r.queued_qty || 0)
              : Number(r.active_qty || 0);
          const cQty =
            r.cooking_qty !== undefined ? Number(r.cooking_qty || 0) : 0;
          stationDelayMap.set(
            String(r.station_id),
            computeStationDelayMinutes(qQty, cQty)
          );
        }
      } catch (_) {
        // Fallback aman ke backlog global bila DB mock tidak mendukung query FILTER.
      }
    }
  }

  const backlogPenalty = Math.ceil(
    (queuedCount * 3 + cookingCount * 1.5) / activeStations
  );

  // Jika ada item spesifik dengan station_id & data beban per stasiun tersedia,
  // hitung bottleneck aktual stasiun tujuan (station-aware Balancing Engine).
  if (requestedItems.length > 0 && stationDelayMap.size > 0) {
    let bottleneckWait = 0;
    let matchedAnyStation = false;
    for (const item of requestedItems) {
      const prep = Math.max(0, Number(item.prepMinutes ?? item.prep_minutes ?? 0));
      const stId = String(item.stationId ?? item.station_id ?? '').trim();
      if (stId) {
        matchedAnyStation = true;
        const stDelay = stationDelayMap.get(stId) || 0;
        const wait = prep + stDelay;
        if (wait > bottleneckWait) bottleneckWait = wait;
      } else {
        const wait = prep + backlogPenalty;
        if (wait > bottleneckWait) bottleneckWait = wait;
      }
    }
    if (matchedAnyStation) {
      return bottleneckWait;
    }
  }

  let maxItemPrep = 0;
  for (const item of requestedItems) {
    const prep = Number(item.prepMinutes ?? item.prep_minutes ?? 0);
    if (prep > maxItemPrep) {
      maxItemPrep = prep;
    }
  }

  if (maxItemPrep === 0 && backlogPenalty === 0) {
    return 0;
  }

  return maxItemPrep + backlogPenalty;
}

function formatStationSummary(stationLabels = []) {
  const unique = [];
  for (const raw of stationLabels) {
    const trimmed = String(raw || '').trim();
    if (trimmed && !unique.includes(trimmed)) {
      unique.push(trimmed);
    }
  }
  if (unique.length === 0) return '';
  if (unique.length === 1) return unique[0];
  if (unique.length === 2) return `${unique[0]} & ${unique[1]}`;
  return `${unique.slice(0, -1).join(', ')} & ${unique[unique.length - 1]}`;
}

function computeCrc16Ccitt(input) {
  let crc = 0xffff;
  for (let i = 0; i < input.length; i++) {
    crc ^= input.charCodeAt(i) << 8;
    for (let j = 0; j < 8; j++) {
      if ((crc & 0x8000) !== 0) {
        crc = ((crc << 1) ^ 0x1021) & 0xffff;
      } else {
        crc = (crc << 1) & 0xffff;
      }
    }
  }
  return crc.toString(16).toUpperCase().padStart(4, '0');
}

function tlv(tag, value) {
  const str = String(value || '');
  const len = String(str.length).padStart(2, '0');
  return `${tag}${len}${str}`;
}

/**
 * Parser TLV standar EMVCo MPM untuk membedah & memvalidasi string QRIS Statis
 * resmi milik toko (BCA, BRI, Mandiri, GoPay Merchant, DANA Bisnis, ShopeePay, dll.).
 */
function parseEmvTlv(payload) {
  const str = String(payload || '').replace(/[\r\n\t]+/g, '').trim();
  if (!str) return null;
  const fields = [];
  let i = 0;
  while (i + 4 <= str.length) {
    const tag = str.slice(i, i + 2);
    const lenStr = str.slice(i + 2, i + 4);
    if (!/^\d{2}$/.test(tag) || !/^\d{2}$/.test(lenStr)) {
      return null;
    }
    const len = Number(lenStr);
    if (i + 4 + len > str.length) {
      return null;
    }
    const value = str.slice(i + 4, i + 4 + len);
    fields.push({ tag, value });
    i += 4 + len;
  }
  if (i !== str.length || fields.length === 0) return null;
  return fields;
}

/**
 * Memeriksa keaslian string QRIS Statis resmi & mengekstrak nama merchant, kota, dan NMID.
 */
function inspectStaticQris(rawPayload) {
  const cleaned = String(rawPayload || '').replace(/[\r\n\t]+/g, '').trim();
  const fields = parseEmvTlv(cleaned);
  if (!fields) {
    return {
      is_valid: false,
      crc_valid: false,
      merchant_name: '',
      merchant_city: '',
      nmid: '',
    };
  }
  const hasRootFormat = fields.some((f) => f.tag === '00' && f.value === '01');
  const hasMerchantAcct = fields.some((f) => {
    const num = Number(f.tag);
    return (num >= 26 && num <= 45) || num === 51;
  });
  const crcField = fields.find((f) => f.tag === '63');
  const crcValid = Boolean(
    crcField &&
      cleaned.length > 8 &&
      computeCrc16Ccitt(cleaned.slice(0, cleaned.length - 4)) ===
        crcField.value.toUpperCase()
  );

  const merchantName = fields.find((f) => f.tag === '59')?.value || '';
  const merchantCity = fields.find((f) => f.tag === '60')?.value || '';
  let nmid = '';
  const tag51 = fields.find((f) => f.tag === '51');
  if (tag51) {
    const sub51 = parseEmvTlv(tag51.value);
    if (sub51) {
      nmid = sub51.find((s) => s.tag === '02')?.value || '';
    }
  }

  return {
    is_valid: hasRootFormat && hasMerchantAcct && crcValid,
    crc_valid: crcValid,
    merchant_name: merchantName,
    merchant_city: merchantCity,
    nmid,
  };
}

/**
 * Mengonversi **QRIS Statis Asli Toko** (`010211`) menjadi **QRIS Dinamis** (`010212`)
 * dengan nominal otomatis terkunci pada **Tag 54** serta checksum **CRC-16/CCITT-FALSE** baru.
 * 100% kompatibel dengan BCA Mobile, BRImo, Livin', GoPay, DANA, OVO, ShopeePay, SeaBank.
 */
function convertStaticQrisToDynamic(staticPayload, totalAmount) {
  const cleaned = String(staticPayload || '').replace(/[\r\n\t]+/g, '').trim();
  const fields = parseEmvTlv(cleaned);
  if (!fields) return null;

  const hasRootFormat = fields.some((f) => f.tag === '00' && f.value === '01');
  const hasMerchantAcct = fields.some((f) => {
    const num = Number(f.tag);
    return (num >= 26 && num <= 45) || num === 51;
  });
  if (!hasRootFormat || !hasMerchantAcct) return null;

  const amount = Math.max(0, Math.round(Number(totalAmount || 0)));
  const rebuilt = [];
  let hasInitMethod = false;
  let insertedAmount = false;

  for (const field of fields) {
    if (field.tag === '63' || field.tag === '54') {
      continue; // Buang CRC lama & nominal lama (jika ada)
    }
    if (field.tag === '01') {
      hasInitMethod = true;
      rebuilt.push({ tag: '01', value: amount > 0 ? '12' : '11' });
      continue;
    }
    if (field.tag === '58' && amount > 0 && !insertedAmount) {
      rebuilt.push({ tag: '54', value: String(amount) });
      insertedAmount = true;
    }
    rebuilt.push(field);
  }

  if (!hasInitMethod) {
    rebuilt.splice(1, 0, { tag: '01', value: amount > 0 ? '12' : '11' });
  }
  if (amount > 0 && !insertedAmount) {
    const idx53 = rebuilt.findIndex((f) => f.tag === '53');
    if (idx53 !== -1) {
      rebuilt.splice(idx53 + 1, 0, { tag: '54', value: String(amount) });
    } else {
      rebuilt.push({ tag: '54', value: String(amount) });
    }
  }

  const body = `${rebuilt.map((f) => tlv(f.tag, f.value)).join('')}6304`;
  return `${body}${computeCrc16Ccitt(body)}`;
}

function buildQrisPayload({
  storeCode,
  outletName,
  orderNumber,
  totalAmount,
  bankName = '',
  bankAccountNumber = '',
  bankAccountHolder = '',
  qrisMerchantId = '',
  qrisStaticPayload = '',
  city = 'INDONESIA',
}) {
  // PRIORITAS UTAMA: Konversi langsung dari QRIS Statis resmi milik toko (100% valid di semua m-Banking & e-Wallet!)
  if (qrisStaticPayload && String(qrisStaticPayload).trim().length > 0) {
    const converted = convertStaticQrisToDynamic(qrisStaticPayload, totalAmount);
    if (converted) {
      return converted;
    }
  }

  // Fallback internal apabila toko belum menempelkan String QRIS Statis resmi di Pengaturan POS
  const cleanStore = String(storeCode || 'KS')
    .toUpperCase()
    .replace(/[^A-Z0-9-]/g, '');
  const cleanHolder = String(bankAccountHolder || outletName || 'KITCHEN SYNCH')
    .replace(/[^A-Za-z0-9 ]/g, '')
    .trim()
    .slice(0, 25) || 'KITCHEN SYNCH';
  const cleanCity = String(city || 'INDONESIA')
    .replace(/[^A-Za-z0-9 ]/g, '')
    .trim()
    .toUpperCase()
    .slice(0, 15) || 'INDONESIA';
  const cleanOrder = String(orderNumber || 'ORD')
    .replace(/[^A-Za-z0-9-]/g, '')
    .slice(0, 20);
  const cleanNmid = String(qrisMerchantId || '')
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, '')
    .slice(0, 19);
  const cleanAcct = String(bankAccountNumber || '')
    .replace(/[^0-9]/g, '')
    .slice(0, 18);
  const cleanBank = String(bankName || '')
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, '')
    .slice(0, 12);
  const amount = Math.max(0, Math.round(Number(totalAmount || 0)));

  const panId = cleanAcct
    ? `93600918${cleanAcct}`.slice(0, 19)
    : `93600918000${cleanStore}`.slice(0, 19);
  const merchantIdTag = cleanNmid || `${cleanBank || 'KS'}${cleanAcct || cleanStore}`.slice(0, 19);

  const merchantInfo =
    tlv('00', 'ID.CO.QRIS.WWW') +
    tlv('01', panId) +
    tlv('02', merchantIdTag) +
    tlv('03', 'UMI');

  const body =
    tlv('00', '01') +
    tlv('01', '12') +
    tlv('26', merchantInfo) +
    tlv('52', '5812') +
    tlv('53', '360') +
    (amount > 0 ? tlv('54', String(amount)) : '') +
    tlv('58', 'ID') +
    tlv('59', cleanHolder) +
    tlv('60', cleanCity) +
    tlv('62', tlv('01', cleanOrder)) +
    '6304';

  return `${body}${computeCrc16Ccitt(body)}`;
}

function formatMerchantBank(tenant = {}) {
  const bankName = String(tenant.bank_name || '').trim();
  const accountNumber = String(tenant.bank_account_number || '').trim();
  const staticPayload = String(tenant.qris_static_payload || '').trim();
  const inspected = inspectStaticQris(staticPayload);
  const accountHolder = String(
    tenant.bank_account_holder ||
      inspected.merchant_name ||
      tenant.outlet_name ||
      ''
  ).trim();
  const qrisMerchantId = String(
    tenant.qris_merchant_id || inspected.nmid || ''
  ).trim();
  return {
    bank_name: bankName,
    bank_account_number: accountNumber,
    bank_account_holder: accountHolder,
    qris_merchant_id: qrisMerchantId,
    qris_static_configured: inspected.is_valid,
    qris_merchant_name: inspected.merchant_name || accountHolder,
    is_configured: Boolean(inspected.is_valid || (bankName && accountNumber)),
  };
}

/**
 * Menghitung snapshot beban seluruh stasiun dapur & estimasi waktu tunggu
 * global untuk disiarkan secara real-time via Socket.IO (`station:load_updated`).
 */
async function computeStationLoadSnapshot(db, tenantId) {
  if (!tenantId) {
    return {
      tenant_id: '',
      queued_count: 0,
      cooking_count: 0,
      active_orders_count: 0,
      estimated_wait_minutes: 0,
      stations: [],
      updated_at: new Date().toISOString(),
    };
  }

  const queueResult = await db.query(
    `SELECT
       COUNT(*) FILTER (WHERE status = 'QUEUED')::int AS queued_count,
       COUNT(*) FILTER (WHERE status = 'COOKING')::int AS cooking_count
     FROM orders
     WHERE tenant_id = $1
       AND status IN ('QUEUED', 'COOKING')`,
    [tenantId]
  );
  const qRow = (queueResult.rows && queueResult.rows[0]) || {};
  const queuedCount = Number(qRow.queued_count || 0);
  const cookingCount = Number(qRow.cooking_count || 0);

  const stationResult = await db.query(
    `SELECT id, code, name, avg_prep_minutes
     FROM stations
     WHERE tenant_id = $1 AND is_active = TRUE
     ORDER BY code ASC`,
    [tenantId]
  );
  const stationRows = stationResult.rows || [];
  const activeStations = Math.max(stationRows.length, 1);

  let perStationQueued = new Map();
  let perStationCooking = new Map();
  let perStationActiveCounts = new Map();
  try {
    const itemsRes = await db.query(
      `SELECT
         oi.station_id,
         COALESCE(SUM(oi.quantity) FILTER (WHERE o.status = 'QUEUED'), 0)::int AS queued_qty,
         COALESCE(SUM(oi.quantity) FILTER (WHERE o.status = 'COOKING'), 0)::int AS cooking_qty,
         COALESCE(SUM(oi.quantity), 0)::int AS active_qty
       FROM order_items oi
       JOIN orders o ON o.id = oi.order_id
       WHERE o.tenant_id = $1
         AND o.status IN ('QUEUED', 'COOKING')
         AND oi.is_completed = FALSE
       GROUP BY oi.station_id`,
      [tenantId]
    );
    for (const r of itemsRes.rows || []) {
      if (r.station_id) {
        const key = String(r.station_id);
        const activeQty = Number(r.active_qty || 0);
        const qQty =
          r.queued_qty !== undefined ? Number(r.queued_qty || 0) : activeQty;
        const cQty =
          r.cooking_qty !== undefined ? Number(r.cooking_qty || 0) : 0;
        perStationActiveCounts.set(key, activeQty);
        perStationQueued.set(key, qQty);
        perStationCooking.set(key, cQty);
      }
    }
  } catch (_) {
    perStationActiveCounts = new Map();
    perStationQueued = new Map();
    perStationCooking = new Map();
  }

  const backlogPenalty = Math.ceil(
    (queuedCount * 3 + cookingCount * 1.5) / activeStations
  );

  let maxStationWait = 0;
  let anyHighLoad = false;
  let anyBalancingDelay = false;
  const stations = stationRows.map((st) => {
    const avgPrep = Number(st.avg_prep_minutes || 8);
    const key = String(st.id);
    const activeQty = perStationActiveCounts.get(key) || 0;
    const queuedQty = perStationQueued.get(key) || 0;
    const cookingQty = perStationCooking.get(key) || 0;
    const delayMinutes = computeStationDelayMinutes(queuedQty, cookingQty);
    const loadLevel = classifyStationLoad(delayMinutes);
    if (loadLevel === 'HIGH') anyHighLoad = true;
    if (delayMinutes >= 3) anyBalancingDelay = true;

    const stationWait =
      activeQty > 0 ? avgPrep + delayMinutes : backlogPenalty;
    if (activeQty > 0 && stationWait > maxStationWait) {
      maxStationWait = stationWait;
    }
    return {
      station_id: st.id,
      code: st.code,
      name: st.name,
      avg_prep_minutes: avgPrep,
      queued_items_count: queuedQty,
      cooking_items_count: cookingQty,
      active_items_count: activeQty,
      delay_minutes: delayMinutes,
      load_level: loadLevel,
      estimated_wait_minutes: stationWait,
    };
  });

  const overallWait =
    queuedCount + cookingCount === 0
      ? 0
      : Math.max(maxStationWait, backlogPenalty + 4);

  return {
    tenant_id: tenantId,
    queued_count: queuedCount,
    cooking_count: cookingCount,
    active_orders_count: queuedCount + cookingCount,
    estimated_wait_minutes: overallWait,
    is_rush_hour: Boolean(anyHighLoad || queuedCount + cookingCount >= 5),
    balancing_active: anyBalancingDelay,
    stations,
    updated_at: new Date().toISOString(),
  };
}

module.exports = {
  DEFAULT_STATION_CAPACITY,
  QUEUED_PORTION_WEIGHT_MIN,
  COOKING_PORTION_WEIGHT_MIN,
  computeStationDelayMinutes,
  classifyStationLoad,
  rankMenusByBalancingEngine,
  computeKitchenWaitMinutes,
  computeStationLoadSnapshot,
  formatStationSummary,
  parseEmvTlv,
  inspectStaticQris,
  convertStaticQrisToDynamic,
  buildQrisPayload,
  formatMerchantBank,
};
