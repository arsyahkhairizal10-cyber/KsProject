/**
 * Balancing Engine — Menghitung estimasi waktu tunggu penyajian dapur secara
 * dinamis berdasarkan antrean tiket aktif (`QUEUED`, `COOKING`) & jumlah
 * stasiun dapur aktif milik tenant.
 */

async function computeKitchenWaitMinutes(db, tenantId, requestedItems = []) {
  let queuedCount = 0;
  let cookingCount = 0;
  let activeStations = 1;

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
  }

  let maxItemPrep = 0;
  for (const item of requestedItems) {
    const prep = Number(item.prepMinutes ?? item.prep_minutes ?? 0);
    if (prep > maxItemPrep) {
      maxItemPrep = prep;
    }
  }

  const backlogPenalty = Math.ceil(
    (queuedCount * 3 + cookingCount * 1.5) / activeStations
  );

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

function buildQrisPayload({ storeCode, orderNumber, totalAmount }) {
  const cleanStore = String(storeCode || 'KS').replace(/[^A-Za-z0-9-]/g, '');
  const cleanOrder = String(orderNumber || 'ORD').replace(/[^A-Za-z0-9-]/g, '');
  const amount = Math.max(0, Number(totalAmount || 0));
  return `00020101021226580014ID.CO.QRIS.WWW011893600918000${cleanStore}540${String(amount).length}${amount}5802ID62140110${cleanOrder}6304`;
}

module.exports = {
  computeKitchenWaitMinutes,
  formatStationSummary,
  buildQrisPayload,
};
