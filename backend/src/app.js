const express = require('express');
const cors = require('cors');

const defaultDb = require('./config/db');
const { createSocketManager } = require('./services/socketManager');
const { createPublicRoutes } = require('./routes/publicRoutes');
const { createOrderRoutes } = require('./routes/orderRoutes');
const { createMenuRoutes } = require('./routes/menuRoutes');
const { createAuthAndStationRoutes } = require('./routes/authRoutes');
const { settleOrderPayment } = require('./services/orderSettlement');

function createApp({
  db = defaultDb,
  socketManager = createSocketManager(),
} = {}) {
  const app = express();

  app.use(
    cors({
      origin: '*',
      methods: ['GET', 'POST', 'PATCH', 'PUT', 'DELETE', 'OPTIONS'],
      allowedHeaders: [
        'Content-Type',
        'Authorization',
        'X-Tenant-ID',
        'X-Store-Code',
      ],
    })
  );
  app.use(express.json());

  app.get('/api/health', async (req, res) => {
    let dbOk = false;
    try {
      await db.query('SELECT 1');
      dbOk = true;
    } catch (_) {
      dbOk = false;
    }
    res.json({
      service: 'kitchen-synch-backend',
      status: 'ok',
      database: dbOk ? 'connected' : 'disconnected',
      timestamp: new Date().toISOString(),
    });
  });

  // Public QR Client endpoints
  app.use('/api/public', createPublicRoutes({ db, socketManager }));

  /**
   * POST /api/payments/qris/webhook
   * Callback otomatis dari Payment Gateway / Bank saat dana QRIS masuk ke rekening toko.
   * Melunasi pesanan otomatis tanpa menunggu konfirmasi kasir, langsung kirim ke POS & KDS Dapur.
   */
  app.post('/api/payments/qris/webhook', async (req, res, next) => {
    try {
      const orderId = String(
        req.body?.order_id ||
          req.body?.orderId ||
          req.body?.order_number ||
          req.body?.orderNumber ||
          ''
      )
        .replace(/^#/, '')
        .trim();
      const txStatus = String(
        req.body?.transaction_status || req.body?.status || 'SETTLED'
      )
        .trim()
        .toUpperCase();
      const paymentReference = String(
        req.body?.payment_reference ||
          req.body?.provider_ref ||
          req.body?.reference_id ||
          ''
      ).trim();

      if (!orderId) {
        return res.status(400).json({
          error: 'ORDER_ID_REQUIRED',
          message: 'order_id atau order_number wajib disertakan pada webhook QRIS.',
        });
      }

      if (!['PAID', 'SETTLED', 'SETTLEMENT', 'SUCCESS', 'CAPTURE'].includes(txStatus)) {
        return res.json({ acknowledged: true, ignored: true, status: txStatus });
      }

      const settled = await settleOrderPayment({
        db,
        socketManager,
        orderId,
        paymentReference,
        settledVia: 'QRIS_WEBHOOK',
      });
      if (!settled) {
        return res.status(404).json({
          error: 'ORDER_NOT_FOUND',
          message: 'Pesanan untuk webhook QRIS tidak ditemukan.',
        });
      }

      return res.json({
        acknowledged: true,
        auto_settled: true,
        order: settled.order,
      });
    } catch (err) {
      return next(err);
    }
  });

  // Auth & Stations endpoints
  app.use('/api', createAuthAndStationRoutes({ db }));

  // Orders endpoints (POS Admin & KDS Dapur)
  const orderRouter = createOrderRoutes({ db, socketManager });
  app.use('/api/orders', orderRouter);
  app.use('/api/kds/orders', orderRouter);

  // Menus & Stock control endpoints (POS Admin & KDS Dapur)
  const menuRouter = createMenuRoutes({ db, socketManager });
  app.use('/api/menus', menuRouter);
  app.use('/api/kds/menus', menuRouter);

  app.use((req, res) => {
    res.status(404).json({
      error: 'ENDPOINT_NOT_FOUND',
      message: `Route ${req.method} ${req.originalUrl} tidak ditemukan.`,
    });
  });

  app.use((err, req, res, _next) => {
    console.error('[API Error]', err);
    res.status(err.status || 500).json({
      error: 'INTERNAL_SERVER_ERROR',
      message: err.message || 'Terjadi kesalahan pada server.',
    });
  });

  return { app, socketManager };
}

module.exports = { createApp };
