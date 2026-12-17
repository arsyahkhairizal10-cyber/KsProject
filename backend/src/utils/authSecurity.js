const crypto = require('crypto');

const TOKEN_SECRET =
  process.env.JWT_SECRET || 'kitchen-synch-saas-hmac-secret-2026';

/**
 * Hash password menggunakan scrypt + random salt (standar keamanan produksi).
 */
function hashPassword(plainPassword) {
  const salt = crypto.randomBytes(16).toString('hex');
  const derivedKey = crypto
    .scryptSync(String(plainPassword), salt, 64)
    .toString('hex');
  return `${salt}:${derivedKey}`;
}

/**
 * Verifikasi password dengan timing-safe comparison.
 */
function verifyPassword(plainPassword, storedHash) {
  if (!storedHash || !storedHash.includes(':')) return false;
  const [salt, keyHex] = storedHash.split(':');
  const derived = crypto.scryptSync(String(plainPassword), salt, 64);
  const storedBuf = Buffer.from(keyHex, 'hex');
  if (derived.length !== storedBuf.length) return false;
  return crypto.timingSafeEqual(derived, storedBuf);
}

/**
 * Membuat signed bearer token (format JWT-compatible HS256 tanpa native deps).
 */
function signSessionToken(payload) {
  const header = Buffer.from(
    JSON.stringify({ alg: 'HS256', typ: 'JWT' })
  ).toString('base64url');
  const body = Buffer.from(
    JSON.stringify({
      ...payload,
      iat: Math.floor(Date.now() / 1000),
      exp: Math.floor(Date.now() / 1000) + 60 * 60 * 24 * 30, // 30 hari
    })
  ).toString('base64url');
  const sig = crypto
    .createHmac('sha256', TOKEN_SECRET)
    .update(`${header}.${body}`)
    .digest('base64url');
  return `${header}.${body}.${sig}`;
}

/**
 * Menghasilkan Store Code unik berdasarkan inisial nama bisnis (mis. KN-4821).
 */
function generateStoreCode(outletName) {
  const letters = String(outletName || 'KS')
    .toUpperCase()
    .replace(/[^A-Z]/g, '');
  const prefix = (letters.slice(0, 2) || 'KS').padEnd(2, 'X');
  const digits = crypto.randomInt(1000, 9999);
  return `${prefix}-${digits}`;
}

module.exports = {
  hashPassword,
  verifyPassword,
  signSessionToken,
  generateStoreCode,
};
