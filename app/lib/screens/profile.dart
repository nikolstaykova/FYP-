// The learner's profile (30 Dec 2026): set up once when the app is first opened (name, level, Pip's voice, plan),
// then seen and changed any time from Home's profile button: completed lessons, plan (up or down), voice, level.
// Everything is kept on the phone (shared preferences, through Pip.saveMe) and used straight away.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../api.dart';
import '../models.dart';
import '../pip/audio.dart';
import '../pip/sound_stub.dart' if (dart.library.js_interop) '../pip/sound_web.dart' as sound;
import '../pip/pip.dart';
import '../progress.dart';
import '../theme.dart';
import '../widgets/bouncy.dart';
import 'connect.dart';
import 'home.dart';

const levels = [('beginner', 'Beginner', 'New to this'), ('some', 'Some experience', 'Built a few things'),
  ('advanced', 'Advanced', 'Just check my work')];

/// How Pip talks (the server's tutor/live.py PERSONALITIES); 'own' is the learner's own words.
const personalities = [
  ('teacher', 'Teacher', 'Explains simply and steadily, one thing at a time'),
  ('brother', 'Big brother', 'Jokes, teases you a little, laughs with you, still helps properly'),
  ('friend', 'Kind friend', 'Warm and encouraging, cheers you on'),
  ('own', 'Your own', 'Describe how Pip should be'),
];

String personalityName(String p) => personalities.where((x) => x.$1 == p).firstOrNull?.$2 ?? 'Teacher';

/// The plans: which model checks each build step (MODEL_API_RESEARCH.md "Plans"). No payment yet: a switch.
const plans = [
  ('base', 'Base', 'Gemini checks your steps', 'Accurate and quick. About 8 seconds a check.'),
  ('max', 'Max', 'The most accurate checks', 'GPT-6.3 Astra: the fewest mistakes and the fastest answers, about 6 seconds a check.'),
];

String planName(String p) => plans.where((x) => x.$1 == p).firstOrNull?.$2 ?? 'Base';

// ---------------------------------------------------------------- set up once

