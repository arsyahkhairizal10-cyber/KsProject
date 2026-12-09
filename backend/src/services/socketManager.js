const { Server } = require('socket.io');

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

        socket.to(tenantRoom(tId)).emit('order:status_updated', payload);
        socket.to(tenantKdsRoom(tId)).emit('order:status_updated', payload);
        socket.to(tenantPosRoom(tId)).emit('order:status_updated', payload);
        if (oId) {
          socket.to(tenantOrderRoom(tId, oId)).emit('order:status_updated', payload);
        }
      });

      socket.on('menu:stock_changed', (payload = {}) => {
        const tId = String(payload.tenant_id || payload.tenantId || '').trim();
        if (!tId) return;

        socket.to(tenantRoom(tId)).emit('menu:stock_changed', payload);
        socket.to(tenantKdsRoom(tId)).emit('menu:stock_changed', payload);
        socket.to(tenantPosRoom(tId)).emit('menu:stock_changed', payload);
        socket.to(tenantPublicRoom(tId)).emit('menu:stock_changed', payload);
        socket.to(tenantPublicRoom(tId)).emit('kitchen:menu_stock_updated', payload);
      });
    });

    return io;
  }

  function emitOrderCreated(tenantId, orderPayload) {
    if (!io || !tenantId) return;
    io.to(tenantRoom(tenantId)).emit('order:created', orderPayload);
    io.to(tenantPosRoom(tenantId)).emit('order:created', orderPayload);

    const status = String(orderPayload.status || '').toUpperCase();
    if (status === 'QUEUED' || status === 'COOKING') {
      io.to(tenantKdsRoom(tenantId)).emit('order:new', orderPayload);
    }
  }

  function emitOrderStatusUpdated(
    tenantId,
    orderId,
    orderPayload,
    { notifyNewKdsTicket = false } = {}
  ) {
    if (!io || !tenantId) return;
    io.to(tenantRoom(tenantId)).emit('order:status_updated', orderPayload);
    io.to(tenantKdsRoom(tenantId)).emit('order:status_updated', orderPayload);
    io.to(tenantPosRoom(tenantId)).emit('order:status_updated', orderPayload);
    if (orderId) {
      io.to(tenantOrderRoom(tenantId, orderId)).emit(
        'order:status_updated',
        orderPayload
      );
    }
    if (notifyNewKdsTicket) {
      io.to(tenantKdsRoom(tenantId)).emit('order:new', orderPayload);
    }
  }

  function emitMenuStockChanged(tenantId, payload) {
    if (!io || !tenantId) return;
    io.to(tenantRoom(tenantId)).emit('menu:stock_changed', payload);
    io.to(tenantKdsRoom(tenantId)).emit('menu:stock_changed', payload);
    io.to(tenantPosRoom(tenantId)).emit('menu:stock_changed', payload);
    io.to(tenantPublicRoom(tenantId)).emit('menu:stock_changed', payload);
    io.to(tenantPublicRoom(tenantId)).emit('kitchen:menu_stock_updated', payload);
  }

  return {
    initSocket,
    emitOrderCreated,
    emitOrderStatusUpdated,
    emitMenuStockChanged,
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
