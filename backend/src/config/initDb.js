const fs = require('fs');
const path = require('path');
const { pool } = require('./db');

async function initDatabase({ closePool = false } = {}) {
  const schemaPath = path.resolve(__dirname, '../../schema.sql');
  const sql = fs.readFileSync(schemaPath, 'utf8');

  await pool.query(sql);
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
