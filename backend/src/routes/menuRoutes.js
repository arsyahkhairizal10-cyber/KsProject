const express = require('express');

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

  return router;
}

module.exports = { createMenuRoutes };
