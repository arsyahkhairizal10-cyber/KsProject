const express = require('express');
const crypto = require('crypto');

const { resolveTenantId } = require('../utils/orderMapper');

function createAuthAndStationRoutes({ db }) {
  const router = express.Router();

  /**
   * POST /api/auth/device-login
   * Autentikasi perangkat tablet KDS / POS dengan Store Code / Email & PIN 4 digit.
   */
  router.post('/auth/device-login', async (req, res, next) => {
    try {
      const storeCodeOrEmail = String(
        req.body?.storeCodeOrEmail || req.body?.store_code || ''
      ).trim();
      const pin = String(req.body?.pin || req.body?.pin_code || '').trim();

      if (!storeCodeOrEmail || !pin) {
        return res.status(400).json({
          error: 'INVALID_CREDENTIALS_INPUT',
          message: 'Kode toko/email dan PIN 4 digit wajib diisi.',
        });
      }

      const tenantRes = await db.query(
        `SELECT id, store_code, outlet_name, email, address
         FROM tenants
         WHERE (LOWER(store_code) = LOWER($1) OR LOWER(email) = LOWER($1))
           AND is_active = TRUE
         LIMIT 1`,
        [storeCodeOrEmail]
      );

      if (!tenantRes.rows || tenantRes.rows.length === 0) {
        return res.status(404).json({
          error: 'OUTLET_NOT_FOUND',
          message: 'Outlet tidak ditemukan atau tidak aktif.',
        });
      }

      const tenant = tenantRes.rows[0];
      const userRes = await db.query(
        `SELECT id, name, role, pin_code
         FROM users
         WHERE tenant_id = $1 AND pin_code = $2 AND is_active = TRUE
         LIMIT 1`,
        [tenant.id, pin]
      );

      if (!userRes.rows || userRes.rows.length === 0) {
        return res.status(401).json({
          error: 'INVALID_PIN',
          message: 'PIN staf tidak valid untuk outlet ini.',
        });
      }

      const user = userRes.rows[0];
      const stationsRes = await db.query(
        `SELECT id, code, name, avg_prep_minutes
         FROM stations
         WHERE tenant_id = $1 AND is_active = TRUE
         ORDER BY code ASC`,
        [tenant.id]
      );

      const sessionToken = crypto
        .createHash('sha256')
        .update(`${tenant.id}:${user.id}:${Date.now()}`)
        .digest('hex');

      return res.json({
        tenant_id: tenant.id,
        token: sessionToken,
        outlet: {
          id: tenant.id,
          tenant_id: tenant.id,
          store_code: tenant.store_code,
          outlet_name: tenant.outlet_name,
          cafe_name: tenant.outlet_name,
          email: tenant.email,
          address: tenant.address || '',
        },
        user: {
          id: user.id,
          name: user.name,
          role: user.role,
        },
        stations: stationsRes.rows || [],
      });
    } catch (err) {
      return next(err);
    }
  });

  /**
   * GET /api/stations & GET /api/kds/stations
   * Mengambil daftar stasiun dapur aktif milik tenant.
   */
  async function handleListStations(req, res, next) {
    try {
      const tenantId = resolveTenantId(req);
      if (!tenantId) {
        return res.json([]);
      }

      const result = await db.query(
        `SELECT id, code, name, avg_prep_minutes, is_active
         FROM stations
         WHERE tenant_id = $1 AND is_active = TRUE
         ORDER BY code ASC`,
        [tenantId]
      );

      return res.json(result.rows || []);
    } catch (err) {
      return next(err);
    }
  }

  router.get('/stations', handleListStations);
  router.get('/kds/stations', handleListStations);

  return router;
}

module.exports = { createAuthAndStationRoutes };
