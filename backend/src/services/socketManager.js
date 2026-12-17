const { Server } = require('socket.io');
const { filterOrderForKds } = require('../utils/orderMapper');

function tenantRoom(tenantId) {
  return `tenant_${String(tenantId || '').trim()}`;
}

function tenantKdsRoom(tenantId) {
  return `tenant_${String(tenantId || '').trim()}_kds`;
}

function tenantPosRoom(tenantId) {
  return `tenant_${String(tenantId || '').trim()}_pos`;
}

function tenantPublicRoom(tenantId) {
  return `tenant_${String(tenantId || '').trim()}_public`;
}

function tenantOrderRoom(tenantId, orderId) {
  return `tenant_${String(tenantId || '').trim()}_order_${String(orderId || '').trim()}`;
}

function createSocketManager() {
  let io = null;

  function initSocket(httpServer) {
    io = new Server(httpServer, {
      cors: {
        origin: '*',
        methods: ['GET', 'POST', 'PATCH', 'PUT', 'DELETE', 'OPTIONS'],
      },
    });

    io.on('connection', (socket) => {
      const qTenant = String(socket.handshake.query?.tenant_id || '').trim();
      if (qTenant) {
        socket.join(tenantRoom(qTenant));
        socket.join(tenantPublicRoom(qTenant));
      }

      socket.on('join_tenant_room', (payload = {}) => {
        const tId = String(payload.tenant_id || payload.tenantId || '').trim();
        if (!tId) return;

        socket.join(tenantRoom(tId));
        const role = String(payload.role || '').trim().toUpperCase();
        if (role === 'KDS') {
          socket.join(tenantKdsRoom(tId));
        } else if (role === 'POS') {
          socket.join(tenantPosRoom(tId));
        } else if (role === 'QR_CLIENT' || role === 'PUBLIC') {
          socket.join(tenantPublicRoom(tId));
        }

        if (payload.room) {
          socket.join(String(payload.room).trim());
        }
      });

      const handleJoinOrderRoom = (payload = {}) => {
        const explicitRoom = String(payload.room || '').trim();
        if (explicitRoom) {
          socket.join(explicitRoom);
          return;
        }
        const tId = String(payload.tenant_id || payload.tenantId || '').trim();
        const oId = String(payload.order_id || payload.orderId || '').trim();
        if (tId && oId) {
          socket.join(tenantOrderRoom(tId, oId));
        }
      };

      socket.on('join_room', handleJoinOrderRoom);
      socket.on('join_order_room', handleJoinOrderRoom);

      socket.on('order:status_updated', (payload = {}) => {
        const tId = String(payload.tenant_id || payload.tenantId || '').trim();
        const oId = String(payload.order_id || payload.orderId || '').trim();
        if (!tId) return;

        let posAndCustomer = socket.to(tenantPosRoom(tId));
        if (oId) {
          posAndCustomer = posAndCustomer.to(tenantOrderRoom(tId, oId));
        }
        posAndCustomer.emit('order:status_updated', payload);

        const kdsFiltered =
          Array.isArray(payload.items) && payload.items.length > 0
            ? filterOrderForKds(payload)
            : payload;
        if (kdsFiltered) {
          socket.to(tenantKdsRoom(tId)).emit('order:status_updated', kdsFiltered);
        }
      });

      socket.on('menu:stock_changed', (payload = {}) => {
        const tId = String(payload.tenant_id || payload.tenantId || '').trim();
        if (!tId) return;

        socket
          .to(tenantRoom(tId))
          .to(tenantKdsRoom(tId))
          .to(tenantPosRoom(tId))
          .to(tenantPublicRoom(tId))
          .emit('menu:stock_changed', payload);
        socket
          .to(tenantPublicRoom(tId))
          .emit('kitchen:menu_stock_updated', payload);
      });
    });

    return io;
  }

  function emitOrderCreated(tenantId, orderPayload) {
    if (!io || !tenantId) return;
    io.to(tenantPosRoom(tenantId)).emit('order:created', orderPayload);

    const status = String(orderPayload.status || '').toUpperCase();
    if (status === 'QUEUED' || status === 'COOKING') {
      const kdsPayload = filterOrderForKds(orderPayload);
      if (kdsPayload) {
        io.to(tenantKdsRoom(tenantId)).emit('order:new', kdsPayload);
      }
    }
  }

  function emitOrderStatusUpdated(
    tenantId,
    orderId,
    orderPayload,
    { notifyNewKdsTicket = false } = {}
  ) {
    if (!io || !tenantId) return;

    // 1. POS & Pelanggan QR selalu menerima payload lengkap (makanan + minuman)
    let posAndCustomer = io.to(tenantPosRoom(tenantId));
    if (orderId) {
      posAndCustomer = posAndCustomer.to(tenantOrderRoom(tenantId, orderId));
    }
    posAndCustomer.emit('order:status_updated', orderPayload);

    // 2. KDS Dapur HANYA menerima item makanan (atau notifikasi batal/selesai untuk hapus tiket)
    const upperStatus = String(orderPayload.status || '').toUpperCase();
    const kdsPayload = filterOrderForKds(orderPayload);
    if (kdsPayload) {
      io.to(tenantKdsRoom(tenantId)).emit('order:status_updated', kdsPayload);
      if (notifyNewKdsTicket && (upperStatus === 'QUEUED' || upperStatus === 'COOKING')) {
        io.to(tenantKdsRoom(tenantId)).emit('order:new', kdsPayload);
      }
    } else if (upperStatus === 'CANCELLED' || upperStatus === 'COMPLETED') {
      io.to(tenantKdsRoom(tenantId)).emit('order:status_updated', orderPayload);
    }
  }

  function emitMenuStockChanged(tenantId, payload) {
    if (!io || !tenantId) return;
    io.to(tenantRoom(tenantId))
      .to(tenantKdsRoom(tenantId))
      .to(tenantPosRoom(tenantId))
      .to(tenantPublicRoom(tenantId))
      .emit('menu:stock_changed', payload);
    io.to(tenantPublicRoom(tenantId)).emit('kitchen:menu_stock_updated', payload);
  }

  function emitStationLoadUpdated(tenantId, loadPayload) {
    if (!io || !tenantId || !loadPayload) return;
    io.to(tenantRoom(tenantId))
      .to(tenantKdsRoom(tenantId))
      .to(tenantPosRoom(tenantId))
      .to(tenantPublicRoom(tenantId))
      .emit('station:load_updated', loadPayload);
  }

  return {
    initSocket,
    emitOrderCreated,
    emitOrderStatusUpdated,
    emitMenuStockChanged,
    emitStationLoadUpdated,
    getIo: () => io,
  };
}

module.exports = {
  createSocketManager,
  tenantRoom,
  tenantKdsRoom,
  tenantPosRoom,
  tenantPublicRoom,
  tenantOrderRoom,
};
