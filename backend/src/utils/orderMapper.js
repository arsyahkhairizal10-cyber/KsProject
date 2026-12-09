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

function formatOrderItem(row) {
  return {
    id: row.id,
    menu_id: row.menu_id,
    menuId: row.menu_id,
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
    `SELECT oi.*, s.code AS station_code, s.name AS station_name
     FROM order_items oi
     LEFT JOIN stations s ON s.id = oi.station_id
     WHERE oi.order_id = $1
     ORDER BY oi.id ASC`,
    [orderRow.id]
  );

  return formatOrderPayload(orderRow, itemsResult.rows || []);
}

module.exports = {
  resolveTenantId,
  resolveStoreCode,
  formatOrderItem,
  formatOrderPayload,
  fetchOrderWithItems,
};
