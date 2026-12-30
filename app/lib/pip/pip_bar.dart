// Pip's panel at the bottom of the session: the orb (listening / thinking / talking), the last words, and the
// controls. Tap the words to see the whole conversation.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import '../widgets/bouncy.dart';
import 'pip.dart';

class PipBar extends StatelessWidget {
  const PipBar({super.key, required this.pip, required this.onStart});

  final Pip pip;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: pip,
        builder: (context, _) {
          final dark = Theme.of(context).brightness == Brightness.dark;
          final last = pip.lines.where((l) => l.who != 'sys').toList();
          final sys = pip.on && pip.soundBlocked
              ? "Tap here to hear Pip again (the phone paused the sound)"
              : pip.lines.isNotEmpty && pip.lines.last.who == 'sys' ? pip.lines.last.text : null;
          return Container(
            decoration: BoxDecoration(
              color: dark ? Pq.cardDark : Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 20, offset: const Offset(0, -4))],
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                  Bouncy(onTap: pip.on ? (pip.state == PipState.speaking ? pip.hush : null) : onStart, child: Orb(state: pip.state, size: 44)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => pip.soundBlocked ? pip.wake() : _transcript(context),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(_label(pip), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: _colour(pip.state))),
                        const SizedBox(height: 2),
                        Text(
                          sys ?? (last.isEmpty ? (pip.on ? 'Just talk to me.' : "Tap me and I'll guide you through it.") : last.last.text.trim()),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: sys != null ? Pq.missing : (last.isNotEmpty && last.last.who == 'learner' ? Pq.muted : null),
                            fontStyle: last.isNotEmpty && last.last.who == 'learner' ? FontStyle.italic : null,
                            height: 1.25,
                          ),
                        ),
                      ]),
                    ),
                  ),
                  if (pip.on)
                    // one menu instead of four icons (30 Dec redesign): voice, typing, mute, end
                    PopupMenuButton<String>(
                      tooltip: 'Pip',
                      icon: const Icon(Icons.more_horiz_rounded, color: Pq.faint),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      onSelected: (v) => switch (v) {
                        'voice' => _voices(context),
                        'type' => _type(context),
                        'mute' => pip.setMuted(!pip.muted),
                        _ => pip.stop(),
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'type', child: ListTile(leading: Icon(Icons.keyboard_rounded), title: Text('Type to Pip'))),
                        PopupMenuItem(
                            value: 'mute',
                            child: ListTile(
                                leading: Icon(pip.muted ? Icons.mic_rounded : Icons.mic_off_rounded),
                                title: Text(pip.muted ? 'Unmute the microphone' : 'Mute the microphone'))),
                        const PopupMenuItem(value: 'voice', child: ListTile(leading: Icon(Icons.record_voice_over_rounded), title: Text("Pip's voice"))),
                        const PopupMenuItem(
                            value: 'end', child: ListTile(leading: Icon(Icons.stop_circle_rounded, color: Pq.missing), title: Text('End Pip'))),
                      ],
                    )
                  else
                    Bouncy(
                      onTap: onStart,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(color: Pq.ink, borderRadius: BorderRadius.circular(20)),
                        child: const Text('Talk to Pip', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                      ),
                    ),
                ]),
              ),
            ),
          );
        },
      );

  static String _label(Pip p) => switch (p.state) {
        PipState.off => p.lines.isEmpty ? 'Pip' : 'Pip · paused',
        PipState.connecting => 'Pip · connecting…',
        PipState.listening => p.muted ? 'Pip · muted' : 'Pip · listening',
        PipState.thinking => 'Pip · thinking…',
        PipState.speaking => 'Pip · talking (tap me to stop)',
      };

  static Color _colour(PipState s) => switch (s) {
        PipState.off => Pq.faint,
        PipState.connecting || PipState.thinking => Pq.muted,
        PipState.listening || PipState.speaking => Pq.blueDeep,
      };

  /// Pip's voice: a list to pick from; the new voice says hello straight away when Pip is on.
  void _voices(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text("Pip's voice", style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          for (final (name, how) in Pip.voices)
            ListTile(
              title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(how),
              trailing: (Pip.voice.isEmpty ? 'Achernar' : Pip.voice) == name
                  ? const Icon(Icons.check_rounded, color: Pq.have)
                  : null,
              onTap: () {
                Navigator.pop(ctx);
                pip.setVoice(name);
              },
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Text(pip.on ? 'Pip says hello in the new voice.' : 'Start Pip to hear it.',
                style: const TextStyle(color: Pq.muted)),
          ),
        ]),
      ),
    );
  }

  void _type(BuildContext context) {
    final c = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: TextField(
          controller: c,
          autofocus: true,
          textInputAction: TextInputAction.send,
          decoration: InputDecoration(
            hintText: 'Say something to Pip',
            filled: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          ),
          onSubmitted: (t) {
            if (t.trim().isEmpty) return;
            pip.caption('learner', t.trim());
            pip.tell(t.trim());
            Navigator.pop(ctx);
          },
        ),
      ),
    );
  }

  void _transcript(BuildContext context) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (_, scroll) => ListenableBuilder(
          listenable: pip,
          builder: (_, _) => Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(children: [
                Text('Talking with Pip', style: Theme.of(ctx).textTheme.titleLarge),
                const Spacer(),
                Text('${(pip.cost * 100).toStringAsFixed(1)}¢ of €4', style: const TextStyle(color: Pq.muted)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (pip.cost / pip.cap).clamp(0, 1),
                  minHeight: 5,
                  color: pip.cost >= pip.warn ? Pq.check : Pq.have,
                  backgroundColor: Pq.have.withValues(alpha: 0.12),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.all(16),
                children: [
                  if (pip.lines.isEmpty) const Text('Nothing said yet.', style: TextStyle(color: Pq.muted)),
                  for (final l in pip.lines) _Bubble(line: l),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.line});

  final PipLine line;

  @override
  Widget build(BuildContext context) {
    if (line.who == 'sys') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(line.text, textAlign: TextAlign.center, style: const TextStyle(color: Pq.muted, fontSize: 12.5)),
      );
    }
    final me = line.who == 'learner';
    return Align(
      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: me ? Pq.electronics : Pq.electronics.withValues(alpha: 0.09),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(me ? 18 : 4),
            bottomRight: Radius.circular(me ? 4 : 18),
          ),
        ),
        child: Text(line.text.trim(), style: TextStyle(color: me ? Colors.white : null, height: 1.3)),
      ),
    );
  }
}

