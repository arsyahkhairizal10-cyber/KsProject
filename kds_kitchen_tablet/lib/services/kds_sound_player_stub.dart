import 'package:flutter/services.dart';

/// Fallback pemutar nada notifikasi untuk platform non-web (Android / Desktop / Test).
Future<void> playPlatformChime({required bool isOverdue}) async {
  try {
    await SystemSound.play(SystemSoundType.alert);
    if (isOverdue) {
      await HapticFeedback.heavyImpact();
    } else {
      await HapticFeedback.mediumImpact();
    }
  } catch (_) {
    // Abaikan jika platform tidak mendukung suara sistem atau haptic.
  }
}