/// The first time the app opens: four short questions, then Home. Never shown again (Profile changes them).
class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key});

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _name = TextEditingController(text: Pip.name);
  String _level = Pip.level.isEmpty ? 'beginner' : Pip.level;
  String _voice = Pip.voice.isEmpty ? Pip.voices.first.$1 : Pip.voice;
  String _plan = Pip.plan.isEmpty ? 'base' : Pip.plan;
  String _persona = Pip.personality;
  String _personaText = Pip.personalityText;
  int _page = 0;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    Pip.name = _name.text.trim();
    Pip.level = _level;
    Pip.voice = _voice;
    Pip.plan = _plan;
    Pip.personality = _persona == 'own' && _personaText.isEmpty ? 'teacher' : _persona;
    Pip.personalityText = _personaText;
    Pip.profileDone = true;
    await Pip.saveMe();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const HomeScreen()), (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final pages = [
      _Ask(
        title: "Hi, I'm Pip.\nWhat's your name?",
        child: TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          style: const TextStyle(fontSize: 22),
          decoration: InputDecoration(
            hintText: 'Your name',
            filled: true,
            fillColor: Pq.card,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
          ),
          onChanged: (_) => setState(() {}), // Next turns on once there is a name
          onSubmitted: (v) => v.trim().isEmpty ? null : setState(() => _page = 1),
        ),
      ),
      _Ask(title: 'How much have you built before?', child: LevelPicker(value: _level, onPick: (v) => setState(() => _level = v))),
      _Ask(title: 'Pick my voice', child: VoicePicker(value: _voice, onPick: (v) => setState(() => _voice = v))),
      _Ask(
          title: 'How should I be?',
          child: PersonalityPicker(
              value: _persona,
              text: _personaText,
              onPick: (id, text) => setState(() {
                    _persona = id;
                    _personaText = text;
                  }))),
      _Ask(title: 'Choose your plan', child: PlanPicker(value: _plan, onPick: (v) => setState(() => _plan = v))),
    ];
    final last = _page == pages.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  for (var i = 0; i < pages.length; i++)
                    Expanded(
                      child: Container(
                        height: 4,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                            color: i <= _page ? Pq.blue : const Color(0xFFD1D1D6), borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                ]),
                const SizedBox(height: 28),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: KeyedSubtree(key: ValueKey(_page), child: pages[_page]),
                  ),
                ),
                Row(children: [
                  if (_page > 0)
                    TextButton(
                        onPressed: () => setState(() => _page--),
                        child: const Text('Back', style: TextStyle(fontSize: 17, color: Pq.muted))),
                  const Spacer(),
                  Bouncy(
                    onTap: _page == 0 && _name.text.trim().isEmpty ? null : () => last ? _finish() : setState(() => _page++),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 16),
                      decoration: BoxDecoration(color: Pq.ink, borderRadius: BorderRadius.circular(16)),
                      child: Text(last ? "Let's start" : 'Next',
                          style: t.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Ask extends StatelessWidget {
  const _Ask({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListView(children: [
        Text(title, style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.2)),
        const SizedBox(height: 24),
        child,
      ]).animate().fadeIn(duration: 220.ms).slideX(begin: 0.04);
}

// ---------------------------------------------------------------- the pickers (setup and Profile)

class LevelPicker extends StatelessWidget {
  const LevelPicker({super.key, required this.value, required this.onPick});

  final String value;
  final void Function(String) onPick;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (id, name, how) in levels)
          _Choice(selected: value == id, title: name, subtitle: how, onTap: () => onPick(id)),
      ]);
}

/// How Pip talks: three kinds, or the learner's own description.
class PersonalityPicker extends StatefulWidget {
  const PersonalityPicker({super.key, required this.value, required this.text, required this.onPick});

  final String value;
  final String text;
  final void Function(String id, String text) onPick;

  @override
  State<PersonalityPicker> createState() => _PersonalityPickerState();
}

class _PersonalityPickerState extends State<PersonalityPicker> {
  late final _own = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (id, name, how) in personalities)
          _Choice(selected: widget.value == id, title: name, subtitle: how, onTap: () => widget.onPick(id, _own.text.trim())),
        if (widget.value == 'own')
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: TextField(
              controller: _own,
              maxLines: 3,
              maxLength: 400,
              autofocus: widget.text.isEmpty,
              decoration: InputDecoration(
                hintText: 'e.g. "Like a cool coach: short, upbeat, a pun now and then"',
                filled: true,
                fillColor: Pq.card,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
              onChanged: (v) => widget.onPick('own', v.trim()),
            ),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('Pip always stays accurate, kind and right for any age.', style: TextStyle(color: Pq.muted, fontSize: 13)),
        ),
      ]);
}

/// Pip's voices, each with a play button: a short hello in that voice (made once by the server, then instant).
class VoicePicker extends StatefulWidget {
  const VoicePicker({super.key, required this.value, required this.onPick});

  final String value;
  final void Function(String) onPick;

  @override
  State<VoicePicker> createState() => _VoicePickerState();
}

class _VoicePickerState extends State<VoicePicker> {
  static final _player = PcmPlayer();
  String? _loading; // a sample on its way
  String? _playing; // the sample playing now
  int _run = 0; // the latest tap (an older sample's end must not clear a newer one)

  /// Play a voice's hello. On the web: the page's <audio>, started right here in the tap (iPhones only let a tap
  /// start sound, and it plays with the silent switch on). The installed app: Pip's player.
  void _play(String voice) {
    final run = ++_run;
    if (_playing == voice) {  // a second tap stops it
      sound.stopUrl();
      _player.flush();
      setState(() => _playing = null);
      return;
    }
    setState(() {
      _loading = voice;
      _playing = null;
    });
    if (kIsWeb) {
      final url = Api.instance.url('/api/tutor/voice', {'voice': voice, 'format': 'wav'}).toString();
      sound.playUrl(url, (e) {
        if (!mounted || run != _run) return;
        setState(() {
          if (e == 'playing') {
            _loading = null;
            _playing = voice;
          } else {
            _loading = null;
            _playing = null;
          }
        });
        if (e == 'blocked' || e == 'error') {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(e == 'blocked' ? 'Tap the play button again to hear it.' : "Couldn't play that voice.")));
        }
      });
      return;
    }
    PcmPlayer.prime();
    Api.instance.voiceSample(voice).then((pcm) {
      if (!mounted || run != _run) return;
      _player.flush();
      _player.push(pcm);
      setState(() {
        _loading = null;
        _playing = voice;
      });
      // 16-bit, 24 kHz: two bytes a sample
      Future.delayed(Duration(milliseconds: pcm.length * 1000 ~/ 48000 + 300), () {
        if (mounted && run == _run) setState(() => _playing = null);
      });
    }).catchError((Object e) {
      if (mounted) setState(() => _loading = null);
    });
  }

  @override
  void dispose() {
    sound.stopUrl();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (name, how) in Pip.voices)
          _Choice(
            selected: widget.value == name,
            title: name,
            subtitle: _playing == name ? 'Playing…' : how,
            onTap: () {
              widget.onPick(name);
              _play(name); // choosing a voice plays it too
            },
            onPlay: () => _play(name),
            playing: _loading == name,
            sounding: _playing == name,
          ),
      ]);
}

