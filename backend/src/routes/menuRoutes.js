const express = require('express');
const crypto = require('crypto');

const { resolveTenantId } = require('../utils/orderMapper');

function createMenuRoutes({ db, socketManager }) {
  const router = express.Router();

  /**
   * GET /api/menus
   * Mengambil katalog menu milik tenant untuk KDS Kendali Stok Menu & POS Admin.
   */
  router.get('/', async (req, res, next) => {
    try {
      const tenantId = resolveTenantId(req);
      const params = [];
      const whereClause = tenantId ? 'WHERE m.tenant_id = $1' : '';
      if (tenantId) {
        params.push(tenantId);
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
         ${whereClause}
         ORDER BY m.category ASC, m.name ASC`,
        params
      );

      const rows = (result.rows || []).map((row) => {
        const stationLabel = row.station_code
          ? `${row.station_code} ${row.station_name || ''}`.trim()
          : row.station_name || 'Dapur Utama';

        return {
          id: row.id,
          menuId: row.id,
          menu_id: row.id,
          tenant_id: row.tenant_id,
          name: row.name,
          menuName: row.name,
          description: row.description || '',
          category: row.category || '',
          price: Number(row.price),
          prepMinutes: Number(row.prep_minutes || 0),
          prep_minutes: Number(row.prep_minutes || 0),
          stationName: stationLabel,
          station_name: stationLabel,
          image_url: row.image_url || null,
          isAvailable: Boolean(row.is_available),
          is_available: Boolean(row.is_available),
        };
      });

      return res.json(rows);
    } catch (err) {
      return next(err);
    }
  });

  /**
   * PATCH /api/menus/:id/stock & PATCH /api/kds/menus/:id/stock
   * Mengubah status ketersediaan menu (Tersedia / Habis) dan menyiarkan via Socket.IO.
   */
  async function handleUpdateMenuStock(req, res, next) {
    try {
      const menuId = String(req.params.id || '').trim();
      const rawAvail = req.body?.isAvailable ?? req.body?.is_available;

      if (rawAvail === undefined || rawAvail === null) {
        return res.status(400).json({
          error: 'INVALID_STOCK_PAYLOAD',
          message: 'Field isAvailable atau is_available wajib diisi (boolean).',
        });
      }

      const isAvailable =
        typeof rawAvail === 'boolean'
          ? rawAvail
          : String(rawAvail).toLowerCase() === 'true' ||
            String(rawAvail) === '1';

      const updateRes = await db.query(
        `UPDATE menus
         SET is_available = $1,
             updated_at = NOW()
         WHERE id = $2
         RETURNING *`,
        [isAvailable, menuId]
      );

      if (!updateRes.rows || updateRes.rows.length === 0) {
        return res.status(404).json({
          error: 'MENU_NOT_FOUND',
          message: 'Menu tidak ditemukan.',
        });
      }

      const updated = updateRes.rows[0];
      socketManager.emitMenuStockChanged(updated.tenant_id, {
        tenant_id: updated.tenant_id,
        menuId: updated.id,
        menu_id: updated.id,
        isAvailable: Boolean(updated.is_available),
        is_available: Boolean(updated.is_available),
      });

      return res.json({
        id: updated.id,
        menuId: updated.id,
        menu_id: updated.id,
        tenant_id: updated.tenant_id,
        name: updated.name,
        menuName: updated.name,
        isAvailable: Boolean(updated.is_available),
        is_available: Boolean(updated.is_available),
      });
    } catch (err) {
      return next(err);
    }
  }

  router.patch('/:id/stock', handleUpdateMenuStock);

  /**
   * POST /api/menus
   * Menambah menu baru dari POS Admin.
   */
  router.post('/', async (req, res, next) => {
    try {
      const tenantId = resolveTenantId(req) || String(req.body?.tenant_id || '').trim();
      const name = String(req.body?.name || '').trim();
      const category = String(req.body?.category || 'Makanan Utama').trim();
      const price = Number(req.body?.price || 0);
      const prepMinutes = Number(req.body?.prep_minutes ?? req.body?.prepMinutes ?? 8);
      const stationId = req.body?.station_id || req.body?.stationId || null;
      const isAvailable =
        req.body?.is_available ?? req.body?.isAvailable ?? true;

      if (!tenantId || !name) {
        return res.status(400).json({
          error: 'INVALID_MENU_PAYLOAD',
          message: 'tenant_id dan nama menu wajib diisi.',
        });
      }

      const id = crypto.randomUUID();
      await db.query(
        `INSERT INTO menus (id, tenant_id, station_id, name, category, price, prep_minutes, is_available)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
        [id, tenantId, stationId, name, category, price, prepMinutes, Boolean(isAvailable)]
      );

      const created = await db.query(
        `SELECT m.*, s.code AS station_code, s.name AS station_name
         FROM menus m
         LEFT JOIN stations s ON s.id = m.station_id
         WHERE m.id = $1`,
        [id]
      );
      const row = created.rows[0];
      const stationLabel = row.station_code
        ? `${row.station_code} ${row.station_name || ''}`.trim()
        : row.station_name || 'Dapur Utama';

      return res.status(201).json({
        id: row.id,
        menuId: row.id,
        menu_id: row.id,
        tenant_id: row.tenant_id,
        name: row.name,
        menuName: row.name,
        description: row.description || '',
        category: row.category || '',
        price: Number(row.price),
        prepMinutes: Number(row.prep_minutes || 0),
        prep_minutes: Number(row.prep_minutes || 0),
        stationName: stationLabel,
        station_name: stationLabel,
        isAvailable: Boolean(row.is_available),
        is_available: Boolean(row.is_available),
      });
    } catch (err) {
      return next(err);
    }
  });

  /**
   * PATCH /api/menus/:id
   * Mengubah detail menu dari POS Admin.
   */
  router.patch('/:id', async (req, res, next) => {
    try {
      const menuId = String(req.params.id || '').trim();
      const name = req.body?.name != null ? String(req.body.name).trim() : null;
      const category = req.body?.category != null ? String(req.body.category).trim() : null;
      const price = req.body?.price != null ? Number(req.body.price) : null;
      const prepMinutes =
        req.body?.prep_minutes ?? req.body?.prepMinutes;
      const stationId = req.body?.station_id ?? req.body?.stationId;

      const updateRes = await db.query(
        `UPDATE menus
         SET name = COALESCE($1, name),
             category = COALESCE($2, category),
             price = COALESCE($3, price),
             prep_minutes = COALESCE($4, prep_minutes),
             station_id = COALESCE($5, station_id),
             updated_at = NOW()
         WHERE id = $6
         RETURNING id`,
        [
          name,
          category,
          price,
          prepMinutes != null ? Number(prepMinutes) : null,
          stationId || null,
          menuId,
        ]
      );

      if (!updateRes.rows || updateRes.rows.length === 0) {
        return res.status(404).json({ error: 'MENU_NOT_FOUND', message: 'Menu tidak ditemukan.' });
      }

      const fetched = await db.query(
        `SELECT m.*, s.code AS station_code, s.name AS station_name
         FROM menus m
         LEFT JOIN stations s ON s.id = m.station_id
         WHERE m.id = $1`,
        [menuId]
      );
      const row = fetched.rows[0];
      const stationLabel = row.station_code
        ? `${row.station_code} ${row.station_name || ''}`.trim()
        : row.station_name || 'Dapur Utama';

      return res.json({
        id: row.id,
        menuId: row.id,
        menu_id: row.id,
        tenant_id: row.tenant_id,
        name: row.name,
        menuName: row.name,
        description: row.description || '',
        category: row.category || '',
        price: Number(row.price),
        prepMinutes: Number(row.prep_minutes || 0),
        prep_minutes: Number(row.prep_minutes || 0),
        stationName: stationLabel,
        station_name: stationLabel,
        isAvailable: Boolean(row.is_available),
        is_available: Boolean(row.is_available),
      });
    } catch (err) {
      return next(err);
    }
  });

  /**
   * DELETE /api/menus/:id
   * Menghapus menu dari POS Admin.
   */
  router.delete('/:id', async (req, res, next) => {
    try {
      const menuId = String(req.params.id || '').trim();
      const delRes = await db.query(
        `DELETE FROM menus WHERE id = $1 RETURNING id`,
        [menuId]
      );
      if (!delRes.rows || delRes.rows.length === 0) {
        return res.status(404).json({ error: 'MENU_NOT_FOUND', message: 'Menu tidak ditemukan.' });
      }
      return res.json({ deleted: true, id: menuId });
    } catch (err) {
      return next(err);
    }
  });

  return router;
}

module.exports = { createMenuRoutes };
