import 'pos_sound_player_stub.dart'
    if (dart.library.js_interop) 'pos_sound_player_web.dart' as platform_sound;

/// Layanan nada notifikasi lembut untuk POS Kasir saat ada pesanan QRIS lunas otomatis
/// atau pesanan QR Bayar di Kasir baru masuk agar kasir langsung sadar.
class PosSoundService {
  const PosSoundService();

  Future<void> playIncomingOrderChime() {
    return platform_sound.playPosChime();
  }
}