class PlanPicker extends StatelessWidget {
  const PlanPicker({super.key, required this.value, required this.onPick});

  final String value;
  final void Function(String) onPick;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (id, name, line, more) in plans)
          _Choice(selected: value == id, title: name, subtitle: '$line\n$more', badge: id == 'max' ? 'Best' : null, onTap: () => onPick(id)),
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text('You can change it any time in your profile.', style: TextStyle(color: Pq.muted)),
        ),
      ]);
}

class _Choice extends StatelessWidget {
  const _Choice({required this.selected, required this.title, required this.subtitle, required this.onTap, this.badge,
      this.onPlay, this.playing = false, this.sounding = false});

  final bool selected;
  final String title;
  final String subtitle;
  final String? badge;
  final VoidCallback onTap;
  final VoidCallback? onPlay; // a voice: hear it
  final bool playing; // its sample is loading
  final bool sounding; // its sample is playing now

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Bouncy(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: selected ? Pq.blueSoft : Pq.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: selected ? Pq.blue : Colors.transparent, width: 2),
            ),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    if (badge != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: Pq.blue, borderRadius: BorderRadius.circular(8)),
                        child: Text(badge!, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ]),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(color: Pq.muted, height: 1.35)),
                ]),
              ),
              if (onPlay != null)
                IconButton(
                  tooltip: sounding ? 'Stop' : 'Hear $title',
                  onPressed: onPlay,
                  icon: playing
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Pq.blue))
                      : sounding
                          ? const _Bars()
                          : const Icon(Icons.play_circle_fill_rounded, color: Pq.blue, size: 30),
                ),
              Icon(selected ? Icons.check_circle_rounded : Icons.circle_outlined, color: selected ? Pq.blue : const Color(0xFFC7C7CC)),
            ]),
          ),
        ),
      );
}

