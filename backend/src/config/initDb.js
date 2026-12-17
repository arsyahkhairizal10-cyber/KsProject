const fs = require('fs');
const path = require('path');
const { pool } = require('./db');
const { hashPassword } = require('../utils/authSecurity');

async function initDatabase({ closePool = false } = {}) {
  const schemaPath = path.resolve(__dirname, '../../schema.sql');
  const sql = fs.readFileSync(schemaPath, 'utf8');

  await pool.query(sql);

  // Pastikan akun seed KS-8616 memiliki password_hash valid agar bisa diuji lewat /api/auth/login
  const defaultHash = hashPassword('123456');
  await pool.query(
    `UPDATE tenants
     SET password_hash = $1,
         owner_name = COALESCE(NULLIF(owner_name, ''), 'Pemilik Outlet'),
         city = COALESCE(NULLIF(city, ''), 'Bandung'),
         phone = COALESCE(NULLIF(phone, ''), '081200008616')
     WHERE store_code = 'KS-8616' AND (password_hash IS NULL OR password_hash = '')`,
    [defaultHash]
  );

  console.log('[DB Init] Schema PostgreSQL (7 tabel) & seed outlet KS-8616 siap digunakan.');

  if (closePool) {
    await pool.end();
  }
}

if (require.main === module) {
  initDatabase({ closePool: true })
    .then(() => {
      process.exit(0);
    })
    .catch((err) => {
      console.error('[DB Init] Gagal menginisialisasi database:', err.message);
      process.exit(1);
    });
}

module.exports = {
  initDatabase,
};
