const express = require('express');
const crypto = require('crypto');

const {
  computeKitchenWaitMinutes,
  computeStationLoadSnapshot,
  rankMenusByBalancingEngine,
  formatStationSummary,
  buildQrisPayload,
  formatMerchantBank,
} = require('../services/balancingEngine');
const { settleOrderPayment } = require('../services/orderSettlement');
const {
  formatOrderPayload,
  fetchOrderWithItems,
} = require('../utils/orderMapper');

function createPublicRoutes({ db, socketManager }) {
  const router = express.Router();

  /**
   * 1. GET /api/public/outlet-table/:storeCode/:tableToken
   * Memvalidasi QR meja dari URL dan mengembalikan profil outlet, meja, dan tenant_id.
   */
  router.get('/outlet-table/:storeCode/:tableToken', async (req, res, next) => {
    try {
      const storeCode = String(req.params.storeCode || '').trim();
      const tableToken = String(req.params.tableToken || '').trim();

      const result = await db.query(
        `SELECT
           t.id AS tenant_id,
           t.store_code,
           t.outlet_name,
           t.email,
           t.address,
           t.city,
           t.bank_name,
           t.bank_account_number,
           t.bank_account_holder,
           t.qris_merchant_id,
           t.qris_static_payload,
           tb.id AS table_id,
           tb.table_number,
           tb.table_label,
           tb.table_token
         FROM tables tb
         JOIN tenants t ON t.id = tb.tenant_id
         WHERE LOWER(t.store_code) = LOWER($1)
           AND LOWER(tb.table_token) = LOWER($2)
           AND t.is_active = TRUE
           AND tb.is_active = TRUE
         LIMIT 1`,
        [storeCode, tableToken]
      );

      if (!result.rows || result.rows.length === 0) {
        return res.status(404).json({
          error: 'OUTLET_TABLE_NOT_FOUND',
          message: 'QR Code Meja tidak valid atau tidak ditemukan.',
        });
      }

      const row = result.rows[0];
      const estimatedWaitMinutes = await computeKitchenWaitMinutes(
        db,
        row.tenant_id
      );

      return res.json({
        tenant_id: row.tenant_id,
        store_code: row.store_code,
        outlet_name: row.outlet_name,
        table_id: row.table_id,
        table_number: row.table_number,
        table_label: row.table_label,
        table_token: row.table_token,
        estimated_wait_minutes: estimatedWaitMinutes,
        merchant_bank: formatMerchantBank(row),
      });
    } catch (err) {
      return next(err);
    }
  });

  /**
   * 2. GET /api/public/menus?tenant_id=...
   * Mengambil katalog menu aktif tenant beserta kategori & estimasi waktu tunggu dapur.
   */
  router.get('/menus', async (req, res, next) => {
    try {
      const tenantId = String(
        req.query.tenant_id || req.query.tenantId || req.headers['x-tenant-id'] || ''
      ).trim();

      if (!tenantId) {
        return res.status(400).json({
          error: 'TENANT_ID_REQUIRED',
          message: 'Parameter tenant_id wajib disertakan.',
        });
      }

      const result = await db.query(
        `SELECT
           m.id,
           m.tenant_id,
           m.station_id,
           m.name,
           m.description,
           m.category,
           m.price,
           m.prep_minutes,
           m.image_url,
           m.is_available,
           s.code AS station_code,
           s.name AS station_name
         FROM menus m
         LEFT JOIN stations s ON s.id = m.station_id
         WHERE m.tenant_id = $1
         ORDER BY m.category ASC, m.name ASC`,
        [tenantId]
      );

      const rows = result.rows || [];
      const categories = [];
      const menus = rows.map((row) => {
        if (row.category && !categories.includes(row.category)) {
          categories.push(row.category);
        }
        const stationLabel = row.station_code
          ? `${row.station_code} ${row.station_name || ''}`.trim()
          : row.station_name || '';

        return {
          id: row.id,
          menu_id: row.id,
          name: row.name,
          description: row.description || '',
          category: row.category || '',
          price: Number(row.price),
          prep_minutes: Number(row.prep_minutes || 0),
          prepMinutes: Number(row.prep_minutes || 0),
          station_id: row.station_id,
          station_name: stationLabel,
          stationName: stationLabel,
          image_url: row.image_url || null,
          is_available: Boolean(row.is_available),
          isAvailable: Boolean(row.is_available),
        };
      });

      const loadSnapshot = await computeStationLoadSnapshot(db, tenantId);
      const rankedMenus = rankMenusByBalancingEngine(menus, loadSnapshot);
      const estimatedWaitMinutes =
        loadSnapshot.active_orders_count > 0
          ? loadSnapshot.estimated_wait_minutes
          : await computeKitchenWaitMinutes(db, tenantId);

      return res.json({
        estimated_wait_minutes: estimatedWaitMinutes,
        is_rush_hour: Boolean(loadSnapshot.is_rush_hour),
        balancing_active: Boolean(loadSnapshot.balancing_active),
        station_loads: loadSnapshot.stations || [],
        categories,
        menus: rankedMenus,
      });
    } catch (err) {
      return next(err);
    }
  });

  /**
   * 3. POST /api/public/orders
   * Pay-First Gate (tanpa pajak PB1/PPN) & Balancing Engine estimasi waktu masak.
   */
  router.post('/orders', async (req, res, next) => {
    const client = await db.getClient();
    try {
      const body = req.body || {};
      const tenantId = String(
        body.tenant_id || body.tenantId || req.headers['x-tenant-id'] || ''
      ).trim();
      const customerName = String(
        body.customer_name || body.customerName || ''
      ).trim();
      const paymentMethod = String(
        body.payment_method || body.paymentMethod || 'QRIS'
      )
        .trim()
        .toUpperCase();
      const rawItems = Array.isArray(body.items) ? body.items : [];

      if (!tenantId || !customerName || rawItems.length === 0) {
        client.release();
        return res.status(400).json({
          error: 'INVALID_ORDER_PAYLOAD',
          message:
            'tenant_id, customer_name, dan minimal 1 item pesanan wajib diisi.',
        });
      }

      if (paymentMethod !== 'QRIS' && paymentMethod !== 'CASHIER') {
        client.release();
        return res.status(400).json({
          error: 'INVALID_PAYMENT_METHOD',
          message: 'Metode pembayaran harus QRIS atau CASHIER.',
        });
      }

      await client.query('BEGIN');

      const tenantResult = await client.query(
        `SELECT id, store_code, outlet_name, city,
                bank_name, bank_account_number, bank_account_holder, qris_merchant_id, qris_static_payload
         FROM tenants WHERE id = $1 LIMIT 1`,
        [tenantId]
      );
      if (!tenantResult.rows || tenantResult.rows.length === 0) {
        await client.query('ROLLBACK');
        client.release();
        return res.status(404).json({
          error: 'TENANT_NOT_FOUND',
          message: 'Outlet tidak ditemukan.',
        });
      }
      const tenant = tenantResult.rows[0];

      // Resolusi meja jika tersedia
      let resolvedTableId = body.table_id || body.tableId || null;
      let resolvedTableLabel = String(
        body.table_label || body.tableLabel || 'Dine-In'
      ).trim();
      const tableToken = String(
        body.table_token || body.tableToken || ''
      ).trim();

      if (tableToken && !resolvedTableId) {
        const tableRes = await client.query(
          `SELECT id, table_label FROM tables
           WHERE tenant_id = $1 AND LOWER(table_token) = LOWER($2)
           LIMIT 1`,
          [tenantId, tableToken]
        );
        if (tableRes.rows && tableRes.rows.length > 0) {
          resolvedTableId = tableRes.rows[0].id;
          resolvedTableLabel = tableRes.rows[0].table_label;
        }
      }

      // Ambil katalog menu & validasi stok serta harga asli dari PostgreSQL (tanpa pajak)
      const menuIds = rawItems.map((i) =>
        String(i.menu_id || i.menuId || '').trim()
      );
      const menuRes = await client.query(
        `SELECT
           m.id, m.name, m.category, m.price, m.prep_minutes, m.is_available,
           m.station_id, s.code AS station_code, s.name AS station_name
         FROM menus m
         LEFT JOIN stations s ON s.id = m.station_id
         WHERE m.tenant_id = $1 AND m.id = ANY($2::uuid[])`,
        [tenantId, menuIds]
      );

      const menuById = new Map((menuRes.rows || []).map((m) => [m.id, m]));
      const preparedItems = [];
      const stationLabels = [];
      let totalAmount = 0;

      for (const reqItem of rawItems) {
        const mId = String(reqItem.menu_id || reqItem.menuId || '').trim();
        const qty = Number(reqItem.quantity || 0);
        const menu = menuById.get(mId);

        if (!menu || !Number.isInteger(qty) || qty <= 0) {
          await client.query('ROLLBACK');
          client.release();
          return res.status(400).json({
            error: 'INVALID_MENU_ITEM',
            message: `Item menu tidak valid atau tidak ditemukan (${mId}).`,
          });
        }

        if (!menu.is_available) {
          await client.query('ROLLBACK');
          client.release();
          return res.status(409).json({
            error: 'MENU_OUT_OF_STOCK',
            message: `Stok menu "${menu.name}" sedang habis.`,
          });
        }

        const unitPrice = Number(menu.price);
        const lineTotal = unitPrice * qty;
        totalAmount += lineTotal;

        const stLabel = menu.station_code
          ? `${menu.station_code} ${menu.station_name || ''}`.trim()
          : menu.station_name || '';
        if (stLabel) stationLabels.push(stLabel);

        preparedItems.push({
          id: crypto.randomUUID(),
          menuId: menu.id,
          menuCategory: menu.category || '',
          stationId: menu.station_id,
          stationCode: menu.station_code || '',
          stationName: menu.station_name || '',
          menuName: menu.name,
          quantity: qty,
          unitPrice,
          lineTotal,
          prepMinutes: Number(menu.prep_minutes || 0),
          note: reqItem.note ? String(reqItem.note).trim() : null,
        });
      }

      const estimatedWaitMinutes = await computeKitchenWaitMinutes(
        client,
        tenantId,
        preparedItems
      );
      const stationSummary = formatStationSummary(stationLabels);

      const seqSuffix = Math.floor(100 + (Date.now() % 900));
      const randHex = crypto.randomBytes(1).toString('hex').toUpperCase();
      const orderId = crypto.randomUUID();
      const orderNumber = `QR-${seqSuffix}${randHex}`;
      const invoiceNumber = `INV-${tenant.store_code}-${orderNumber}`;
      const orderSource = String(
        body.order_source || body.orderSource || 'QR'
      )
        .trim()
        .toUpperCase() === 'POS'
        ? 'POS'
        : 'QR';
      const merchantBank = formatMerchantBank(tenant);
      const qrisPayload =
        paymentMethod === 'QRIS'
          ? buildQrisPayload({
              storeCode: tenant.store_code,
              outletName: tenant.outlet_name,
              orderNumber,
              totalAmount,
              bankName: tenant.bank_name,
              bankAccountNumber: tenant.bank_account_number,
              bankAccountHolder: tenant.bank_account_holder,
              qrisMerchantId: tenant.qris_merchant_id,
              qrisStaticPayload: tenant.qris_static_payload,
              city: tenant.city,
            })
          : null;

      const orderInsert = await client.query(
        `INSERT INTO orders (
           id, tenant_id, table_id, order_number, invoice_number,
           customer_name, table_label, payment_method, payment_status, status,
           total_amount, estimated_wait_minutes, qris_payload, station_summary, order_source
         )
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 'UNPAID', 'PENDING_PAYMENT', $9, $10, $11, $12, $13)
         RETURNING *`,
        [
          orderId,
          tenantId,
          resolvedTableId,
          orderNumber,
          invoiceNumber,
          customerName,
          resolvedTableLabel,
          paymentMethod,
          totalAmount,
          estimatedWaitMinutes,
          qrisPayload,
          stationSummary,
          orderSource,
        ]
      );

      const insertedItems = [];
      for (const item of preparedItems) {
        const itemRes = await client.query(
          `INSERT INTO order_items (
             id, order_id, menu_id, station_id, menu_name,
             quantity, unit_price, line_total, note, is_completed, status
           )
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, FALSE, 'QUEUED')
           RETURNING *`,
          [
            item.id,
            orderId,
            item.menuId,
            item.stationId,
            item.menuName,
            item.quantity,
            item.unitPrice,
            item.lineTotal,
            item.note,
          ]
        );
        insertedItems.push({
          ...itemRes.rows[0],
          menu_category: item.menuCategory,
          station_code: item.stationCode,
          station_name: item.stationName,
        });
      }

      await client.query('COMMIT');
      client.release();

      const fullPayload = {
        ...formatOrderPayload(orderInsert.rows[0], insertedItems),
        merchant_bank: merchantBank,
      };
      // Hanya pesanan Bayar Tunai di Kasir dari QR Meja yang masuk antrean verifikasi kasir.
      // Pesanan QRIS otomatis diproses saat dana masuk ke rekening toko (tanpa menunggu kasir).
      if (paymentMethod === 'CASHIER' && orderSource === 'QR') {
        socketManager.emitOrderCreated(tenantId, fullPayload);
      }

      if (typeof socketManager.emitStationLoadUpdated === 'function') {
        try {
          const loadSnapshot = await computeStationLoadSnapshot(db, tenantId);
          socketManager.emitStationLoadUpdated(tenantId, loadSnapshot);
        } catch (_) {
          // Abaikan jika snapshot beban stasiun gagal sementara.
        }
      }

      return res.status(201).json({
        ...fullPayload,
        expires_in_seconds: paymentMethod === 'QRIS' ? 300 : 900,
      });
    } catch (err) {
      try {
        await client.query('ROLLBACK');
      } catch (_) {
        // ignore rollback error
      }
      client.release();
      return next(err);
    }
  });

  /**
   * 4. GET /api/public/orders/:orderId
   * Mengambil status pesanan & pembayaran terbaru oleh pelanggan QR Client.
   */
  router.get('/orders/:orderId', async (req, res, next) => {
    try {
      const orderId = String(req.params.orderId || '').trim();
      const tenantId =
        String(req.query.tenant_id || req.headers['x-tenant-id'] || '').trim() ||
        null;

      let order = await fetchOrderWithItems(db, orderId, tenantId);
      if (!order) {
        return res.status(404).json({
          error: 'ORDER_NOT_FOUND',
          message: 'Pesanan tidak ditemukan.',
        });
      }

      // Auto-complete lazy untuk pesanan QR khusus minuman yang estimasi racik bar-nya telah tercapai
      if (
        order.is_bar_only &&
        order.order_source === 'QR' &&
        order.status === 'COOKING' &&
        order.payment_settled_at
      ) {
        const settledMs = new Date(order.payment_settled_at).getTime();
        const prepMs = Math.max(1, Number(order.estimated_wait_minutes || 3)) * 60 * 1000;
        if (Number.isFinite(settledMs) && Date.now() - settledMs >= prepMs) {
          await db.query(
            `UPDATE orders SET status = 'COMPLETED', updated_at = NOW() WHERE id = $1`,
            [order.id]
          );
          await db.query(
            `UPDATE order_items SET is_completed = TRUE, status = 'COMPLETED' WHERE order_id = $1`,
            [order.id]
          );
          order = (await fetchOrderWithItems(db, order.id, tenantId)) || order;
        }
      }

      return res.json(order);
    } catch (err) {
      return next(err);
    }
  });

  /**
   * 4b. POST /api/public/orders/:orderId/verify-qris
   * Verifikasi otomatis dana QRIS masuk ke rekening toko (tanpa menunggu konfirmasi kasir).
   * Pesanan otomatis masuk ke POS Kasir dan langsung diteruskan ke KDS Dapur (jika ada item makanan).
   */
  router.post('/orders/:orderId/verify-qris', async (req, res, next) => {
    try {
      const orderId = String(req.params.orderId || '').replace(/^#/, '').trim();
      const paymentReference = String(
        req.body?.payment_reference || req.body?.paymentReference || ''
      ).trim();

      const existing = await fetchOrderWithItems(db, orderId);
      if (!existing) {
        return res.status(404).json({
          error: 'ORDER_NOT_FOUND',
          message: 'Pesanan tidak ditemukan.',
        });
      }

      if (String(existing.payment_method || '').toUpperCase() !== 'QRIS') {
        return res.status(400).json({
          error: 'NOT_QRIS_ORDER',
          message: 'Endpoint ini khusus verifikasi otomatis pembayaran QRIS.',
        });
      }

      const settled = await settleOrderPayment({
        db,
        socketManager,
        orderId: existing.id,
        paymentReference,
        settledVia: 'QRIS_AUTO',
      });

      return res.json({
        ...settled.order,
        auto_settled: true,
        already_settled: settled.alreadySettled,
      });
    } catch (err) {
      return next(err);
    }
  });

  /**
   * 5. GET /api/public/station-load?tenant_id=...
   * Mengambil snapshot beban stasiun dapur & estimasi waktu tunggu terkini.
   */
  router.get('/station-load', async (req, res, next) => {
    try {
      const tenantId = String(
        req.query.tenant_id || req.headers['x-tenant-id'] || ''
      ).trim();
      if (!tenantId) {
        return res.status(400).json({
          error: 'TENANT_ID_REQUIRED',
          message: 'Query tenant_id wajib disertakan.',
        });
      }
      const snapshot = await computeStationLoadSnapshot(db, tenantId);
      return res.json(snapshot);
    } catch (err) {
      return next(err);
    }
  });

  return router;
}

module.exports = { createPublicRoutes };