/// Pip itself: a soft ball that breathes while listening, swirls while thinking and pulses while talking.
class Orb extends StatefulWidget {
  const Orb({super.key, required this.state, this.size = 52});

  final PipState state;
  final double size;

  @override
  State<Orb> createState() => _OrbState();
}

/// Pip as a Siri-like orb (30 Dec 2026 redesign): swirling blues and violet with a soft halo. It swirls fast and
/// breathes while Pip speaks, slowly while it listens, steadily while it thinks, and rests pale when Pip is off.
/// Still when the phone asks for less motion.
class _OrbState extends State<Orb> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();

  static const _swirl = [Color(0xFF0A84FF), Color(0xFF5E5CE6), Color(0xFFBF5AF2), Color(0xFF64D2FF), Color(0xFF0A84FF)];

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final off = s == PipState.off;
    final d = widget.size;
    return AnimatedBuilder(
      animation: _t,
      builder: (_, _) {
        final v = still ? 0.0 : _t.value * 2 * math.pi;
        final (turn, breathe, glow) = switch (s) {
          PipState.speaking => (v * 3, 0.08 * math.sin(v * 9).abs(), 0.85),
          PipState.listening => (v, 0.04 * (0.5 + 0.5 * math.sin(v * 3)), 0.55),
          PipState.thinking || PipState.connecting => (v * 2, 0.0, 0.45),
          PipState.off => (0.0, 0.0, 0.0),
        };
        final scale = 1 + breathe;
        return SizedBox(
          width: d,
          height: d,
          child: Transform.scale(
            scale: scale,
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
              if (!off)
                Container(
                  width: d,
                  height: d,
                  decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
                    BoxShadow(color: const Color(0xFF5A8CFF).withValues(alpha: 0.45 * glow), blurRadius: d * 0.45, spreadRadius: d * 0.04),
                    BoxShadow(color: const Color(0xFFBF5AF2).withValues(alpha: 0.25 * glow), blurRadius: d * 0.7),
                  ]),
                ),
              ClipOval(
                child: SizedBox(
                  width: d,
                  height: d,
                  child: Stack(fit: StackFit.expand, children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: SweepGradient(
                          transform: GradientRotation(turn),
                          colors: off ? const [Color(0xFFB8C4D9), Color(0xFFD5DCE8), Color(0xFFC6CBE6), Color(0xFFB8C4D9)] : _swirl,
                        ),
                      ),
                    ),
                    if (!off)
                      Padding(
                        padding: EdgeInsets.all(d * 0.1),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: SweepGradient(
                              transform: GradientRotation(-turn * 1.6 + 2),
                              colors: [
                                Colors.white.withValues(alpha: 0),
                                Colors.white.withValues(alpha: 0.75),
                                const Color(0xFF64D2FF).withValues(alpha: 0.55),
                                Colors.white.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(-0.2, -0.3),
                          radius: 0.55,
                          colors: [Colors.white.withValues(alpha: off ? 0.5 : 0.85), Colors.white.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}
