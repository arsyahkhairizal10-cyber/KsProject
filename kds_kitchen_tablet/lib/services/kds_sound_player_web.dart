import 'dart:js_interop';
import 'dart:js_interop_unsafe';

JSObject? _cachedAudioContext;

JSObject? _ensureAudioContext() {
  if (_cachedAudioContext != null) {
    return _cachedAudioContext;
  }
  final ctor =
      globalContext['AudioContext'] ?? globalContext['webkitAudioContext'];
  if (ctor == null || ctor.isUndefinedOrNull) {
    return null;
  }
  _cachedAudioContext = (ctor as JSFunction).callAsConstructor<JSObject>();
  return _cachedAudioContext;
}

/// Synthesizer bel restoran modern berbasis Web Audio API (jernih, hangat, anti-clipping).
///
/// - Selalu memanggil `audioContext.resume()` sebelum memutar nada.
/// - Menggunakan gelombang murni `sine` (+ harmonik oktaf ke-2 sangat halus untuk
///   resonansi lonceng) melalui `DynamicsCompressorNode` dengan puncak gain `0.55–0.62`
///   dan amplop `exponentialRampToValueAtTime` (attack `0.02 dtk`, fade-out mulus)
///   agar bebas distorsi dan tanpa bunyi klik/pop.
/// - **Pesanan Baru (2 ketukan naik):** `783.99 Hz` (G5, t=0.0s, durasi 0.55s) ->
///   `1046.50 Hz` (C6, t=0.28s, ekor resonansi ~1.05s, total ~1.33s).
/// - **Peringatan Terlambat / OVERDUE (2 ketukan halus):** `880 Hz` (A5) berjarak 0.3s.
Future<void> playPlatformChime({required bool isOverdue}) async {
  try {
    final ctx = _ensureAudioContext();
    if (ctx == null) return;

    // Pastikan AudioContext aktif sebelum menjadwalkan nada.
    final state = ctx['state'];
    if (state == null || state.dartify() != 'running') {
      final resumeResult = ctx.callMethod<JSAny?>('resume'.toJS);
      if (resumeResult != null && resumeResult.isA<JSPromise>()) {
        await (resumeResult as JSPromise).toDart.catchError((Object? _) => null);
      }
    }

    final currentTimeObj = ctx['currentTime'];
    if (currentTimeObj == null || currentTimeObj.isUndefinedOrNull) return;
    final now = (currentTimeObj as JSNumber).toDartDouble + 0.02;

    // DynamicsCompressorNode mencegah clipping/pecah suara meski nada bertumpuk.
    final compressor = ctx.callMethod<JSObject>('createDynamicsCompressor'.toJS);
    (compressor['threshold'] as JSObject)
        .callMethod<JSAny?>('setValueAtTime'.toJS, (-12.0).toJS, now.toJS);
    (compressor['knee'] as JSObject)
        .callMethod<JSAny?>('setValueAtTime'.toJS, 18.0.toJS, now.toJS);
    (compressor['ratio'] as JSObject)
        .callMethod<JSAny?>('setValueAtTime'.toJS, 4.0.toJS, now.toJS);
    (compressor['attack'] as JSObject)
        .callMethod<JSAny?>('setValueAtTime'.toJS, 0.005.toJS, now.toJS);
    (compressor['release'] as JSObject)
        .callMethod<JSAny?>('setValueAtTime'.toJS, 0.15.toJS, now.toJS);

    compressor.callMethod<JSAny?>('connect'.toJS, ctx['destination']);

    void schedulePureBellNote({
      required double frequency,
      required double startOffset,
      required double totalDuration,
      required double peakGain,
      double overtoneRatio = 0.0,
    }) {
      final startTime = now + startOffset;
      final attackEnd = startTime + 0.02; // 20ms attack mulus (bebas klik/pop)
      final endTime = startTime + totalDuration;

      void attachSineVoice(double voiceFreq, double voicePeak, double decayDur) {
        final voiceEnd = startTime + decayDur;
        final osc = ctx.callMethod<JSObject>('createOscillator'.toJS);
        final gain = ctx.callMethod<JSObject>('createGain'.toJS);

        osc['type'] = 'sine'.toJS;
        (osc['frequency'] as JSObject).callMethod<JSAny?>(
          'setValueAtTime'.toJS,
          voiceFreq.toJS,
          startTime.toJS,
        );

        final gainParam = gain['gain'] as JSObject;
        gainParam.callMethod<JSAny?>(
          'setValueAtTime'.toJS,
          0.0001.toJS,
          startTime.toJS,
        );
        gainParam.callMethod<JSAny?>(
          'exponentialRampToValueAtTime'.toJS,
          voicePeak.toJS,
          attackEnd.toJS,
        );
        gainParam.callMethod<JSAny?>(
          'exponentialRampToValueAtTime'.toJS,
          0.0001.toJS,
          voiceEnd.toJS,
        );

        osc.callMethod<JSAny?>('connect'.toJS, gain);
        gain.callMethod<JSAny?>('connect'.toJS, compressor);
        osc.callMethod<JSAny?>('start'.toJS, startTime.toJS);
        osc.callMethod<JSAny?>('stop'.toJS, (voiceEnd + 0.03).toJS);
      }

      // Nada utama murni sine.
      attachSineVoice(frequency, peakGain, totalDuration);

      // Harmonik oktaf ke-2 sangat halus untuk warna bel yang hangat & jernih.
      if (overtoneRatio > 0) {
        attachSineVoice(
          frequency * 2.0,
          peakGain * overtoneRatio,
          totalDuration * 0.55,
        );
      }

      // Pastikan referensi akhir bersih.
      if (endTime <= startTime) return;
    }

    if (isOverdue) {
      // Peringatan OVERDUE: 2 ketukan nada hangat 880 Hz (A5) berjarak 0.30 detik.
      schedulePureBellNote(
        frequency: 880.0,
        startOffset: 0.0,
        totalDuration: 0.28,
        peakGain: 0.56,
      );
      schedulePureBellNote(
        frequency: 880.0,
        startOffset: 0.30,
        totalDuration: 0.48,
        peakGain: 0.60,
      );
    } else {
      // Pesanan Baru Masuk: 2 ketukan lonceng naik harmonis (Ding-Dong G5 -> C6).
      // Ketukan 1: 783.99 Hz (G5) t=0.0s, resonansi lembut 0.55 detik.
      schedulePureBellNote(
        frequency: 783.99,
        startOffset: 0.0,
        totalDuration: 0.55,
        peakGain: 0.56,
        overtoneRatio: 0.12,
      );
      // Ketukan 2: 1046.50 Hz (C6) t=0.28s, ekor resonansi panjang 1.05 detik (total ~1.33s).
      schedulePureBellNote(
        frequency: 1046.50,
        startOffset: 0.28,
        totalDuration: 1.05,
        peakGain: 0.60,
        overtoneRatio: 0.10,
      );
    }
  } catch (_) {
    // Tangani dengan aman apabila browser memblokir audio sebelum gestur pengguna.
  }
}
