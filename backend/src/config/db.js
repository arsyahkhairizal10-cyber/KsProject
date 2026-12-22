const { Pool } = require('pg');
require('dotenv').config();

function resolveSslConfig(connectionString) {
  const rawSsl = String(process.env.DB_SSL || '').trim().toLowerCase();
  if (rawSsl === 'true' || rawSsl === '1' || rawSsl === 'require') {
    return { rejectUnauthorized: false };
  }
  if (rawSsl === 'false' || rawSsl === '0' || rawSsl === 'disable') {
    return false;
  }
  if (connectionString) {
    try {
      const parsed = new URL(connectionString);
      const sslMode = String(parsed.searchParams.get('sslmode') || '').toLowerCase();
      if (sslMode === 'disable') return false;
      const isLocal =
        parsed.hostname === 'localhost' ||
        parsed.hostname === '127.0.0.1' ||
        parsed.hostname === '::1';
      if (sslMode === 'require' || !isLocal) {
        return { rejectUnauthorized: false };
      }
    } catch (_) {
      return { rejectUnauthorized: false };
    }
  }
  return false;
}

const connectionString = String(process.env.DATABASE_URL || '').trim();
const ssl = resolveSslConfig(connectionString);

const poolConfig = connectionString
  ? {
      connectionString,
      ...(ssl ? { ssl } : {}),
    }
  : {
      host: process.env.DB_HOST || 'localhost',
      port: Number(process.env.DB_PORT || 5432),
      user: process.env.DB_USER || 'postgres',
      password: process.env.DB_PASSWORD || 'postgres',
      database: process.env.DB_NAME || 'kitchen_synch',
      ...(ssl ? { ssl } : {}),
    };

const pool = new Pool({
  ...poolConfig,
  max: 20,
  idleTimeoutMillis: 30000,
  connectionTimeoutMillis: 5000,
});

pool.on('error', (err) => {
  console.error('[PostgreSQL] Unexpected idle client error:', err.message);
});

async function query(text, params = []) {
  return pool.query(text, params);
}

async function getClient() {
  return pool.connect();
}

module.exports = {
  pool,
  query,
  getClient,
};
