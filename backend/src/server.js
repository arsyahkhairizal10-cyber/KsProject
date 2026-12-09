const http = require('http');
require('dotenv').config();

const db = require('./config/db');
const { initDatabase } = require('./config/initDb');
const { createApp } = require('./app');
const { createSocketManager } = require('./services/socketManager');

const PORT = Number(process.env.PORT || 3000);
const AUTO_INIT_DB = String(process.env.AUTO_INIT_DB || 'true').toLowerCase() !== 'false';

async function bootstrap() {
  if (AUTO_INIT_DB) {
    try {
      await initDatabase({ closePool: false });
    } catch (err) {
      console.warn(
        '[Startup Warning] PostgreSQL belum siap atau database belum dibuat:',
        err.message
      );
      console.warn(
        `[Startup Hint] Pastikan PostgreSQL berjalan dan database "${process.env.DB_NAME || 'kitchen_synch'}" tersedia, lalu jalankan "npm run db:init".`
      );
    }
  }

  const socketManager = createSocketManager();
  const { app } = createApp({ db, socketManager });
  const server = http.createServer(app);
  socketManager.initSocket(server);

  server.listen(PORT, () => {
    console.log(
      `[KITCHEN SYNCH Backend] REST API & Socket.IO berjalan di http://localhost:${PORT}`
    );
  });

  const shutdown = async () => {
    console.log('[KITCHEN SYNCH Backend] Menutup server...');
    server.close(async () => {
      await db.pool.end().catch(() => {});
      process.exit(0);
    });
  };

  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

bootstrap();
