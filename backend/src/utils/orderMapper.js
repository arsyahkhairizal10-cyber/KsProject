function resolveTenantId(req) {
  return String(
    req.headers['x-tenant-id'] ||
      req.query.tenant_id ||
      req.query.tenantId ||
      req.body?.tenant_id ||
      req.body?.tenantId ||
      ''
  ).trim();
}

function resolveStoreCode(req) {
  return String(
    req.headers['x-store-code'] ||
      req.query.store_code ||
      req.query.storeCode ||
      req.body?.store_code ||
      req.body?.storeCode ||
      ''
  ).trim();
}

function isBarOrDrinkStation(stationCode = '', stationName = '') {
  const combined = `${stationCode} ${stationName}`.toLowerCase();
  return /\b(bar|minuman|beverage|drink|barista)\b/.test(combined);
}

function isBarOrDrinkItem(item = {}) {
  const category = String(
    item.menu_category || item.category || ''
  ).toLowerCase();
  if (/\b(minuman|drink|beverage|kopi|coffee|tea|teh|jus|juice|bar)\b/.test(category)) {
    return true;
  }
  return isBarOrDrinkStation(
    item.station_code || item.stationCode || '',
    item.station_name || item.stationName || ''
  );
}

/**
 * Menyaring payload order khusus untuk layar KDS Dapur:
 * - Menghapus seluruh item Minuman / Stasiun Bar (ditangani langsung Kasir & Barista).
 * - Mengembalikan `null` jika order hanya berisi minuman (0 item makanan dapur).
 */
function filterOrderForKds(orderPayload) {
  if (!orderPayload) return null;
  const allItems = Array.isArray(orderPayload.items) ? orderPayload.items : [];
  const foodItems = allItems.filter((item) => !isBarOrDrinkItem(item));
  if (foodItems.length === 0) {
    return null;
  }
  const firstFood = foodItems.find(
    (item) => item.station_code || item.station_name
  );
  return {
    ...orderPayload,
    stationCode: firstFood?.station_code || orderPayload.stationCode || '',
    stationName: firstFood?.station_name || orderPayload.stationName || 'Dapur Utama',
    items: foodItems,
  };
}

function formatOrderItem(row) {
  return {
    id: row.id,
    menu_id: row.menu_id,
    menuId: row.menu_id,
    menu_category: row.menu_category || row.category || '',
    category: row.menu_category || row.category || '',
    station_id: row.station_id,
    station_code: row.station_code || '',
    station_name: row.station_name || '',
    name: row.menu_name,
    menuName: row.menu_name,
    quantity: Number(row.quantity),
    unit_price: Number(row.unit_price),
    unitPrice: Number(row.unit_price),
    line_total: Number(row.line_total),
    note: row.note || '',
    is_completed: Boolean(row.is_completed),
    isCompleted: Boolean(row.is_completed),
    status: row.status || 'QUEUED',
  };
}

function formatOrderPayload(orderRow, itemRows = []) {
  const mappedItems = itemRows.map(formatOrderItem);
  const firstItemWithStation = mappedItems.find(
    (item) => item.station_code || item.station_name
  );
  const hasBarItems = mappedItems.some(isBarOrDrinkItem);
  const hasKitchenFoodItems = mappedItems.some((item) => !isBarOrDrinkItem(item));
  const isBarOnly = mappedItems.length > 0 && !hasKitchenFoodItems;
  const orderSource = String(orderRow.order_source || 'QR').trim().toUpperCase();

  const createdAtMs = orderRow.created_at
    ? new Date(orderRow.created_at).getTime()
    : Date.now();
  const elapsedSeconds = Math.max(
    0,
    Math.floor((Date.now() - createdAtMs) / 1000)
  );

  const formattedCode = String(orderRow.order_number || orderRow.id).startsWith(
    '#'
  )
    ? String(orderRow.order_number || orderRow.id)
    : `#${orderRow.order_number || orderRow.id}`;

  const tableLabel = orderRow.table_label || 'Dine-In';
  const targetTitle = tableLabel.includes('•')
    ? tableLabel
    : `${tableLabel} • Dine-In`;

  return {
    id: orderRow.id,
    order_id: orderRow.id,
    orderId: orderRow.id,
    tenant_id: orderRow.tenant_id,
    tenantId: orderRow.tenant_id,
    table_id: orderRow.table_id,
    order_number: orderRow.order_number,
    orderNumber: orderRow.order_number,
    orderCode: formattedCode,
    invoice_number: orderRow.invoice_number,
    invoiceNumber: orderRow.invoice_number,
    customer_name: orderRow.customer_name,
    customerName: orderRow.customer_name,
    table_label: tableLabel,
    targetTitle,
    stationCode: firstItemWithStation?.station_code || '',
    stationName: firstItemWithStation?.station_name || 'Dapur Utama',
    station_summary: orderRow.station_summary || '',
    stationSummary: orderRow.station_summary || '',
    payment_method: orderRow.payment_method,
    paymentMethod: orderRow.payment_method,
    payment_status: orderRow.payment_status,
    paymentStatus: orderRow.payment_status,
    payment_reference: orderRow.payment_reference || '',
    paymentReference: orderRow.payment_reference || '',
    payment_settled_at: orderRow.payment_settled_at || null,
    paymentSettledAt: orderRow.payment_settled_at || null,
    order_source: orderSource,
    orderSource,
    is_bar_only: isBarOnly,
    isBarOnly,
    has_bar_items: hasBarItems,
    hasBarItems,
    status: orderRow.status,
    total_amount: Number(orderRow.total_amount),
    totalAmount: Number(orderRow.total_amount),
    estimated_wait_minutes: Number(orderRow.estimated_wait_minutes || 0),
    estimatedWaitMinutes: Number(orderRow.estimated_wait_minutes || 0),
    estimatedMinutes: Number(orderRow.estimated_wait_minutes || 0),
    elapsedSeconds,
    qris_payload: orderRow.qris_payload || null,
    qrisPayload: orderRow.qris_payload || null,
    created_at: orderRow.created_at,
    updated_at: orderRow.updated_at,
    items: mappedItems,
  };
}

async function fetchOrderWithItems(db, orderId, tenantId = null) {
  const params = [orderId];
  let whereSql = `id::text = $1 OR order_number = $1`;
  if (tenantId) {
    params.push(tenantId);
    whereSql = `(id::text = $1 OR order_number = $1) AND tenant_id = $2`;
  }

  const orderResult = await db.query(
    `SELECT * FROM orders WHERE ${whereSql} LIMIT 1`,
    params
  );
  if (!orderResult.rows || orderResult.rows.length === 0) {
    return null;
  }

  const orderRow = orderResult.rows[0];
  const itemsResult = await db.query(
    `SELECT oi.*, s.code AS station_code, s.name AS station_name, m.category AS menu_category
     FROM order_items oi
     LEFT JOIN stations s ON s.id = oi.station_id
     LEFT JOIN menus m ON m.id = oi.menu_id
     WHERE oi.order_id = $1
     ORDER BY oi.id ASC`,
    [orderRow.id]
  );

  return formatOrderPayload(orderRow, itemsResult.rows || []);
}

module.exports = {
  resolveTenantId,
  resolveStoreCode,
  isBarOrDrinkStation,
  isBarOrDrinkItem,
  filterOrderForKds,
  formatOrderItem,
  formatOrderPayload,
  fetchOrderWithItems,
};
