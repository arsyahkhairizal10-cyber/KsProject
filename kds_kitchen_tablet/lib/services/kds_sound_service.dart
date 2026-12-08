import 'kds_sound_player_stub.dart'
    if (dart.library.js_interop) 'kds_sound_player_web.dart' as platform_sound;

/// Layanan notifikasi audio (chime/beep) untuk KDS Dapur.
///
/// Menggunakan Web Audio API pada Chrome/Web dan `SystemSound` pada Android/mobile
/// tanpa ketergantungan file aset eksternal.
class KdsSoundService {
  const KdsSoundService();

  static const String soundEnabledPrefKey = 'kds_sound_enabled';

  /// Memainkan nada lonceng singkat saat pesanan baru masuk.
  Future<void> playNewOrderChime() {
    return platform_sound.playPlatformChime(isOverdue: false);
  }

  /// Memainkan nada peringatan saat tiket berubah status menjadi `OVERDUE • TERLAMBAT`.
  Future<void> playOverdueAlert() {
    return platform_sound.playPlatformChime(isOverdue: true);
  }
}