// ---------------------------------------------------------------- Profile (Home's profile button)

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final Future<(List<LessonSummary>, Set<String>)> _done = () async {
    final all = await Api.instance.lessons().catchError((_) => <LessonSummary>[]);
    return (all, await Progress.finished());
  }();

  Future<void> _save() async {
    await Pip.saveMe();
    if (mounted) setState(() {});
  }

  void _sheet(String title, Widget Function(void Function(VoidCallback)) body) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) => SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 16), children: [
                Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 14),
                body(set),
              ]),
            ),
          ),
        ),
      );

  void _editName() {
    final c = TextEditingController(text: Pip.name);
    _sheet('Your name', (_) => TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(filled: true, fillColor: Pq.card,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
          onSubmitted: (v) {
            Pip.name = v.trim();
            _save();
            Navigator.pop(context);
          },
        ));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final initial = Pip.name.isEmpty ? '?' : Pip.name.characters.first.toUpperCase();
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: [
            Row(children: [
              CircleAvatar(
                radius: 34,
                backgroundColor: Pq.blue,
                child: Text(initial, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(Pip.name.isEmpty ? 'Learner' : Pip.name, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  Text('${levels.where((l) => l.$1 == Pip.level).firstOrNull?.$2 ?? 'Beginner'} · ${planName(Pip.plan)} plan',
                      style: const TextStyle(color: Pq.muted)),
                ]),
              ),
            ]),
            const SizedBox(height: 24),
            _Section(title: 'Completed lessons', children: [
              FutureBuilder<(List<LessonSummary>, Set<String>)>(
                future: _done,
                builder: (_, snap) {
                  if (!snap.hasData) return const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator());
                  final (all, done) = snap.data!;
                  final rows = [for (final l in all) if (done.contains(l.id)) l];
                  if (rows.isEmpty) {
                    return const Padding(padding: EdgeInsets.all(16), child: Text('None yet. Finish a lesson and it shows here.',
                        style: TextStyle(color: Pq.muted)));
                  }
                  return Column(children: [
                    for (final l in rows)
                      ListTile(
                        leading: Text(lessonEmoji(l), style: const TextStyle(fontSize: 22)),
                        title: Text(l.name),
                        trailing: const Icon(Icons.check_circle_rounded, color: Pq.blue),
                      ),
                  ]);
                },
              ),
            ]),
            _Section(title: 'Plan', children: [
              ListTile(
                title: Text('${planName(Pip.plan)} plan'),
                subtitle: Text(plans.where((p) => p.$1 == (Pip.plan.isEmpty ? 'base' : Pip.plan)).first.$3),
                trailing: Text(Pip.plan == 'max' ? 'Change' : 'Upgrade', style: const TextStyle(color: Pq.blue, fontSize: 16)),
                onTap: () => _sheet('Your plan', (set) => PlanPicker(
                      value: Pip.plan.isEmpty ? 'base' : Pip.plan,
                      onPick: (v) {
                        Pip.plan = v;
                        _save();
                        set(() {});
                      },
                    )),
              ),
            ]),
            _Section(title: 'Pip', children: [
              ListTile(
                title: const Text("Pip's voice"),
                trailing: Text(Pip.voice.isEmpty ? Pip.voices.first.$1 : Pip.voice, style: const TextStyle(color: Pq.muted, fontSize: 16)),
                onTap: () => _sheet("Pip's voice", (set) => VoicePicker(
                      value: Pip.voice.isEmpty ? Pip.voices.first.$1 : Pip.voice,
                      onPick: (v) {
                        Pip.voice = v;
                        _save();
                        set(() {});
                      },
                    )),
              ),
              const Divider(height: 1, indent: 16),
              ListTile(
                title: const Text("Pip's personality"),
                trailing: Text(personalityName(Pip.personality), style: const TextStyle(color: Pq.muted, fontSize: 16)),
                onTap: () => _sheet("Pip's personality", (set) => PersonalityPicker(
                      value: Pip.personality,
                      text: Pip.personalityText,
                      onPick: (id, text) {
                        Pip.personality = id;
                        Pip.personalityText = text;
                        _save();
                        set(() {});
                      },
                    )),
              ),
              const Divider(height: 1, indent: 16),
              ListTile(
                title: const Text('Your level'),
                trailing: Text(levels.where((l) => l.$1 == Pip.level).firstOrNull?.$2 ?? 'Beginner',
                    style: const TextStyle(color: Pq.muted, fontSize: 16)),
                onTap: () => _sheet('Your level', (set) => LevelPicker(
                      value: Pip.level.isEmpty ? 'beginner' : Pip.level,
                      onPick: (v) {
                        Pip.level = v;
                        _save();
                        set(() {});
                      },
                    )),
              ),
              const Divider(height: 1, indent: 16),
              ListTile(
                title: const Text('Your name'),
                trailing: Text(Pip.name, style: const TextStyle(color: Pq.muted, fontSize: 16)),
                onTap: _editName,
              ),
            ]),
            _Section(title: 'App', children: [
              ListTile(
                title: const Text('Server'),
                trailing: const Icon(Icons.chevron_right_rounded, color: Pq.faint),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectScreen())),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(title.toUpperCase(),
                style: const TextStyle(fontSize: 13, color: Pq.faint, letterSpacing: 0.6, fontWeight: FontWeight.w500)),
          ),
          Container(
            decoration: BoxDecoration(color: Pq.card, borderRadius: BorderRadius.circular(16)),
            clipBehavior: Clip.antiAlias,
            child: Column(children: children),
          ),
        ]),
      );
}

/// Three bars rising and falling: a voice sample is playing (tap to stop).
class _Bars extends StatelessWidget {
  const _Bars();

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 30,
        height: 30,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 5,
              height: 22,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(color: Pq.blue, borderRadius: BorderRadius.circular(3)),
            )
                .animate(onPlay: (a) => a.repeat(reverse: true), delay: (i * 140).ms)
                .scaleY(begin: 0.3, end: 1, duration: 380.ms, curve: Curves.easeInOut),
        ]),
      );
}
