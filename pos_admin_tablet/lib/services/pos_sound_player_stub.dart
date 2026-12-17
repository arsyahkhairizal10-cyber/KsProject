import 'package:flutter/services.dart';

Future<void> playPosChime() async {
  try {
    await SystemSound.play(SystemSoundType.alert);
  } catch (_) {}
}
