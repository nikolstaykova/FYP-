// The page's audio (Pip's voice, the mic) after the browser suspended it: see web/index.html.
import 'dart:js_interop';

@JS('pipWakeSound')
external JSFunction? get _wake;

@JS('pipSoundBlocked')
external JSFunction? get _blocked;

/// Start the page's audio again (works without a tap on most browsers; iPhones may need one).
void wakeSound() {
  try {
    _wake?.callAsFunction();
  } catch (_) {}
}

/// Some of the page's audio is still stopped: the learner needs to tap.
bool soundBlocked() {
  try {
    final r = _blocked?.callAsFunction();
    return r != null && (r as JSBoolean).toDart;
  } catch (_) {
    return false;
  }
}

@JS('pipPlayUrl')
external JSFunction? get _playUrl;

@JS('pipStopUrl')
external JSFunction? get _stopUrl;

/// Play a sound file (a voice sample) in the page's <audio>: call it inside the tap. [report] gets 'playing',
/// 'ended', 'error' or 'blocked'.
void playUrl(String url, void Function(String) report) {
  try {
    _playUrl?.callAsFunction(null, url.toJS, ((JSString e) => report(e.toDart)).toJS);
  } catch (_) {
    report('error');
  }
}

void stopUrl() {
  try {
    _stopUrl?.callAsFunction();
  } catch (_) {}
}

@JS('pipMicState')
external JSFunction? get _micState;

@JS('pipAskMic')
external JSFunction? get _askMic;

/// Is the microphone allowed: 'granted', 'denied', 'prompt' or 'unknown'.
Future<String> micState() async {
  try {
    final p = _micState?.callAsFunction() as JSPromise<JSString>?;
    return p == null ? 'unknown' : (await p.toDart).toDart;
  } catch (_) {
    return 'unknown';
  }
}

/// Ask for the microphone (call inside a tap: the browser shows its Allow prompt). 'granted', 'denied' or 'error'.
Future<String> askMic() async {
  try {
    final p = _askMic?.callAsFunction() as JSPromise<JSString>?;
    return p == null ? 'error' : (await p.toDart).toDart;
  } catch (_) {
    return 'error';
  }
}
