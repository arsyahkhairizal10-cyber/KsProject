const express = require('express');
const crypto = require('crypto');

const { resolveTenantId, isBarOrDrinkStation } = require('../utils/orderMapper');
const {
  hashPassword,
  verifyPassword,
  signSessionToken,
  generateStoreCode,
} = require('../utils/authSecurity');

const VALID_ROLES = new Set(['OWNER', 'CASHIER', 'HEAD_CHEF', 'CHEF']);

function formatOutletRow(tenant) {
  return {
    id: tenant.id,
    tenant_id: tenant.id,
    store_code: tenant.store_code,
    outlet_name: tenant.outlet_name,
    cafe_name: tenant.outlet_name,
    business_type: tenant.business_type || 'Restoran',
    owner_name: tenant.owner_name || '',
    phone: tenant.phone || '',
    city: tenant.city || '',
    email: tenant.email,
    address: tenant.address || '',
    currency: tenant.currency || 'IDR',
    timezone: tenant.timezone || 'Asia/Jakarta',
    bank_name: tenant.bank_name || '',
    bank_account_number: tenant.bank_account_number || '',
    bank_account_holder: tenant.bank_account_holder || '',
    qris_merchant_id: tenant.qris_merchant_id || '',
    qris_static_payload: tenant.qris_static_payload || '',
  };
}

