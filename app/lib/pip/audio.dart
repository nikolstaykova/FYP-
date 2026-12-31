// Pip's voice from Gemini Live: 16-bit PCM at 24 kHz, played as it arrives; dropped at once when the learner talks
// over it.
import 'dart:typed_data';

import 'package:mp_audio_stream/mp_audio_stream.dart';

class PcmPlayer {
  static const rate = 24000;
  // one sound output for the app: switched on during a tap (prime), so a Pip that starts a moment later, once the
  // lesson has loaded, may play (30 Dec: the web blocked Pip's voice when it started after the tap)
  static AudioStream? _shared;

  /// Call inside a tap (opening a lesson): turns the sound on for Pip before it starts.
  static void prime() {
    _shared ??= getAudioStream()..init(sampleRate: rate, channels: 1, bufferMilliSec: 30000, waitingBufferMilliSec: 60);
    _shared!.resume();
  }
  DateTime _endsAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Call from a tap (the web needs a user action to start sound).
  void start() {
    _shared ??= getAudioStream()..init(sampleRate: rate, channels: 1, bufferMilliSec: 30000, waitingBufferMilliSec: 60);
    _shared!.resume();
  }

  /// Still talking: what was pushed has not all played yet.
  bool get playing => DateTime.now().isBefore(_endsAt);

  void push(Uint8List pcm16) {
    final out = _shared;
    if (out == null || pcm16.length < 2) return;
    final bd = ByteData.sublistView(pcm16);
    final n = pcm16.length ~/ 2;
    final f = Float32List(n);
    for (var i = 0; i < n; i++) {
      f[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
    }
    out.push(f);
    final now = DateTime.now();
    final from = _endsAt.isAfter(now) ? _endsAt : now.add(const Duration(milliseconds: 60));
    _endsAt = from.add(Duration(microseconds: n * 1000000 ~/ rate));
  }

  /// The learner interrupted: drop what is still buffered.
  void flush() {
    _endsAt = DateTime.fromMillisecondsSinceEpoch(0);
    final out = _shared;
    if (out == null) return;
    out.uninit();
    out.init(sampleRate: rate, channels: 1, bufferMilliSec: 30000, waitingBufferMilliSec: 60);
    out.resume();
  }

  void dispose() {} // the shared output stays on for the next lesson (switched on once, during a tap)
}
