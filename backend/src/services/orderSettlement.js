const crypto = require('crypto');

const {
  filterOrderForKds,
  fetchOrderWithItems,
} = require('../utils/orderMapper');
const { computeStationLoadSnapshot } = require('./balancingEngine');

/**
 * Menjadwalkan penyelesaian otomatis untuk pesanan KHUSUS MINUMAN dari QR Meja
 * setelah estimasi waktu racik Barista tercapai (agar kasir punya 0 klik wajib saat ramai,
 * namun HP pelanggan tidak langsung melompat ke "Siap Disajikan" 1 detik setelah bayar).
 */
function scheduleBarAutoComplete({ db, socketManager, order }) {
  if (!order || !order.is_bar_only || order.order_source === 'POS') return;
  if (order.status !== 'COOKING') return;

  const envMs = Number(process.env.BAR_AUTO_COMPLETE_MS || 0);
  const prepMinutes = Math.max(1, Number(order.estimated_wait_minutes || 3));
  const delayMs = envMs > 0 ? envMs : prepMinutes * 60 * 1000;

  const timer = setTimeout(async () => {
    try {
      const latest = await fetchOrderWithItems(db, order.id);
      if (!latest || latest.status !== 'COOKING') return;

      await db.query(
        `UPDATE orders
         SET status = 'COMPLETED', updated_at = NOW()
         WHERE id = $1 AND status = 'COOKING'`,
        [order.id]
      );
      await db.query(
        `UPDATE order_items
         SET is_completed = TRUE, status = 'COMPLETED'
         WHERE order_id = $1`,
        [order.id]
      );

      const completed = await fetchOrderWithItems(db, order.id);
      if (completed && socketManager) {
        socketManager.emitOrderStatusUpdated(
          completed.tenant_id,
          completed.id,
          completed,
          { notifyNewKdsTicket: false }
        );
      }
    } catch (_) {
      // Abaikan error latar belakang jika DB/server sudah ditutup.
    }
  }, delayMs);

  if (typeof timer.unref === 'function') {
    timer.unref();
  }
}

/**
 * Memverifikasi & melunasi pesanan (otomatis dari webhook rekening QRIS toko
 * maupun konfirmasi kasir) serta merutekan tiket secara tepat:
 * - Ada item Makanan -> QUEUED -> otomatis masuk POS Kasir & KDS Dapur (hanya item makanan).
 * - Khusus Minuman dari POS Manual -> langsung COMPLETED (0 klik tambahan kasir, tanpa KDS).
 * - Khusus Minuman dari QR Meja -> COOKING ("Sedang Disiapkan di Bar"), tanpa KDS,
 *   lalu otomatis selesai sesuai estimasi waktu racik bar.
 */
async function settleOrderPayment({
  db,
  socketManager,
  orderId,
  paymentReference = '',
  settledVia = 'QRIS_AUTO',
}) {
  const existing = await fetchOrderWithItems(db, orderId);
  if (!existing) {
    return null;
  }

  if (existing.status === 'CANCELLED') {
    const err = new Error('Pesanan ini sudah dibatalkan.');
    err.status = 409;
    err.code = 'ORDER_CANCELLED';
    throw err;
  }

  // Idempoten: jika sudah PAID & bukan PENDING_PAYMENT, kembalikan data terbaru langsung
  if (
    existing.payment_status === 'PAID' &&
    existing.status !== 'PENDING_PAYMENT'
  ) {
    return { order: existing, alreadySettled: true };
  }

  const hasKitchenFoodItems = filterOrderForKds(existing) !== null;
  const orderSource = String(existing.order_source || 'QR').toUpperCase();

  let effectiveStatus = 'QUEUED';
  if (!hasKitchenFoodItems) {
    effectiveStatus = orderSource === 'POS' ? 'COMPLETED' : 'COOKING';
  }

  const refCode =
    String(paymentReference || '').trim() ||
    `${settledVia}-${Date.now().toString(36).toUpperCase()}-${crypto
      .randomBytes(2)
      .toString('hex')
      .toUpperCase()}`;

  await db.query(
    `UPDATE orders
     SET status = $1,
         payment_status = 'PAID',
         payment_reference = $2,
         payment_settled_at = NOW(),
         updated_at = NOW()
     WHERE id = $3`,
    [effectiveStatus, refCode, existing.id]
  );

  if (effectiveStatus === 'COMPLETED') {
    await db.query(
      `UPDATE order_items
       SET is_completed = TRUE, status = 'COMPLETED'
       WHERE order_id = $1`,
      [existing.id]
    );
  } else if (effectiveStatus === 'COOKING') {
    await db.query(
      `UPDATE order_items
       SET status = 'COOKING'
       WHERE order_id = $1 AND is_completed = FALSE`,
      [existing.id]
    );
  }

  const updated = await fetchOrderWithItems(db, existing.id);
  const notifyNewKdsTicket = hasKitchenFoodItems && effectiveStatus === 'QUEUED';

  if (socketManager && updated) {
    socketManager.emitOrderStatusUpdated(
      updated.tenant_id,
      updated.id,
      updated,
      { notifyNewKdsTicket }
    );

    if (typeof socketManager.emitStationLoadUpdated === 'function') {
      try {
        const loadSnapshot = await computeStationLoadSnapshot(
          db,
          updated.tenant_id
        );
        socketManager.emitStationLoadUpdated(updated.tenant_id, loadSnapshot);
      } catch (_) {
        // Abaikan jika snapshot gagal sementara.
      }
    }
  }

  if (updated && !hasKitchenFoodItems && orderSource === 'QR') {
    scheduleBarAutoComplete({ db, socketManager, order: updated });
  }

  return { order: updated, alreadySettled: false };
}

module.exports = {
  settleOrderPayment,
  scheduleBarAutoComplete,
};