function createAuthAndStationRoutes({ db }) {
  const router = express.Router();

  /**
   * POST /api/auth/register
   * Registrasi SaaS lengkap untuk perusahaan/bisnis F&B baru (Multi-Tenant).
   */
  router.post('/auth/register', async (req, res, next) => {
    try {
      const outletName = String(
        req.body?.outlet_name || req.body?.outletName || ''
      ).trim();
      const businessType = String(
        req.body?.business_type || req.body?.businessType || 'Restoran'
      ).trim();
      const ownerName = String(
        req.body?.owner_name || req.body?.ownerName || ''
      ).trim();
      const email = String(req.body?.email || '').trim().toLowerCase();
      const password = String(req.body?.password || '');
      const phone = String(req.body?.phone || '').trim();
      const city = String(req.body?.city || '').trim();
      const address = String(req.body?.address || '').trim();
      const bankName = String(
        req.body?.bank_name || req.body?.bankName || ''
      ).trim();
      const bankAccountNumber = String(
        req.body?.bank_account_number || req.body?.bankAccountNumber || ''
      ).trim();
      const bankAccountHolder = String(
        req.body?.bank_account_holder || req.body?.bankAccountHolder || outletName
      ).trim();
      const qrisMerchantId = String(
        req.body?.qris_merchant_id || req.body?.qrisMerchantId || ''
      ).trim();
      const qrisStaticPayload = String(
        req.body?.qris_static_payload || req.body?.qrisStaticPayload || ''
      )
        .replace(/[\r\n\t]+/g, '')
        .trim();
      const pinCode = String(
        req.body?.pin_code || req.body?.pinCode || req.body?.pin || ''
      ).trim();
      const initialTableCount = Math.max(
        0,
        Math.min(
          50,
          Number(
            req.body?.initial_table_count ?? req.body?.initialTableCount ?? 0
          ) || 0
        )
      );
      const requestedStations = Array.isArray(req.body?.stations)
        ? req.body.stations
        : null;

      if (!outletName || !ownerName || !email || !password) {
        return res.status(400).json({
          error: 'INCOMPLETE_REGISTRATION',
          message:
            'Nama usaha, nama pemilik, email bisnis, dan password wajib diisi.',
        });
      }
      if (!email.includes('@') || !email.includes('.')) {
        return res.status(400).json({
          error: 'INVALID_EMAIL',
          message: 'Format email bisnis tidak valid.',
        });
      }
      if (password.length < 6) {
        return res.status(400).json({
          error: 'WEAK_PASSWORD',
          message: 'Password minimal harus terdiri dari 6 karakter.',
        });
      }
      if (!/^\d{4}$/.test(pinCode)) {
        return res.status(400).json({
          error: 'INVALID_PIN_FORMAT',
          message: 'PIN Owner/Kasir wajib berupa tepat 4 digit angka.',
        });
      }

      const existing = await db.query(
        `SELECT id FROM tenants WHERE LOWER(email) = LOWER($1) LIMIT 1`,
        [email]
      );
      if (existing.rows && existing.rows.length > 0) {
        return res.status(409).json({
          error: 'EMAIL_ALREADY_REGISTERED',
          message:
            'Email bisnis ini sudah terdaftar. Silakan masuk dengan akun Anda.',
        });
      }

      // Generate store_code unik
      let storeCode = generateStoreCode(outletName);
      for (let attempt = 0; attempt < 5; attempt++) {
        const dup = await db.query(
          `SELECT id FROM tenants WHERE store_code = $1 LIMIT 1`,
          [storeCode]
        );
        if (!dup.rows || dup.rows.length === 0) break;
        storeCode = generateStoreCode(outletName);
      }

      const tenantId = crypto.randomUUID();
      const ownerUserId = crypto.randomUUID();
      const passwordHash = hashPassword(password);

      const stationsToCreate =
        requestedStations && requestedStations.length > 0
          ? requestedStations
          : [
              { code: 'ST-01', name: 'Dapur Utama', avg_prep_minutes: 8 },
              { code: 'ST-02', name: 'Bar & Minuman', avg_prep_minutes: 4 },
            ];

      await db.query('BEGIN');
      try {
        await db.query(
          `INSERT INTO tenants (
             id, store_code, outlet_name, business_type, owner_name,
             phone, city, email, password_hash, address,
             bank_name, bank_account_number, bank_account_holder, qris_merchant_id, qris_static_payload, is_active
           )
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, TRUE)`,
          [
            tenantId,
            storeCode,
            outletName,
            businessType,
            ownerName,
            phone,
            city,
            email,
            passwordHash,
            address,
            bankName,
            bankAccountNumber,
            bankAccountHolder,
            qrisMerchantId,
            qrisStaticPayload,
          ]
        );

        await db.query(
          `INSERT INTO users (
             id, tenant_id, name, email, password_hash, role, pin_code, is_active
           )
           VALUES ($1, $2, $3, $4, $5, 'OWNER', $6, TRUE)`,
          [ownerUserId, tenantId, ownerName, email, passwordHash, pinCode]
        );

        const createdStations = [];
        for (let idx = 0; idx < stationsToCreate.length; idx++) {
          const st = stationsToCreate[idx];
          const stId = crypto.randomUUID();
          const stCode = String(
            st.code || `ST-${String(idx + 1).padStart(2, '0')}`
          ).trim();
          const stName = String(st.name || 'Dapur').trim();
          const avgPrep = Number(st.avg_prep_minutes || st.avgPrepMinutes || 8);

          await db.query(
            `INSERT INTO stations (id, tenant_id, code, name, avg_prep_minutes, is_active)
             VALUES ($1, $2, $3, $4, $5, TRUE)`,
            [stId, tenantId, stCode, stName, avgPrep]
          );
          createdStations.push({
            id: stId,
            code: stCode,
            name: stName,
            avg_prep_minutes: avgPrep,
            is_active: true,
          });
        }

        const createdTables = [];
        const codeSlug = storeCode.toLowerCase().replace(/[^a-z0-9]/g, '');
        for (let t = 1; t <= initialTableCount; t++) {
          const tbId = crypto.randomUUID();
          const padded = String(t).padStart(2, '0');
          const label = `Meja ${padded}`;
          const token = `qr-${codeSlug}-m${padded}`;
          await db.query(
            `INSERT INTO tables (id, tenant_id, table_number, table_label, table_token, capacity, is_active)
             VALUES ($1, $2, $3, $4, $5, 4, TRUE)`,
            [tbId, tenantId, padded, label, token]
          );
          createdTables.push({
            id: tbId,
            table_number: padded,
            table_label: label,
            table_token: token,
            capacity: 4,
            is_active: true,
            is_occupied: false,
          });
        }

        await db.query('COMMIT');

        const token = signSessionToken({
          tenant_id: tenantId,
          user_id: ownerUserId,
          role: 'OWNER',
          store_code: storeCode,
        });

        const outletObj = formatOutletRow({
          id: tenantId,
          store_code: storeCode,
          outlet_name: outletName,
          business_type: businessType,
          owner_name: ownerName,
          phone,
          city,
          email,
          address,
          currency: 'IDR',
          timezone: 'Asia/Jakarta',
          bank_name: bankName,
          bank_account_number: bankAccountNumber,
          bank_account_holder: bankAccountHolder,
          qris_merchant_id: qrisMerchantId,
          qris_static_payload: qrisStaticPayload,
        });

        return res.status(201).json({
          tenant_id: tenantId,
          token,
          outlet: outletObj,
          user: {
            id: ownerUserId,
            name: ownerName,
            email,
            role: 'OWNER',
          },
          stations: createdStations,
          tables: createdTables,
        });
      } catch (txErr) {
        await db.query('ROLLBACK');
        throw txErr;
      }
    } catch (err) {
      return next(err);
    }
  });

  /**
   * POST /api/auth/login
   * Login akun perusahaan/bisnis menggunakan Email & Password.
   */
  router.post('/auth/login', async (req, res, next) => {
    try {
      const email = String(req.body?.email || '').trim().toLowerCase();
      const password = String(req.body?.password || '');

      if (!email || !password) {
        return res.status(400).json({
          error: 'INVALID_LOGIN_INPUT',
          message: 'Email bisnis dan password wajib diisi.',
        });
      }

      const tenantRes = await db.query(
        `SELECT id, store_code, outlet_name, business_type, owner_name,
                phone, city, email, password_hash, address, currency, timezone,
                bank_name, bank_account_number, bank_account_holder, qris_merchant_id, qris_static_payload
         FROM tenants
         WHERE LOWER(email) = LOWER($1) AND is_active = TRUE
         LIMIT 1`,
        [email]
      );

      if (!tenantRes.rows || tenantRes.rows.length === 0) {
        return res.status(401).json({
          error: 'INVALID_CREDENTIALS',
          message: 'Email bisnis atau password tidak cocok.',
        });
      }

      const tenant = tenantRes.rows[0];
      if (!tenant.password_hash || !verifyPassword(password, tenant.password_hash)) {
        return res.status(401).json({
          error: 'INVALID_CREDENTIALS',
          message: 'Email bisnis atau password tidak cocok.',
        });
      }

      const userRes = await db.query(
        `SELECT id, name, email, role
         FROM users
         WHERE tenant_id = $1 AND is_active = TRUE
         ORDER BY CASE WHEN role = 'OWNER' THEN 0 ELSE 1 END ASC
         LIMIT 1`,
        [tenant.id]
      );
      const user =
        (userRes.rows && userRes.rows[0]) || {
          id: tenant.id,
          name: tenant.owner_name || 'Pemilik Usaha',
          email: tenant.email,
          role: 'OWNER',
        };

      const stationsRes = await db.query(
        `SELECT id, code, name, avg_prep_minutes
         FROM stations
         WHERE tenant_id = $1 AND is_active = TRUE
         ORDER BY code ASC`,
        [tenant.id]
      );

      const token = signSessionToken({
        tenant_id: tenant.id,
        user_id: user.id,
        role: user.role,
        store_code: tenant.store_code,
      });

      return res.json({
        tenant_id: tenant.id,
        token,
        outlet: formatOutletRow(tenant),
        user: {
          id: user.id,
          name: user.name,
          email: user.email || tenant.email,
          role: user.role,
        },
        stations: stationsRes.rows || [],
      });
    } catch (err) {
      return next(err);
    }
  });

  /**
   * POST /api/auth/device-login
   * Autentikasi perangkat tablet KDS / POS Shift Lock dengan Store Code / Email & PIN 4 digit.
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
        `SELECT id, store_code, outlet_name, business_type, owner_name,
                phone, city, email, address, currency, timezone,
                bank_name, bank_account_number, bank_account_holder, qris_merchant_id, qris_static_payload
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

      const sessionToken = signSessionToken({
        tenant_id: tenant.id,
        user_id: user.id,
        role: user.role,
        store_code: tenant.store_code,
      });

      return res.json({
        tenant_id: tenant.id,
        token: sessionToken,
        outlet: formatOutletRow(tenant),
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
   * GET /api/tenant/profile & PATCH /api/tenant/profile
   * Membaca & memperbarui profil perusahaan/outlet aktif.
   */
  router.get('/tenant/profile', async (req, res, next) => {
    try {
      const tenantId = resolveTenantId(req);
      if (!tenantId) {
        return res.status(400).json({
          error: 'TENANT_REQUIRED',
          message: 'Header X-Tenant-ID wajib disertakan.',
        });
      }
      const result = await db.query(
        `SELECT id, store_code, outlet_name, business_type, owner_name,
                phone, city, email, address, currency, timezone,
                bank_name, bank_account_number, bank_account_holder, qris_merchant_id, qris_static_payload
         FROM tenants
         WHERE id = $1 AND is_active = TRUE
         LIMIT 1`,
        [tenantId]
      );
      if (!result.rows || result.rows.length === 0) {
        return res.status(404).json({
          error: 'OUTLET_NOT_FOUND',
          message: 'Profil bisnis tidak ditemukan.',
        });
      }
      return res.json(formatOutletRow(result.rows[0]));
    } catch (err) {
      return next(err);
    }
  });

  router.patch('/tenant/profile', async (req, res, next) => {
    try {
      const tenantId = resolveTenantId(req);
      if (!tenantId) {
        return res.status(400).json({
          error: 'TENANT_REQUIRED',
          message: 'Header X-Tenant-ID wajib disertakan.',
        });
      }
      const outletName =
        req.body?.outlet_name != null ? String(req.body.outlet_name).trim() : null;
      const businessType =
        req.body?.business_type != null
          ? String(req.body.business_type).trim()
          : null;
      const ownerName =
        req.body?.owner_name != null ? String(req.body.owner_name).trim() : null;
      const phone =
        req.body?.phone != null ? String(req.body.phone).trim() : null;
      const city =
        req.body?.city != null ? String(req.body.city).trim() : null;
      const address =
        req.body?.address != null ? String(req.body.address).trim() : null;
      const bankName =
        req.body?.bank_name != null ? String(req.body.bank_name).trim() : null;
      const bankAccountNumber =
        req.body?.bank_account_number != null
          ? String(req.body.bank_account_number).trim()
          : null;
      const bankAccountHolder =
        req.body?.bank_account_holder != null
          ? String(req.body.bank_account_holder).trim()
          : null;
      const qrisMerchantId =
        req.body?.qris_merchant_id != null
          ? String(req.body.qris_merchant_id).trim()
          : null;
      const qrisStaticPayload =
        req.body?.qris_static_payload != null
          ? String(req.body.qris_static_payload).replace(/[\r\n\t]+/g, '').trim()
          : null;

      const result = await db.query(
        `UPDATE tenants
         SET outlet_name = COALESCE($1, outlet_name),
             business_type = COALESCE($2, business_type),
             owner_name = COALESCE($3, owner_name),
             phone = COALESCE($4, phone),
             city = COALESCE($5, city),
             address = COALESCE($6, address),
             bank_name = COALESCE($7, bank_name),
             bank_account_number = COALESCE($8, bank_account_number),
             bank_account_holder = COALESCE($9, bank_account_holder),
             qris_merchant_id = COALESCE($10, qris_merchant_id),
             qris_static_payload = COALESCE($11, qris_static_payload)
         WHERE id = $12
         RETURNING id, store_code, outlet_name, business_type, owner_name,
                   phone, city, email, address, currency, timezone,
                   bank_name, bank_account_number, bank_account_holder, qris_merchant_id, qris_static_payload`,
        [
          outletName,
          businessType,
          ownerName,
          phone,
          city,
          address,
          bankName,
          bankAccountNumber,
          bankAccountHolder,
          qrisMerchantId,
          qrisStaticPayload,
          tenantId,
        ]
      );
      if (!result.rows || result.rows.length === 0) {
        return res.status(404).json({
          error: 'OUTLET_NOT_FOUND',
          message: 'Profil bisnis tidak ditemukan.',
        });
      }
      return res.json(formatOutletRow(result.rows[0]));
    } catch (err) {
      return next(err);
    }
  });

  /**
   * GET /api/staff, POST /api/staff, DELETE /api/staff/:id
   * Manajemen staf & PIN 4 digit per perusahaan.
   */
  router.get('/staff', async (req, res, next) => {
    try {
      const tenantId = resolveTenantId(req);
      if (!tenantId) return res.json([]);
      const result = await db.query(
        `SELECT id, name, email, role, pin_code, is_active, created_at
         FROM users
         WHERE tenant_id = $1 AND is_active = TRUE
         ORDER BY created_at ASC`,
        [tenantId]
      );
      const rows = result.rows || [];
      if (req.path.includes('/kds/')) {
        // KDS Dapur fokus makanan — sembunyikan stasiun Bar / Minuman
        return res.json(
          rows.filter((st) => !isBarOrDrinkStation(st.code, st.name))
        );
      }
      return res.json(rows);
    } catch (err) {
      return next(err);
    }
  });

  router.post('/staff', async (req, res, next) => {
    try {
      const tenantId = resolveTenantId(req) || String(req.body?.tenant_id || '').trim();
      const name = String(req.body?.name || '').trim();
      const role = String(req.body?.role || 'CASHIER').trim().toUpperCase();
      const pinCode = String(req.body?.pin_code || req.body?.pinCode || '').trim();

      if (!tenantId || !name || !/^\d{4}$/.test(pinCode)) {
        return res.status(400).json({
          error: 'INVALID_STAFF_PAYLOAD',
          message: 'Nama staf dan PIN 4 digit angka wajib diisi.',
        });
      }
      if (!VALID_ROLES.has(role)) {
        return res.status(400).json({
          error: 'INVALID_ROLE',
          message: 'Role harus OWNER, CASHIER, HEAD_CHEF, atau CHEF.',
        });
      }

      const id = crypto.randomUUID();
      const insertRes = await db.query(
        `INSERT INTO users (id, tenant_id, name, role, pin_code, is_active)
         VALUES ($1, $2, $3, $4, $5, TRUE)
         RETURNING id, name, email, role, pin_code, is_active, created_at`,
        [id, tenantId, name, role, pinCode]
      );
      return res.status(201).json(insertRes.rows[0]);
    } catch (err) {
      return next(err);
    }
  });

  router.delete('/staff/:id', async (req, res, next) => {
    try {
      const staffId = String(req.params.id || '').trim();
      const tenantId = resolveTenantId(req);
      const delRes = await db.query(
        `DELETE FROM users WHERE id = $1 ${tenantId ? 'AND tenant_id = $2' : ''} RETURNING id`,
        tenantId ? [staffId, tenantId] : [staffId]
      );
      if (!delRes.rows || delRes.rows.length === 0) {
        return res.status(404).json({
          error: 'STAFF_NOT_FOUND',
          message: 'Staf tidak ditemukan.',
        });
      }
      return res.json({ deleted: true, id: staffId });
    } catch (err) {
      return next(err);
    }
  });

  /**
   * GET /api/stations, POST /api/stations, DELETE /api/stations/:id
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

      const rows = result.rows || [];
      if (req.path.includes('/kds/')) {
        // KDS Dapur fokus makanan — sembunyikan stasiun Bar / Minuman
        return res.json(
          rows.filter((st) => !isBarOrDrinkStation(st.code, st.name))
        );
      }
      return res.json(rows);
    } catch (err) {
      return next(err);
    }
  }

  router.get('/stations', handleListStations);
  router.get('/kds/stations', handleListStations);

  router.post('/stations', async (req, res, next) => {
    try {
      const tenantId = resolveTenantId(req) || String(req.body?.tenant_id || '').trim();
      const code = String(req.body?.code || '').trim().toUpperCase();
      const name = String(req.body?.name || '').trim();
      const avgPrep = Number(req.body?.avg_prep_minutes ?? req.body?.avgPrepMinutes ?? 8);

      if (!tenantId || !code || !name) {
        return res.status(400).json({
          error: 'INVALID_STATION_PAYLOAD',
          message: 'Kode dan nama stasiun wajib diisi.',
        });
      }

      const id = crypto.randomUUID();
      const insertRes = await db.query(
        `INSERT INTO stations (id, tenant_id, code, name, avg_prep_minutes, is_active)
         VALUES ($1, $2, $3, $4, $5, TRUE)
         RETURNING id, code, name, avg_prep_minutes, is_active`,
        [id, tenantId, code, name, avgPrep]
      );
      return res.status(201).json(insertRes.rows[0]);
    } catch (err) {
      return next(err);
    }
  });

  router.delete('/stations/:id', async (req, res, next) => {
    try {
      const stationId = String(req.params.id || '').trim();
      const delRes = await db.query(
        `DELETE FROM stations WHERE id = $1 RETURNING id`,
        [stationId]
      );
      if (!delRes.rows || delRes.rows.length === 0) {
        return res.status(404).json({
          error: 'STATION_NOT_FOUND',
          message: 'Stasiun tidak ditemukan.',
        });
      }
      return res.json({ deleted: true, id: stationId });
    } catch (err) {
      return next(err);
    }
  });

  /**
   * GET /api/tables, POST /api/tables, DELETE /api/tables/:id
   */
  router.get('/tables', async (req, res, next) => {
    try {
      const tenantId = resolveTenantId(req);
      if (!tenantId) {
        return res.json([]);
      }

      const result = await db.query(
        `SELECT t.id, t.table_number, t.table_label, t.table_token, t.capacity, t.is_active,
                EXISTS (
                  SELECT 1 FROM orders o
                  WHERE o.table_id = t.id
                    AND o.status IN ('PENDING_PAYMENT', 'QUEUED', 'COOKING', 'READY')
                ) AS is_occupied
         FROM tables t
         WHERE t.tenant_id = $1 AND t.is_active = TRUE
         ORDER BY t.table_number ASC`,
        [tenantId]
      );

      const rows = result.rows || [];
      if (req.path.includes('/kds/')) {
        // KDS Dapur fokus makanan — sembunyikan stasiun Bar / Minuman
        return res.json(
          rows.filter((st) => !isBarOrDrinkStation(st.code, st.name))
        );
      }
      return res.json(rows);
    } catch (err) {
      return next(err);
    }
  });

  router.post('/tables', async (req, res, next) => {
    try {
      const tenantId = resolveTenantId(req) || String(req.body?.tenant_id || '').trim();
      const storeCode = String(req.headers['x-store-code'] || req.body?.store_code || 'KS')
        .trim()
        .toLowerCase()
        .replace(/[^a-z0-9]/g, '');
      const tableNumber = String(req.body?.table_number || req.body?.tableNumber || '').trim();
      const capacity = Number(req.body?.capacity || 4);

      if (!tenantId || !tableNumber) {
        return res.status(400).json({
          error: 'INVALID_TABLE_PAYLOAD',
          message: 'tenant_id dan nomor meja wajib diisi.',
        });
      }

      const id = crypto.randomUUID();
      const padded = tableNumber.padStart(2, '0');
      const tableLabel = String(req.body?.table_label || `Meja ${padded}`).trim();
      const tokenSuffix = crypto.randomBytes(2).toString('hex');
      const tableToken = String(
        req.body?.table_token || `qr-${storeCode}-m${padded}-${tokenSuffix}`
      ).trim();

      const insertRes = await db.query(
        `INSERT INTO tables (id, tenant_id, table_number, table_label, table_token, capacity, is_active)
         VALUES ($1, $2, $3, $4, $5, $6, TRUE)
         RETURNING id, table_number, table_label, table_token, capacity, is_active`,
        [id, tenantId, padded, tableLabel, tableToken, capacity]
      );

      return res.status(201).json({
        ...insertRes.rows[0],
        is_occupied: false,
      });
    } catch (err) {
      return next(err);
    }
  });

  router.delete('/tables/:id', async (req, res, next) => {
    try {
      const tableId = String(req.params.id || '').trim();
      const delRes = await db.query(
        `DELETE FROM tables WHERE id = $1 RETURNING id`,
        [tableId]
      );
      if (!delRes.rows || delRes.rows.length === 0) {
        return res.status(404).json({
          error: 'TABLE_NOT_FOUND',
          message: 'Meja tidak ditemukan.',
        });
      }
      return res.json({ deleted: true, id: tableId });
    } catch (err) {
      return next(err);
    }
  });

  return router;
}

module.exports = { createAuthAndStationRoutes };
