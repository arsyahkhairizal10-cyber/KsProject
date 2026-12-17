import 'dart:js_interop';
import 'dart:js_interop_unsafe';

JSObject? _cachedPosAudioCtx;

Future<void> playPosChime() async {
  try {
    var ctx = _cachedPosAudioCtx;
    if (ctx == null) {
      final ctor =
          globalContext['AudioContext'] ?? globalContext['webkitAudioContext'];
      if (ctor == null || ctor.isUndefinedOrNull) return;
      ctx = (ctor as JSFunction).callAsConstructor<JSObject>();
      _cachedPosAudioCtx = ctx;
    }

    final state = ctx['state'];
    if (state == null || state.dartify() != 'running') {
      final res = ctx.callMethod<JSAny?>('resume'.toJS);
      if (res != null && res.isA<JSPromise>()) {
        await (res as JSPromise).toDart.catchError((Object? _) => null);
      }
    }

    final nowObj = ctx['currentTime'];
    if (nowObj == null || nowObj.isUndefinedOrNull) return;
    final now = (nowObj as JSNumber).toDartDouble + 0.02;

    void playNote(double freq, double offset, double dur, double peak) {
      final start = now + offset;
      final end = start + dur;
      final osc = ctx!.callMethod<JSObject>('createOscillator'.toJS);
      final gain = ctx.callMethod<JSObject>('createGain'.toJS);
      osc['type'] = 'sine'.toJS;
      (osc['frequency'] as JSObject).callMethod<JSAny?>(
        'setValueAtTime'.toJS,
        freq.toJS,
        start.toJS,
      );
      final gp = gain['gain'] as JSObject;
      gp.callMethod<JSAny?>('setValueAtTime'.toJS, 0.0001.toJS, start.toJS);
      gp.callMethod<JSAny?>(
        'exponentialRampToValueAtTime'.toJS,
        peak.toJS,
        (start + 0.02).toJS,
      );
      gp.callMethod<JSAny?>(
        'exponentialRampToValueAtTime'.toJS,
        0.0001.toJS,
        end.toJS,
      );
      osc.callMethod<JSAny?>('connect'.toJS, gain);
      gain.callMethod<JSAny?>('connect'.toJS, ctx['destination']);
      osc.callMethod<JSAny?>('start'.toJS, start.toJS);
      osc.callMethod<JSAny?>('stop'.toJS, (end + 0.03).toJS);
    }

    // 2 ketukan lonceng jernih (G5 -> C6) agar kasir langsung sadar ada pesanan baru masuk
    playNote(783.99, 0.0, 0.45, 0.45);
    playNote(1046.50, 0.24, 0.75, 0.50);
  } catch (_) {}
}
