const express = require('express');

const {
  resolveTenantId,
  filterOrderForKds,
  formatOrderPayload,
  fetchOrderWithItems,
} = require('../utils/orderMapper');
const { computeStationLoadSnapshot } = require('../services/balancingEngine');
const { scheduleBarAutoComplete } = require('../services/orderSettlement');

const ALLOWED_ORDER_STATUSES = new Set([
  'PENDING_PAYMENT',
  'QUEUED',
  'COOKING',
  'READY',
  'COMPLETED',
  'CANCELLED',
]);

function normalizeOrderStatus(raw) {
  const upper = String(raw || '').trim().toUpperCase();
  if (upper === 'WAITING') return 'QUEUED';
  if (upper === 'IN_PROGRESS' || upper === 'PREPARING') return 'COOKING';
  if (upper === 'DONE' || upper === 'SERVED') return 'COMPLETED';
  if (upper === 'VOID' || upper === 'CANCELED') return 'CANCELLED';
  return upper;
}

function createOrderRoutes({ db, socketManager }) {
  const router = express.Router();

  /**
   * GET /api/orders & GET /api/kds/orders
   * Mengambil daftar pesanan milik tenant (opsional filter ?status=... atau ?stationId=...).
   */
  async function handleListOrders(req, res, next) {
    try {
      const tenantId = resolveTenantId(req);
      const statusFilter = String(req.query.status || '').trim().toUpperCase();
      const stationId = String(
        req.query.stationId || req.query.station_id || ''
      ).trim();

      const params = [];
      const conditions = [];

      if (tenantId) {
        params.push(tenantId);
        conditions.push(`o.tenant_id = $${params.length}`);
      }

      if (statusFilter) {
        params.push(statusFilter);
        conditions.push(`o.status = $${params.length}`);
      } else if (req.baseUrl.includes('/kds')) {
        conditions.push(`o.status IN ('QUEUED', 'COOKING')`);
      }

      if (stationId && stationId !== 'ALL') {
        params.push(stationId);
        conditions.push(
          `EXISTS (
            SELECT 1 FROM order_items oi_f
            LEFT JOIN stations st_f ON st_f.id = oi_f.station_id
            WHERE oi_f.order_id = o.id
              AND (oi_f.station_id::text = $${params.length} OR st_f.code::text = $${params.length})
          )`
        );
      }

      const whereClause =
        conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';

      const ordersRes = await db.query(
        `SELECT o.*
         FROM orders o
         ${whereClause}
         ORDER BY o.created_at ASC`,
        params
      );

      const orderRows = ordersRes.rows || [];
      if (orderRows.length === 0) {
        return res.json([]);
      }

      const orderIds = orderRows.map((o) => o.id);
      const itemsRes = await db.query(
        `SELECT oi.*, s.code AS station_code, s.name AS station_name, m.category AS menu_category
         FROM order_items oi
         LEFT JOIN stations s ON s.id = oi.station_id
         LEFT JOIN menus m ON m.id = oi.menu_id
         WHERE oi.order_id = ANY($1::uuid[])
         ORDER BY oi.id ASC`,
        [orderIds]
      );

      const itemsByOrder = new Map();
      for (const item of itemsRes.rows || []) {
        const list = itemsByOrder.get(item.order_id) || [];
        list.push(item);
        itemsByOrder.set(item.order_id, list);
      }

      const isKdsEndpoint = req.baseUrl.includes('/kds');
      let payload = orderRows.map((row) =>
        formatOrderPayload(row, itemsByOrder.get(row.id) || [])
      );
      if (isKdsEndpoint) {
        // KDS Dapur hanya menampilkan item makanan (tanpa Minuman / Stasiun Bar)
        payload = payload.map(filterOrderForKds).filter(Boolean);
      }

      return res.json(payload);
    } catch (err) {
      return next(err);
    }
  }

  /**
   * PATCH /api/orders/:id/status & PATCH /api/kds/orders/:id/status
   * Memperbarui status pesanan (Kasir konfirmasi bayar -> QUEUED, KDS -> COOKING / COMPLETED).
   */
  async function handleUpdateOrderStatus(req, res, next) {
    try {
      const orderId = String(req.params.id || '').replace(/^#/, '').trim();
      const nextStatus = normalizeOrderStatus(req.body?.status);

      if (!ALLOWED_ORDER_STATUSES.has(nextStatus)) {
        return res.status(400).json({
          error: 'INVALID_STATUS',
          message:
            'Status harus berupa PENDING_PAYMENT, QUEUED, COOKING, READY, COMPLETED, atau CANCELLED.',
        });
      }

      const existing = await fetchOrderWithItems(db, orderId);
      if (!existing) {
        return res.status(404).json({
          error: 'ORDER_NOT_FOUND',
          message: 'Pesanan tidak ditemukan.',
        });
      }

      const hasKitchenFoodItems = filterOrderForKds(existing) !== null;
      const orderSource = String(existing.order_source || 'QR').toUpperCase();
      let effectiveStatus = nextStatus;
      let nextPaymentStatus = existing.payment_status;

      if (nextStatus === 'CANCELLED') {
        nextPaymentStatus = 'CANCELLED';
      } else if (nextStatus !== 'PENDING_PAYMENT') {
        nextPaymentStatus = 'PAID';
        // Pesanan khusus Minuman / Stasiun Bar tidak pernah masuk KDS Dapur:
        // - Sumber POS Manual -> langsung COMPLETED (0 klik tambahan kasir saat ramai).
        // - Sumber QR Meja -> COOKING ("Sedang Disiapkan di Bar") lalu auto-complete sesuai estimasi.
        if (nextStatus === 'QUEUED' && !hasKitchenFoodItems) {
          effectiveStatus = orderSource === 'POS' ? 'COMPLETED' : 'COOKING';
        }
      }

      await db.query(
        `UPDATE orders
         SET status = $1,
             payment_status = $2::varchar,
             payment_settled_at = CASE WHEN $2::varchar = 'PAID' AND payment_settled_at IS NULL THEN NOW() ELSE payment_settled_at END,
             updated_at = NOW()
         WHERE id = $3`,
        [effectiveStatus, nextPaymentStatus, existing.id]
      );

      if (effectiveStatus === 'COMPLETED' || effectiveStatus === 'READY') {
        await db.query(
          `UPDATE order_items
           SET is_completed = TRUE, status = 'COMPLETED'
           WHERE order_id = $1`,
          [existing.id]
        );
      } else if (effectiveStatus === 'COOKING') {
        await db.query(
          `UPDATE order_items
           SET status = 'COOKING'
           WHERE order_id = $1 AND is_completed = FALSE`,
          [existing.id]
        );
      }

      const updated = await fetchOrderWithItems(db, existing.id);
      const newlyQueuedForKds =
        existing.status === 'PENDING_PAYMENT' &&
        effectiveStatus === 'QUEUED' &&
        hasKitchenFoodItems;

      socketManager.emitOrderStatusUpdated(
        updated.tenant_id,
        updated.id,
        updated,
        { notifyNewKdsTicket: newlyQueuedForKds }
      );

      if (
        existing.status === 'PENDING_PAYMENT' &&
        !hasKitchenFoodItems &&
        orderSource === 'QR' &&
        effectiveStatus === 'COOKING'
      ) {
        scheduleBarAutoComplete({ db, socketManager, order: updated });
      }

      if (typeof socketManager.emitStationLoadUpdated === 'function') {
        try {
          const loadSnapshot = await computeStationLoadSnapshot(
            db,
            updated.tenant_id
          );
          socketManager.emitStationLoadUpdated(updated.tenant_id, loadSnapshot);
        } catch (_) {
          // Abaikan bila snapshot beban stasiun gagal dihitung sementara.
        }
      }

      const responsePayload = req.baseUrl.includes('/kds')
        ? filterOrderForKds(updated) || updated
        : updated;
      return res.json(responsePayload);
    } catch (err) {
      return next(err);
    }
  }

  /**
   * PATCH /api/kds/orders/:orderId/items/:itemId
   * Menandai check-off item individual pada kartu KDS.
   */
  async function handleToggleOrderItem(req, res, next) {
    try {
      const orderId = String(req.params.orderId || '').replace(/^#/, '').trim();
      const itemId = String(req.params.itemId || '').trim();
      const isCompleted = Boolean(
        req.body?.isCompleted ?? req.body?.is_completed ?? true
      );

      const existing = await fetchOrderWithItems(db, orderId);
      if (!existing) {
        return res.status(404).json({
          error: 'ORDER_NOT_FOUND',
          message: 'Pesanan tidak ditemukan.',
        });
      }

      await db.query(
        `UPDATE order_items
         SET is_completed = $1,
             status = $2
         WHERE id = $3 AND order_id = $4`,
        [
          isCompleted,
          isCompleted ? 'COMPLETED' : 'COOKING',
          itemId,
          existing.id,
        ]
      );

      if (isCompleted && existing.status === 'QUEUED') {
        await db.query(
          `UPDATE orders SET status = 'COOKING', updated_at = NOW() WHERE id = $1`,
          [existing.id]
        );
      }

      const updated = await fetchOrderWithItems(db, existing.id);
      socketManager.emitOrderStatusUpdated(
        updated.tenant_id,
        updated.id,
        updated
      );

      if (typeof socketManager.emitStationLoadUpdated === 'function') {
        try {
          const loadSnapshot = await computeStationLoadSnapshot(
            db,
            updated.tenant_id
          );
          socketManager.emitStationLoadUpdated(updated.tenant_id, loadSnapshot);
        } catch (_) {
          // Abaikan bila snapshot beban stasiun gagal dihitung sementara.
        }
      }

      const responsePayload = req.baseUrl.includes('/kds')
        ? filterOrderForKds(updated) || updated
        : updated;
      return res.json(responsePayload);
    } catch (err) {
      return next(err);
    }
  }

  router.get('/', handleListOrders);
  router.patch('/:id/status', handleUpdateOrderStatus);
  router.patch('/:orderId/items/:itemId', handleToggleOrderItem);

  return router;
}

module.exports = { createOrderRoutes };
