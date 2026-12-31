// A whole lesson with Pip: hello → (electronics: parts → camera → check) → build steps → done. LEGO lessons go
// straight to the cards: gather cards (find the pieces, check them with the camera) between the build steps.
//
// Pip leads by voice and acts through the tools below (the same as the web game, code/tutor/live.py TOOL_DEFS);
// every tool is also a button, and what the learner taps is told to Pip.
import 'dart:async';
import 'dart:convert';

import 'package:camera/camera.dart';
import 'package:confetti/confetti.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../models.dart';
import '../pip/pip.dart';
import '../pip/sound_stub.dart' if (dart.library.js_interop) '../pip/sound_web.dart' as sound;
import '../pip/pip_bar.dart';
import '../pip/summary.dart';
import '../screens/capture.dart';
import '../screens/check.dart';
import '../screens/gather.dart';
import '../parts/part_screen.dart';
import '../progress.dart';
import '../theme.dart';
import '../widgets/bouncy.dart';
import '../widgets/full_frame.dart';
import 'board_guide.dart';
import 'heard.dart';
import 'photo_guide.dart';
import 'theirs.dart';
import 'viewer.dart';

enum Stage { hello, parts, camera, result, build, done }

const _stageName = {
  Stage.hello: 'Hello',
  Stage.parts: 'Gather',
  Stage.camera: 'Show me',
  Stage.result: 'Check',
  Stage.build: 'Build',
  Stage.done: 'Done',
};

const _levelName = {'beginner': 'beginner', 'some': 'some experience', 'advanced': 'advanced'};

class SessionScreen extends StatefulWidget {
  const SessionScreen({super.key, required this.summary, this.startPip = true, this.resumeStep = 0});

  final LessonSummary summary;
  final bool startPip;
  final int resumeStep; // Home's Continue: open on this step

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen> implements PipHost {
  final _api = Api.instance;
  late final Pip pip = Pip(this)..onHeard = _heard;
  final _viewer = ViewerController();
  final _confetti = ConfettiController(duration: const Duration(seconds: 2));

  LessonDetail? _b;
  String? _loadError;
  Stage _stage = Stage.hello;

  // the check
  final List<Shot> _photos = [];
  final _visible = ValueNotifier<List<double>?>(null); // the part of the frame on screen (installed app)
  String? _lookQuestion; // the browser: Pip's look waits for the learner's photo
  Stage _lookBack = Stage.build;
  String? _upload;
  Map<String, dynamic>? _last; // the server's raw answer
  String? _working; // a check is running: what to show
  Ask? _pending; // the close-up being taken (key "*": one for all)
  final Map<String, Map<String, dynamic>> _closeupDone = {}; // a close-up the learner gave by tapping: its result for Pip
  Map<String, dynamic>? _closeupAllDone;
  int _gcard = 0; // the LEGO gather card being checked

  // the build
  int _i = 0;
  final Set<int> _done = {};
  final Map<int, Set<int>> _got = {}; // ticked pieces per card
  final Set<int> _partsGot = {};
  final Map<String, String> _cols = {}; // breadboard columns: the lesson's → the learner's (use_column)
  Map<String, dynamic>? _orient; // which way up their board is, from the step check (kept for the next photos)

  /// Their columns, with the lesson's other columns filled in the same way: when the checked columns all moved by
  /// one shift (and maybe ran the other way: 10 → 29, 14 → 25), the lesson's 15 becomes their 24, beside 25
  /// (26 Nov: Pip worked one out itself and put the LED's short leg in the resistor's column).
  Map<String, String> get _colsAll => theirColumns(_cols);

  /// A step's words as the learner sees them: their columns, their wire colours and parts.
  String _theirWay(String text) => applyEdits(text, theirEdits(text, _colsAll, _swaps));
  final Map<String, String> _swaps = {}; // their versions: "orange wire" → "blue wire" (use_instead, or the check)

  // the step check (code/validator): after a build step, a photo of the board
  final Map<String, dynamic> _where = {}; // the learner's places so far: lesson place -> theirs ("15t" -> "16t")
  bool _stepPending = false; // the browser: a step check waits for the learner's photo
  bool _checkingStep = false;
  int _checksOpened = 0; // step checks the camera has opened for in this lesson
  // the live camera lines the board up by itself: a frame about once a second to the server's free check; when the
  // board is ready twice running, that frame is the photo
  bool _stepArduino = false; // the step wires to the Arduino: one photo with the board and the Arduino
  bool _stepSide = false; // the step puts an LED in: a second photo, low from the side, shows the leg under its body
  Shot? _topShot; // that step's photo from above, waiting for the side photo
  Future<(String, Map<String, dynamic>)>? _early; // the parts check of photo 1, started as soon as it was taken
  Shot? _earlyFor;
  Future<Map<String, dynamic>?>? _closeEarly; // the resistor close-up, sent as soon as it was taken
  Shot? _closeFor;
  Future<String?>? _sideJob; // an LED step's check, started with the photo from above (the side one joins it)
  GuideKind? _guide; // the short guide to the photos, over the camera while Pip explains (skippable)
  bool _gatherGuideShown = false;
  bool get _hasResistor => s.parts.any((p) => '${p.type ?? ''} ${p.what}'.toLowerCase().contains('resistor'));
  List<Shot> _topExtras = [];
  DateTime _sideSince = DateTime(0);
  String? _hint;
  bool _ready = false;
  // the frames taken while lining up where the board was found (with how sharp each was): when the photo takes itself
  // the sharpest others go with it, so the check can read the best one and needs no retake for a blurry frame
  final List<(Shot, num)> _burst = [];
  Map<String, List<double>>? _outline; // where the outlines are drawn (fractions of the screen = of the frame sent)
  List<Shot> _burstExtras = [];
  int _okRun = 0;
  int _softRun = 0; // frames where all is fine but no (blue) Arduino was seen: after a few, take it anyway
  bool _framing = false;
  Timer? _frameTimer;
  final Set<int> _passed = {}; // build steps whose check passed: the next step waits for it
  Map<String, dynamic>? _stepResult; // the last step check, shown on its step
  int? _stepResultFor;
  DateTime _lastPhotoAt = DateTime.fromMillisecondsSinceEpoch(0); // the last photo of the parts the learner took
  Map<String, dynamic>? _lastLook;
  DateTime _lastLookAt = DateTime.fromMillisecondsSinceEpoch(0);

  // the camera, inside the session so Pip can take the photo
  CameraController? _cam;
  String? _camError;
  bool _flash = false;
  bool _torch = false; // the phone's light, on while lining up (dark rooms: the board's holes and the header show)
  String? _torchNote;

  LessonSummary get s => widget.summary;
  bool get _lego => s.isLego;
  bool get _is3d => _lego && !s.isBooklet;

  @override
  String get lessonId => s.id;

  @override
  bool get busy => _working != null;

  @override
  bool get finished => _stage == Stage.done;

  late final _life = AppLifecycleListener(onResume: () => pip.wake());

  @override
  void initState() {
    super.initState();
    // quiet until the step's check has come back; the first two checks of a lesson let Pip say how to take the photo
    // while the camera is open (the learner: once or twice, not every time)
    // 31 Dec: no longer quiet while a check runs (Pip makes small talk, told not to judge); quiet while the camera
    // is open after the first two checks
    pip.holdWhile = () => _stepPending && _checksOpened > 2;
    _life; // wake Pip when the page or app comes back to the front
    pip.addListener(_onPip);
    _load();
  }

  void _onPip() {
    if (mounted) setState(() {});
  }

  // "I'm done" opens the camera for the step check straight away (Pip did not always call check_step itself)
  int? _heardDoneFor; // the step "done" already opened the camera for

  void _heard(String line) {
    final b = _b;
    if (b == null || !mounted || _stage != Stage.build || _stepPending || _checkingStep) return;
    final n = _i + 1;
    final st = b.steps[_i];
    if (!_checkable(st) || _passed.contains(n) || _heardDoneFor == n) return;
    if (!saysDone(line)) return;
    _heardDoneFor = n;
    setState(() => _stepPending = true);
    _openCamera();  // Pip heard them too and answers by itself: no extra message (it made Pip say it all twice)
  }

  /// Another step is on the screen: Pip stops talking about the old one and is told the new one, with its words.
  void _toldStep(String how, int n) {
    final st = _b?.steps[n - 1];
    final what = st == null ? '' : ' It says (their columns and parts): "${st.title}${st.text.isNotEmpty ? ': ${_theirWay(st.text)}' : ''}".';
    pip.moveOn('($how: the screen now shows ${_lego ? 'card' : 'step'} $n.$what Talk only about this one now; '
        'forget what you were saying about the other step.)');
  }

  @override
  void dispose() {
    _frameTimer?.cancel();
    _advance?.cancel();
    _talkTimer?.cancel();
    _life.dispose();
    pip.removeListener(_onPip);
    pip.dispose();
    _cam?.dispose();
    _confetti.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final b = await _api.lesson(s.id);
      if (!mounted) return;
      setState(() => _b = b);
      // everything for the lesson now, so no step waits: the booklet pictures (and the 3D model, when it is shown)
      for (final p in b.pictures) {
        precacheImage(NetworkImage(_api.link(p)), context).catchError((_) {});
      }
      if (widget.resumeStep > 0 && b.steps.isNotEmpty) _showStep(widget.resumeStep);
      if (widget.startPip) _startPip();
    } catch (e) {
      if (mounted) setState(() => _loadError = e is ApiError ? e.message : '$e');
    }
  }

  /// Start Pip, once the microphone is allowed: on the web the browser only shows its Allow prompt when the page
  /// asks inside a tap, and Pip starts a moment after the lesson opens; so ask first, from a sheet's button
  /// (31 Dec: "Pip could not start", the phone never asked).
  void _startPip() => _startPipChecked();

  Future<void> _startPipChecked() async {
    if (kIsWeb) {
      final st = await sound.micState();
      if (st != 'granted') {
        if (mounted) _micSheet(denied: st == 'denied');
        return;
      }
    }
    await pip.start();
    if (!pip.on && pip.lines.isNotEmpty && pip.lines.last.text.contains('microphone') && mounted) _micSheet();
  }

  void _micSheet({bool denied = false}) {
    var blocked = denied;
    var asking = false;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Orb(state: PipState.listening, size: 72),
              const SizedBox(height: 18),
              const Text('Pip needs your microphone', textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(
                blocked
                    ? 'The microphone is turned off for this page. On an iPhone: tap aA in the address bar, then '
                        'Website Settings, then Microphone: Allow. On Android: tap the lock by the address, then '
                        'Permissions, then Microphone: Allow. Then tap Try again.'
                    : 'So Pip can hear you and talk you through the lesson. Your voice only goes to Pip while a lesson is open.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, height: 1.4, color: Pq.muted),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: Bouncy(
                  onTap: asking
                      ? null
                      : () async {
                          Pip.primeSound(); // in the tap: the sound may start too
                          set(() => asking = true);
                          final r = await sound.askMic(); // the browser's own Allow prompt
                          if (r == 'granted') {
                            if (ctx.mounted) Navigator.pop(ctx);
                            await pip.start();
                            return;
                          }
                          set(() {
                            asking = false;
                            blocked = true;
                          });
                        },
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: Pq.blue, borderRadius: BorderRadius.circular(16)),
                    child: asking
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                        : Text(blocked ? 'Try again' : 'Allow microphone',
                            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Not now', style: TextStyle(fontSize: 16, color: Pq.muted)),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- what Pip is told
  @override
  String situation() {
    final who = Pip.name.isEmpty ? 'with a new learner' : 'with ${Pip.name}';
    final where = _stage == Stage.build && _b != null ? ', ${_lego ? 'card' : 'step'} ${_i + 1}' : '';
    return '(Session $who. The screen shows: ${_stageName[_stage]}$where. They give photos with the phone camera.)';
  }

  void _tell(String text) => pip.tell(text);

  // ---------------------------------------------------------------- the tools (Pip, or a tap)
  @override
  Future<Map<String, dynamic>> runTool(String name, Map<String, dynamic> args) async {
    switch (name) {
      case 'remember_name':
        Pip.name = '${args['name'] ?? ''}'.trim().split(RegExp(r'\s+')).take(3).join(' ');
        await Pip.saveMe();
        setState(() {});
        return {'remembered': Pip.name};
      case 'remember_level':
        Pip.level = const ['beginner', 'some', 'advanced'].contains(args['level']) ? '${args['level']}' : 'beginner';
        await Pip.saveMe();
        setState(() {});
        return {'remembered': Pip.level};
      case 'show_parts_list':
        _go(Stage.parts);
        return {'shown': true, 'parts': [for (final p in s.parts) '${p.count}x ${p.what}']};
      case 'open_camera':
        await _openCamera();
        if (kIsWeb) return {'camera': 'ready', 'tell_them': 'look at the animation, then tap Take photo (their phone camera opens full screen)'};
        return _cam != null ? {'mode': 'camera', 'camera': 'open'} : {'camera': 'not available', 'tell_them': 'they can pick photos from the gallery'};
      case 'take_photo':
        if (_stage != Stage.camera) await _openCamera();
        if (kIsWeb && _photos.isNotEmpty && DateTime.now().difference(_lastPhotoAt).inSeconds < 90) {
          return {'photos': _photos.length, 'note': 'they have already taken ${_photos.length} photo(s): do not ask for more; check when they say they are done or tap Check'};
        }
        if (kIsWeb) return {'photos': _photos.length, 'waiting': 'In the browser they take the photo themselves: ask them to tap Take photo (their phone camera opens). The result comes to you as soon as they have.'};
        final p = await _snap();
        if (p == null) return {'error': 'the camera is not ready yet; try again in a second'};
        setState(() => _photos.add(p));
        return {'photos': _photos.length};
      case 'check_parts':
        return _checkParts();
      case 'take_closeup':
        final key = '${args['key'] ?? ''}';
        final done = _closeupDone.remove(key);
        if (done != null) return done;
        final asks = _asks;
        final q = asks.where((a) => a.key == key).firstOrNull ?? asks.firstOrNull;
        if (q == null) return {'error': 'no open question with that key', 'open_questions': [for (final a in asks) a.key]};
        _pending = q;
        if (_stage != Stage.camera) await _openCamera();
        if (kIsWeb) return {'waiting': 'In the browser they take the photo themselves: ask them to tap Take photo (their phone camera opens). The result comes to you as soon as they have.'};
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final p = await _snap();
        if (p == null) return {'error': 'the camera is not ready; try again'};
        return _closeupWith(q.key, p);
      case 'take_closeup_all':
        if (_closeupAllDone != null) {
          final r = _closeupAllDone!;
          _closeupAllDone = null;
          return r;
        }
        if (_asks.isEmpty) return {'error': 'no open questions'};
        _pending = Ask(key: '*', kind: 'closeup', message: 'All ${_asks.length} together: hold them up close in one photo');
        if (_stage != Stage.camera) await _openCamera();
        if (kIsWeb) return {'waiting': 'In the browser they take the photo themselves: ask them to tap Take photo (their phone camera opens). The result comes to you as soon as they have.'};
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final p = await _snap();
        if (p == null) return {'error': 'the camera is not ready; try again'};
        return _closeupWith('*', p);
      case 'skip_question':
        try {
          final st = await _api.flow('dismiss', {'upload': _upload, 'key': args['key']});
          _show(st);
          _go(Stage.result);
          return _told(st);
        } catch (e) {
          return {'error': '$e'};
        }
      case 'use_column':
        final a = int.tryParse('${args['lesson']}'), b = int.tryParse('${args['theirs']}');
        if (a == null || b == null) return {'error': 'give two column numbers'};
        setState(() => a == b ? _cols.remove('$a') : _cols['$a'] = '$b');
        return {'columns': _cols, 'note': 'the step cards now show their columns'};
      case 'use_instead':
        final a = '${args['lesson'] ?? ''}'.trim(), b = '${args['theirs'] ?? ''}'.trim();
        if (a.isEmpty || b.isEmpty) return {'error': 'say what the lesson uses and what they use'};
        setState(() => a.toLowerCase() == b.toLowerCase() ? _swaps.remove(a.toLowerCase()) : _swaps[a.toLowerCase()] = b);
        return {'their_versions': _swaps, 'note': 'the step cards now show theirs; call it their way from now on'};
      case 'look':
        final back = _stage;
        if (kIsWeb && _lastLook != null && DateTime.now().difference(_lastLookAt).inSeconds < 60) {
          final r = _lastLook!;
          _lastLook = null;
          return r;
        }
        if (kIsWeb) {
          _lookBack = back;
          setState(() => _lookQuestion = '${args['question'] ?? 'What is this?'}');
          if (_stage != Stage.camera) await _openCamera();
          return {'waiting': 'In the browser they take the photo themselves: ask them to tap Take photo (their phone camera opens). The result comes to you as soon as they have.'};
        }
        if (_stage != Stage.camera) await _openCamera();
        await Future<void>.delayed(const Duration(milliseconds: 600));
        final p = await _snap();
        if (p == null) return {'error': 'the camera is not ready; try again'};
        setState(() => _working = 'Having a look…');
        try {
          return await _api.look(s.id, p, '${args['question'] ?? 'What is this?'}');
        } catch (e) {
          return {'error': e is ApiError ? e.message : '$e'};
        } finally {
          if (mounted) {
            setState(() => _working = null);
            if (back != Stage.camera) _go(back == Stage.result && _last == null ? Stage.build : back);
          }
        }
      case 'check_step':
        if (_stepPending && _stage == Stage.camera) {  // already open (they said "done", or tapped): just wait
          return {'waiting': 'NO RESULT YET. The camera is already open for this step: ${_photoTip()}and wait for the '
              'result. Do not read the step again.'};
        }
        final cur = _b?.steps[_i];
        if (cur == null || _stage != Stage.build || !_checkable(cur)) {
          return {'note': 'show the build step first (show_step); a step that puts nothing on the board has nothing to check'};
        }
        if (_checkingStep) {
          return {'status': 'checking the photo they just took: the result comes to you in a few seconds; do not ask for another photo'};
        }
        setState(() => _stepPending = true);
        await _openCamera();
        return {
          'waiting': 'NO PHOTO YET, so there is no result: ${_photoTip()}and wait: the result comes to you as soon as '
              'it is taken.'
        };
      case 'tell_places':
        final places = <String, dynamic>{
          for (final x in (args['places'] as List? ?? const []).cast<Map>())
            '${x['key']}': {for (final f in const ['column', 'half', 'pin', 'rail']) if (x[f] != null) f: x[f]}
        };
        if (places.isEmpty) return {'error': 'give the leg keys and where they are'};
        return _tellPlaces(places);
      case 'start_building':
        return {'step': _showStep(1), 'steps': _b?.steps.length ?? 0};
      case 'show_step':
        final want = int.tryParse('${args['n']}') ?? 1;
        if (_stage == Stage.camera && _stepPending && want == _i + 1) {  // its check is under way: stay on the camera
          return {'screen_shows_step': want, 'note': 'the camera is open for this step\'s check: wait for the result; do not read the step again'};
        }
        final stop = _uncheckedBefore(want);
        if (stop != null) {
          _showStep(stop);
          return {'screen_shows_step': stop, 'note': 'step $stop has not been checked yet: it must be checked (check_step) before going on'};
        }
        final shown = _showStep(want);
        final sst = _b?.steps[shown - 1];
        return {
          'screen_shows_step': shown,
          if (sst != null && sst.text.isNotEmpty) 'step_their_way': _theirWay(sst.text),
          if (_colsAll.isNotEmpty)
            'note': 'step_their_way has THEIR columns and parts: say those numbers exactly; never work out a column '
                'yourself and never call use_column for a column the check or this text already gives'
        };
      case 'explain_part':
        // the part explainer opens over whatever is on screen; Pip gets the facts and explains simply
        final name = '${args['name'] ?? ''}'.trim();
        if (name.isEmpty) return {'error': 'say which part'};
        Map<String, dynamic>? facts;
        try {
          final r = await _api.lookup(s.id, 'part_info', {'name': name});
          final found = (r is Map ? r['found'] : null) as List?;
          if (found != null && found.isNotEmpty) facts = Map<String, dynamic>.from(found.first as Map);
        } catch (_) {}
        _openPart(name, facts);
        return {'screen': 'the part explainer is open: a 3D $name they can turn, its pieces labelled',
          'facts': facts ?? 'no card for it in this lesson: explain from what you know',
          'now': 'explain simply in two or three sentences: what it is for, how to use it, anything special'};
      case 'lesson_info' || 'step_info' || 'part_info':
        try {
          final r = await _api.lookup(s.id, name, args);
          return r is Map<String, dynamic> ? r : {'result': r};
        } catch (e) {
          return {'error': '$e'};
        }
      case 'finish_lesson':
        _finish();
        return {'finished': true};
    }
    return {'error': 'unknown tool $name'};
  }

  /// A check result for Pip: the facts, and the learner's versions the check found (their wire colours).
  Map<String, dynamic> _told(Map<String, dynamic> st) {
    final wires = [for (final p in s.parts) if ((p.type ?? '').contains('wire')) ...p.values];
    final leds = [for (final p in s.parts) if (RegExp(r'\bled\b').hasMatch((p.type ?? '').toLowerCase())) ...p.values];
    final found = {...wireSwaps(wires, st), ...ledSwaps(leds, st)};
    final added = {for (final e in found.entries) if (!_swaps.containsKey(e.key)) e.key: e.value};
    if (added.isNotEmpty) setState(() => _swaps.addAll(added));
    return {
      ...summary(st),
      if (_swaps.isNotEmpty) 'their_versions': _swaps,
      if (added.isNotEmpty)
        'note': 'Theirs are other colours: the step cards now say ${added.values.join(' and ')}. '
            'Tell them any colour works, and call each part their way from now on.',
    };
  }

  List<Ask> get _asks => [for (final a in (_last?['asks'] as List? ?? const [])) Ask.fromJson(a as Map<String, dynamic>)];

  void _go(Stage st) {
    if (_stage == st) return;
    if (_stage == Stage.camera && st != Stage.camera) _stopCamera();
    setState(() => _stage = st);
  }

  void _show(Map<String, dynamic> st) {
    final r = CheckResult.fromJson(st);
    setState(() {
      _last = st;
      _working = null;
      // what the check found gets its tick on the list (what it did not find stays for the learner)
      if (_lego && _gcard > 0 && _b != null) {
        _got.putIfAbsent(_gcard, () => {}).addAll(foundPieces(r, _b!.steps[_gcard - 1].parts, lego: true));
      } else if (!_lego) {
        _partsGot.addAll(foundPieces(r, s.parts, lego: false));
      }
    });
    if (r.allFound && r.asks.isEmpty) {
      HapticFeedback.heavyImpact();
      _confetti.play();
    }
  }

  /// The parts photo from above, checked as soon as it is taken (while the learner takes the resistor close-up):
  /// the check is mostly the model looking at the photo, about 14 s (2 Dec), so most of it is done by the time they
  /// tap Check. The close-up then answers the check's question about the resistor, as a close-up always does.
  void _startEarly() {
    // photo 2, the resistor close-up: sent as soon as photo 1's check is back (usually already, by the time it is
    // taken), with that check's question, exactly as a close-up always is; nothing waits for the tap on Check
    final early = _early;
    if (!_lego && _photos.length == 2 && _hasResistor && early != null && identical(_photos.first, _earlyFor)) {
      final close = _photos[1];
      _closeFor = close;
      _closeEarly = early.then((r) async {
        final (up, st) = r;
        return up.isEmpty ? null : await _closeupFor(up, st, close);
      }).catchError((_) => null);
      return;
    }
    if (_lego || _photos.length != 1) return;
    final first = _photos.first;
    _earlyFor = first;
    _early = () async {
      final up = await _api.upload(s.id, [first]);
      final st = await _api.flow('first', {'upload': up, 'lesson': s.id, if (_hasResistor) 'closeup_coming': true});
      return (up, st);
    }();
    _early!.catchError((_) => ('', <String, dynamic>{})); // used later, or not at all: never an unhandled error
  }

  /// The early check, when the photos are still the ones it started with (the first, and maybe the close-up).
  Future<Map<String, dynamic>?> _earlyResult() async {
    final early = _early;
    if (early == null || _photos.isEmpty || !identical(_photos.first, _earlyFor) || _photos.length > 2) return null;
    try {
      final (up, st) = await early;
      if (up.isEmpty) return null;
      _upload = up;
      if (_photos.length == 1) return st;
      final close = _photos[1];
      final sent = identical(close, _closeFor) ? await _closeEarly : null; // sent already, when it was taken
      _closeEarly = null;
      return sent ?? await _closeupFor(up, st, close);
    } catch (_) {
      return null; // checked again with every photo, as before
    }
  }

  /// The resistor close-up answering the parts check's question about it (its bands); the check as it was when it
  /// has no such question.
  Future<Map<String, dynamic>> _closeupFor(String up, Map<String, dynamic> st, Shot close) async {
    final asks = [for (final a in (st['asks'] as List? ?? const [])) a as Map];
    final q = asks.where((a) => '${a['key']}'.contains('resistor')).firstOrNull ?? (asks.length == 1 ? asks.first : null);
    if (q == null) return st;
    return _api.flow('closeup', {'upload': up, 'photo': Api.dataUrl(close.bytes), 'crop': ?close.cropOrNull, 'key': q['key']});
  }

  Future<Map<String, dynamic>> _checkParts() async {
    final card = _lego ? _gcard : null;
    if (_lego && (card == 0 || _b == null || !_b!.steps[card! - 1].isGather)) return {'error': 'show a gather card first (show_step)'};
    if (_photos.isEmpty) return {'error': 'no photos yet: take one first'};
    setState(() {
      _working = _lego ? 'Looking at your pieces…' : 'Looking at your parts…';
      _last = null;
    });
    _smallTalk(_lego ? 'The photo of their pieces' : 'The photo of their parts', () => _working != null);
    _go(Stage.result);
    final early = await _earlyResult();
    _early = null;
    if (early != null) {
      _show(early);
      return _told(early);
    }
    try {
      _upload = await _api.upload(s.id, _photos);
      final st = await _api.flow('first', {'upload': _upload, 'lesson': s.id, 'card': ?card});
      _show(st);
      return _told(st);
    } catch (e) {
      setState(() => _working = null);
      return {'error': e is ApiError ? e.message : '$e'};
    }
  }

  Future<Map<String, dynamic>> _closeupWith(String key, Shot photo) async {
    setState(() {
      _pending = null;
      _working = 'Looking at your close-up…';
    });
    _go(Stage.result);
    try {
      final st = await _api.flow(key == '*' ? 'closeup_all' : 'closeup',
          {'upload': _upload, 'photo': Api.dataUrl(photo.bytes), 'crop': ?photo.cropOrNull, if (key != '*') 'key': key});
      _show(st);
      return _told(st);
    } catch (e) {
      setState(() => _working = null);
      return {'error': e is ApiError ? e.message : '$e'};
    }
  }

  int _showStep(int n) {
    final b = _b;
    if (b == null || b.steps.isEmpty) return 0;
    n = n.clamp(1, b.steps.length);
    final st = b.steps[n - 1];
    final find = _lego && st.isGather;
    if (find && _gcard != n) {
      _gcard = n;
      _photos.clear();
      _upload = null;
      _last = null;
      _pending = null;
    }
    _go(Stage.build);
    setState(() => _i = n - 1);
    Progress.setLast(s.id, n, b.steps.length); // Home's Continue card
    if (_is3d) {
      // a build step: its own step in the viewer, played; a gather card: the model so far, still
      final next = b.steps.skip(n - 1).where((x) => !x.isGather).firstOrNull;
      final k = next?.ownNumber ?? 1;
      final first = find && !b.steps.take(n - 1).any((x) => !x.isGather);
      _viewer.send(first
          ? {'step': 9999, 'play': false, 'whole': true}
          : find
              ? {'step': k > 1 ? k - 1 : 1, 'play': false}
              : {'step': st.ownNumber ?? 1, 'play': true});
    }
    return n;
  }

  void _finish() {
    final b = _b;
    if (b != null) {
      for (var k = 1; k <= b.steps.length; k++) {
        _done.add(k);
      }
    }
    _go(Stage.done);
    Progress.markFinished(s.id);
    HapticFeedback.heavyImpact();
    _confetti.play();
  }

  // ---------------------------------------------------------------- the camera
  Future<void> _openCamera() async {
    // the first photos of the parts: a short guide to them (all from above, then the resistor close up)
    if (!_stepPending && !_lego && _pending == null && _lookQuestion == null && _photos.isEmpty && !_gatherGuideShown) {
      _gatherGuideShown = true;
      setState(() => _guide = GuideKind.gather);
    }
    _go(Stage.camera);
    if (_stepPending) _startFraming();
    // the browser: the phone's own camera app, opened by a tap; but the live camera for a step check, to show the
    // outline the board should fill
    if (_cam != null || (kIsWeb && !_stepPending)) return;
    setState(() => _camError = null);
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw CameraException('none', 'No camera on this device');
      final back = pickBackCamera(cams);
      final c = CameraController(back, ResolutionPreset.max, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
      await c.initialize();
      try {
        await c.setFocusMode(FocusMode.auto);
      } catch (_) {}
      if (!mounted || _stage != Stage.camera) {
        await c.dispose();
        return;
      }
      setState(() {
        _cam = c;
        _camError = null;
      });
    } catch (e) {
      if (mounted) setState(() => _camError = e is CameraException ? (e.description ?? e.code) : '$e');
    }
  }

  void _startFraming() {
    _checksOpened++;
    _frameTimer?.cancel();
    _sideJob = null; // a fresh photo from above: an earlier started check is not used
    _okRun = 0;
    _softRun = 0;
    _ready = false;
    _hint = 'Line the board up with the outline';
    _burst.clear();
    _burstExtras = [];
    _topShot = null;
    _topExtras = [];
    _api.validateShots(s.id, _i + 1).then((x) {
      if (mounted) {
        setState(() {
          _stepArduino = x.contains('arduino');
          _stepSide = x.contains('side');
        });
      }
    }).catchError((_) {});
    _frameTimer = Timer.periodic(const Duration(milliseconds: 800), (_) => _frameTick());
  }

  Future<void> _frameTick() async {
    final c = _cam;
    if (_framing || c == null || !c.value.isInitialized || !_stepPending || _checkingStep || _stage != Stage.camera) return;
    _framing = true;
    try {
      final shot = Shot(await (await c.takePicture()).readAsBytes(), _visible.value);
      final side = _topShot != null; // the photo from above is taken: now the one from the side
      final r = side
          ? await _api.validateFrame(shot, side: true)
          : await _api.validateFrame(shot, arduino: _stepArduino, outline: _outline);
      if (!mounted || !_stepPending || _checkingStep) return;
      _softRun = !side && r['soft'] == true ? _softRun + 1 : 0;
      // the side photo: not in the first moments (the phone is still where the photo from above was taken)
      final ok = side
          ? r['ok'] == true && DateTime.now().difference(_sideSince).inMilliseconds > 1500
          : r['ok'] == true || _softRun >= 3;
      _okRun = ok ? _okRun + 1 : 0;
      if (!side && (r['measure'] as Map?)?['fill'] != null) {  // the board's holes were found in this frame
        _burst.add((shot, ((r['measure'] as Map?)?['sharp'] as num?) ?? 0));
        if (_burst.length > 4) _burst.removeAt(0);
      }
      setState(() {
        _ready = ok;
        _hint = _okRun >= 1 ? 'Got it!' : '${r['hint'] ?? ''}';
      });
      if (_okRun >= 1) {  // one clear frame is enough: the frames before it go along as spares
        if (!side) {
          _burstExtras = ([..._burst.where((b) => !identical(b.$1, shot))]..sort((a, b) => b.$2.compareTo(a.$2)))
              .take(2)
              .map((b) => b.$1)
              .toList();
        }
        HapticFeedback.mediumImpact();
        setState(() => _flash = true);
        Future.delayed(const Duration(milliseconds: 140), () {
          if (mounted) setState(() => _flash = false);
        });
        if (!side && _stepSide) {
          _okRun = 0; // keep framing: the side photo next
          _toSide(shot);
          return;
        }
        _frameTimer?.cancel();
        await _gotPhoto(shot);
      }
    } catch (_) {
      // a frame that could not be taken or checked: the next one tries again
    } finally {
      _framing = false;
    }
  }

  /// The phone's light on or off (the live camera only; the phone's own camera app has its own flash button).
  Future<void> _toggleTorch() async {
    final c = _cam;
    if (c == null || !c.value.isInitialized) return;
    final on = !_torch;
    try {
      await c.setFlashMode(on ? FlashMode.torch : FlashMode.off);
      setState(() {
        _torch = on;
        _torchNote = null;
      });
    } catch (_) {
      setState(() => _torchNote = kIsWeb
          ? "This browser can't turn the light on: tap Phone camera to use its flash"
          : "This camera has no light");
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted) setState(() => _torchNote = null);
      });
    }
  }

  void _stopCamera() {
    _torch = false;
    _torchNote = null;
    _frameTimer?.cancel();
    _frameTimer = null;
    _hint = null;
    _ready = false;
    _burst.clear();
    final c = _cam;
    _cam = null;
    c?.dispose();
    if (kIsWeb && c != null) pip.wake(); // the browser's camera can take the sound and the mic with it
  }

  Future<Shot?> _snap() async {
    final c = _cam;
    if (c == null || !c.value.isInitialized) return null;
    HapticFeedback.mediumImpact();
    setState(() => _flash = true);
    try {
      return Shot(await (await c.takePicture()).readAsBytes(), _visible.value);
    } catch (_) {
      return null;
    } finally {
      if (mounted) setState(() => _flash = false);
    }
  }

  /// The shutter, tapped: a close-up goes straight to the check; a photo of the parts joins the others.
  /// (_snap is the installed app's live camera; the browser takes photos with the phone's camera app.)
  Future<void> _shutter() async {
    final p = await _snap();
    if (p == null) return;
    await _gotPhoto(p);
  }

  /// A build step on an electronics lesson that puts something on the board: it can be checked from a photo.
  bool _checkable(LessonStep st) => !_lego && !st.isGather && st.kind != 'upload' && st.parts.isNotEmpty;

  /// An LED step: the photo from above is taken; now the one low from the side (its legs under the body).
  void _toSide(Shot top) {
    // the photo from above is checked now, while they take the one from the side (it joins the same check)
    _sideJob = _api
        .validateStepStart(s.id, _i + 1, [top, ..._burstExtras], _stepState())
        .then<String?>((j) => j)
        .catchError((_) => null);
    setState(() {
      _topShot = top;
      _topExtras = _burstExtras;
      _burstExtras = [];
      _burst.clear();
      _sideSince = DateTime.now();
      _ready = false;
      _hint = 'Now from the side: phone low at the near edge, aimed at the LED';
      _guide = GuideKind.ledSide; // how, while Pip explains (skippable)
    });
    _tell('(The photo from above is taken. An animation on the screen now shows the one more photo this LED step '
        'needs: low from the side, aimed at the LED, so its legs show. Say ONE short sentence, like "Now one from the '
        'side, like in the animation." Then be quiet: it takes itself.)');
  }

  /// The step check: the photo to the server, the verdict on the step card, their columns from now on.
  /// side: an LED step's photo low from the side (photo is then the one from above).
  Future<Map<String, dynamic>> _validateStep(Shot photo, {Shot? side}) async =>
      _runStepCheck(() async {
        final extras = side == null ? _burstExtras : _topExtras; // frames from lining up, when the photo took itself
        final job = side == null ? null : await _sideJob;
        _sideJob = null;
        _burstExtras = [];
        _topExtras = [];
        _topShot = null;
        _burst.clear();
        if (side != null && job != null) {  // the photo from above is being checked already: only the side one goes
          try {
            return await _api.validateSide(job, [side]);
          } catch (_) {
            // that check is gone (the server restarted): send both photos as before
          }
        }
        return _api.validateStep(s.id, _i + 1, [photo, ...extras], _stepState(), side: side == null ? null : [side]);
      });

  /// What Pip says while the camera is open for a step check: how to take the photo, the first two times in a lesson;
  /// after that nothing (the camera screen shows it).
  String _photoTip() => _checksOpened <= 2
      ? 'say once, in a few words, "Hold the phone over the board; it takes the photo itself", then nothing more, '
      : 'say nothing (they know how by now; the camera screen shows it), ';

  /// What the step check needs to know besides the photos: their places so far, their parts, which way up.
  Map<String, dynamic> _stepState() => {'where': _where, if (_swaps.isNotEmpty) 'theirs': _swaps, 'orient': ?_orient};

  /// What the learner says about the legs the photo could not show, judged like a photo.
  Future<Map<String, dynamic>> _tellPlaces(Map<String, dynamic> places) async {
    final last = _stepResultFor == _i + 1 ? _stepResult : null;
    final readings = ((last?['readings'] as Map?) ?? const {}).cast<String, dynamic>();
    final before = ((last?['before'] as Map?) ?? {'where': Map<String, dynamic>.of(_where)}).cast<String, dynamic>();
    return _runStepCheck(() => _api.validateTold(s.id, _i + 1, before, readings, places));
  }

  /// While a check runs (several seconds): light small talk, never a verdict before the result.
  /// Only when the wait is long: after 3 s still checking (31 Dec: small talk on a quick check was confusing).
  Timer? _talkTimer;
  void _smallTalk(String what, bool Function() stillChecking) {
    _talkTimer?.cancel();
    _talkTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || !stillChecking()) return;
      _tell('($what is still being checked; it takes a few more seconds. Meanwhile make light small talk in one or '
          'two short sentences: ask how their day is going, or share a quick fun fact about one of the parts. Do NOT '
          'say whether anything is right or wrong, and do not guess: the result comes to you.)');
    });
  }

  int? _announced; // the step Pip was already given with a passed check's result (so Next does not give it again)
  Timer? _advance; // moving on by itself after a passed check

  Future<Map<String, dynamic>> _runStepCheck(Future<Map<String, dynamic>> Function() call) async {
    final n = _i + 1;
    if (_checkingStep) return {'status': 'already checking this step'};
    _smallTalk('The photo of step $n', () => _checkingStep && _stepResultFor == n);
    final before = {'where': Map<String, dynamic>.of(_where)}; // the places before this step (for a told answer)
    setState(() {
      _stepPending = false;
      _checkingStep = true;
      _stepResult = null;
      _stepResultFor = n;
    });
    _go(Stage.build);
    try {
      final r = {...await call(), 'before': before};
      final where = ((r['state'] as Map?)?['where'] as Map?)?.cast<String, dynamic>() ?? {};
      final cols = (r['columns'] as Map?)?.cast<String, dynamic>() ?? {};
      final ok = const ['pass', 'harmless', 'moved'].contains(r['verdict']);
      if (ok && (_b?.steps.length ?? 0) > n) r['the_app_moves_on_to'] = n + 1; // the card says it is moving on
      final orient = (r['state'] as Map?)?['orient'];
      if (orient is Map) _orient = orient.cast<String, dynamic>();
      setState(() {
        if (ok) {  // only a step that passed changes the learner's places
          _where
            ..clear()
            ..addAll(where);
          for (final e in cols.entries) {
            _cols[e.key] = '${e.value}';
          }
          _passed.add(n);
          _done.add(n);
        }
        _stepResult = r;
      });
      ok ? HapticFeedback.mediumImpact() : HapticFeedback.heavyImpact();
      return {
        'verdict': r['verdict'],
        'say': r['say'],
        'legs': [
          for (final l in (r['legs'] as List? ?? const []).cast<Map>())
            {'key': l['key'], 'what': l['who'], 'status': l['status'], 'where': l['place'],
              if ('${l['words']}'.isNotEmpty) 'note': l['words']}
        ],
        if (cols.isNotEmpty && ok) 'their_columns': cols,
        ...?_moveOn(ok, n),
        if ((r['asks'] as List? ?? const []).isNotEmpty) 'tell_them': [for (final a in (r['asks'] as List).cast<Map>()) a['message']],
        if (r['verdict'] == 'unsure') 'next': 'ask them where those legs are, then call tell_places with the keys',
      };
    } catch (e) {
      setState(() => _stepResult = {'verdict': 'error', 'say': e is ApiError ? e.message : '$e'});
      return {'error': e is ApiError ? e.message : '$e'};
    } finally {
      if (mounted) setState(() => _checkingStep = false);
    }
  }

  /// After a passed check: the app moves to the next step by itself in a moment, and Pip gets that step with the
  /// result, once (31 Dec: it did not move on, and moving by hand made Pip give the step twice).
  Map<String, dynamic>? _moveOn(bool ok, int n) {
    final b = _b;
    if (!ok || b == null) return null;
    if (n >= b.steps.length) {
      return {'now': 'That was the last step and it is right: congratulate them warmly; they can tap Finish.'};
    }
    final next = b.steps[n];
    _announced = n + 1;
    _advance?.cancel();
    _advance = Timer(const Duration(milliseconds: 2500), () {
      if (mounted && _stage == Stage.build && _i == n - 1) _showStep(n + 1);
    });
    return {
      'the_app_moves_on_to': n + 1,
      'next_step_says': '${next.title}${next.text.isNotEmpty ? ': ${_theirWay(next.text)}' : ''}',
      'now': 'Say well done in a few words, then give step ${n + 1} once (the screen shows it in a moment). Do not '
          'repeat step $n.',
    };
  }

  /// The first build step that must still be checked before going past it (null: none before `n`).
  int? _uncheckedBefore(int n) {
    final b = _b;
    if (b == null) return null;
    for (var k = 1; k < n && k <= b.steps.length; k++) {
      if (_checkable(b.steps[k - 1]) && !_passed.contains(k)) return k;
    }
    return null;
  }

  Future<void> _gotPhoto(Shot p) async {
    if (_guide != null && !(_stepSide && _stepPending && _topShot == null)) setState(() => _guide = null);
    pip.wake(); // back from the phone's camera app: the browser paused Pip's sound, mic and connection
    if (_stepPending) {
      if (_stepSide && _topShot == null) {  // an LED step: this is the photo from above, the side one comes next
        _toSide(p);
        if (_frameTimer == null || !_frameTimer!.isActive) {
          _frameTimer = Timer.periodic(const Duration(milliseconds: 800), (_) => _frameTick());
        }
        return;
      }
      final top = _topShot;
      if (top != null) _frameTimer?.cancel();
      final r = top != null ? await _validateStep(top, side: p) : await _validateStep(p);
      pip.tell('(The step check of the photo they have just taken: ${jsonEncode(r)}. Tell them what it means.)', now: true);
      return;
    }
    final look = _lookQuestion;
    if (look != null) {
      setState(() {
        _lookQuestion = null;
        _working = 'Having a look…';
      });
      Map<String, dynamic> r;
      try {
        r = await _api.look(s.id, p, look);
      } catch (e) {
        r = {'error': e is ApiError ? e.message : '$e'};
      }
      if (!mounted) return;
      setState(() => _working = null);
      _lastLook = r;
      _lastLookAt = DateTime.now();
      _go(_lookBack == Stage.camera || (_lookBack == Stage.result && _last == null) ? Stage.build : _lookBack);
      _tell('(You asked to look: "$look". The photo shows: ${jsonEncode(r)}. Tell them, in your own words.)');
      return;
    }
    final q = _pending;
    if (q != null) {
      final r = await _closeupWith(q.key, p);
      if (q.key == '*') {
        _closeupAllDone = r;
      } else {
        _closeupDone[q.key] = r;
      }
      _tell('(The learner took the close-up${q.key == '*' ? ' of all of them' : ' for key ${q.key}'} themselves: '
          'here is the new result: ${_told(_last ?? {})}. Tell them what it means.)');
      return;
    }
    setState(() => _photos.add(p));
    _lastPhotoAt = DateTime.now();
    _startEarly();
    _tell(_photos.length == 1 && _hasResistor
        ? '(Photo 1 taken. The screen already asks for the resistor close up: say at most "Got it, now the resistor '
            'close up". Do not explain it again, do not check yet.)'
        : '(Photo ${_photos.length} taken. Say at most one or two words, or nothing. Do not check yet, do not ask for '
            'another photo: wait until they tap Check or say they are done.)');
  }

  /// The phone's own camera app: full screen, its autofocus, full quality.
  Future<void> _phoneCamera() async {
    final shot = await phoneCameraShot();
    if (shot != null) await _gotPhoto(shot);
  }

  Future<void> _gallery() async {
    final one = _pending != null || _lookQuestion != null;
    final shots = await galleryShots(one ? 1 : 3 - _photos.length);
    if (shots.isEmpty) return;
    if (one) return _gotPhoto(shots.first);
    setState(() => _photos.addAll(shots));
    _tell('(The learner picked ${shots.length} photo(s) from the gallery: ${_photos.length} so far.)');
  }

  /// Check, tapped: the app checks at once (3 Dec: asked through Pip, it answered taps by repeating itself), and
  /// Pip is given the result to tell them.
  bool _checkingParts = false;
  Future<void> _checkTapped() async {
    if (_checkingParts) return; // tapped again while checking
    _checkingParts = true;
    try {
      final r = await _checkParts();
      if (pip.on) pip.tell('(The learner tapped Check. The parts check: ${jsonEncode(r)}. Tell them what it means.)', now: true);
    } finally {
      _checkingParts = false;
    }
  }

  // ---------------------------------------------------------------- the screen
  @override
  Widget build(BuildContext context) {
    final c = Pq.forLesson(s);
    // the live camera fills the whole screen, like the phone's camera app (no title bar, no Pip bar: Pip still talks)
    final full = _stage == Stage.camera && !(kIsWeb && (!_stepPending || _camError != null));
    return PopScope(
      onPopInvokedWithResult: (_, _) => pip.stop(),
      child: Scaffold(
        backgroundColor: full ? Colors.black : null,
        appBar: full ? null : AppBar(
          centerTitle: _stage == Stage.build,
          title: _stage == Stage.build && _b != null
              ? Text('${_lego ? 'Card' : 'Step'} ${_i + 1} of ${_b!.steps.length}',
                  style: const TextStyle(fontSize: 15, color: Pq.muted, fontWeight: FontWeight.w500))
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                  Text(Pip.name.isEmpty ? Pq.kindLabel(s) : 'Hi, ${Pip.name}${Pip.level.isEmpty ? '' : ' · ${_levelName[Pip.level]}'}',
                      style: const TextStyle(fontSize: 12, color: Pq.muted, fontWeight: FontWeight.w500)),
                ]),
          actions: [_Menu(pip: pip, onLevel: _setLevel)],
        ),
        body: Stack(children: [
          Column(children: [
            if (_stage != Stage.camera && _stage != Stage.build) _Track(stage: _stage, lego: _lego, color: c),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (w, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(position: Tween(begin: const Offset(0.04, 0), end: Offset.zero).animate(a), child: w),
                ),
                // on a computer the lesson is a centred column (the live camera still fills the screen)
                child: KeyedSubtree(
                  key: ValueKey(_stage),
                  child: full
                      ? _body(c)
                      : Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: _body(c)),
                        ),
                ),
              ),
            ),
            if (!full && _stage != Stage.build)
              Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: PipBar(pip: pip, onStart: _startPip))),
          ]),
          Align(
            alignment: Alignment.topCenter,
            child: ConfettiWidget(
              confettiController: _confetti,
              blastDirectionality: BlastDirectionality.explosive,
              numberOfParticles: 30,
              gravity: 0.25,
              colors: const [Pq.electronics, Pq.lego, Pq.booklet, Pq.have, Pq.swap],
            ),
          ),
        ]),
      ),
    );
  }

  void _setLevel(String v) async {
    Pip.level = v;
    await Pip.saveMe();
    setState(() {});
    _tell(v.isEmpty ? '(The learner wants you to ask their level again.)'
        : '(The learner set their level to ${_levelName[v]}: change your pace to suit it from now on.)');
  }

  Widget _body(Color c) {
    if (_loadError != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(32), child: Text("Couldn't load the lesson.\n$_loadError", textAlign: TextAlign.center)));
    }
    if (_b == null) return const Center(child: CircularProgressIndicator());
    return switch (_stage) {
      Stage.hello => _hello(c),
      Stage.parts => _parts(c),
      Stage.camera => Stack(fit: StackFit.expand, children: [
          _camera(c),
          if (_guide != null)
            Positioned.fill(
              child: PhotoGuide(kind: _guide!, resistor: _hasResistor, onDone: () => setState(() => _guide = null)),
            ),
        ]),
      Stage.result => _result(c),
      Stage.build => _build(c),
      Stage.done => _doneView(c),
    };
  }

  Widget _hello(Color c) {
    final t = Theme.of(context).textTheme;
    final b = _b!;
    final pieces = _lego
        ? b.gatherCards.fold<int>(0, (a, g) => a + g.pieceCount)
        : s.parts.fold<int>(0, (a, p) => a + p.count);
    return ListView(padding: const EdgeInsets.all(20), children: [
      Center(child: Orb(state: pip.state, size: 110)).animate().scale(curve: Curves.elasticOut, duration: 900.ms),
      const SizedBox(height: 22),
      Text(Pip.name.isEmpty ? 'Meet Pip, your tutor' : 'Welcome back, ${Pip.name}!',
          textAlign: TextAlign.center, style: t.headlineMedium),
      const SizedBox(height: 8),
      Text(
        _lego
            ? 'Grab your set. Pip will tell you which pieces to find for each step, and how they go together.'
            : 'Pip will help you gather $pieces parts, check them with the camera, then build it with you step by step.',
        textAlign: TextAlign.center,
        style: t.bodyLarge?.copyWith(color: Pq.muted, height: 1.4),
      ),
      const SizedBox(height: 18),
      Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
        _Pill(icon: Icons.layers_rounded, text: '${b.steps.length} ${_lego ? 'cards' : 'steps'}', color: c),
        _Pill(icon: Icons.extension_rounded, text: '$pieces ${_lego ? 'pieces' : 'parts'}', color: c),
        if (b.pictures.isNotEmpty) _Pill(icon: Icons.image_rounded, text: '${b.pictures.length} booklet pictures', color: c),
        if (_is3d) _Pill(icon: Icons.view_in_ar_rounded, text: '3D model', color: c),
      ]),
      const SizedBox(height: 28),
      if (!pip.on)
        BigButton(label: 'Start with Pip', icon: Icons.graphic_eq_rounded, color: c, onTap: _startPip),
      const SizedBox(height: 10),
      Center(
        child: TextButton(
          onPressed: () => _lego ? runTool('start_building', {}) : runTool('show_parts_list', {}),
          child: const Text('Go on without talking'),
        ),
      ),
    ]);
  }

  Widget _parts(Color c) {
    final t = Theme.of(context).textTheme;
    return Stack(children: [
      ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 100), children: [
        Text('Put these on the table', style: t.headlineMedium),
        const SizedBox(height: 4),
        Text('${_partsGot.length} / ${s.parts.length} ticked', style: const TextStyle(color: Pq.muted)),
        const SizedBox(height: 12),
        for (var i = 0; i < s.parts.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PieceRow(
              piece: s.parts[i],
              got: _partsGot.contains(i),
              expanded: false,
              accent: c,
              onTick: () {
                HapticFeedback.lightImpact();
                setState(() => _partsGot.contains(i) ? _partsGot.remove(i) : _partsGot.add(i));
                if (_partsGot.length == s.parts.length) _tell('(The learner ticked every part: everything is on the table.)');
              },
            ),
          ).animate().fadeIn(delay: (40 * i).ms).slideY(begin: 0.15),
      ]),
      _bottom(BigButton(
        label: "Everything's on the table",
        icon: Icons.photo_camera_rounded,
        color: c,
        onTap: () {
          if (pip.on) {
            _tell('(The learner tapped: everything is on the table.)');
          } else {
            _openCamera();
          }
        },
      )),
    ]);
  }

  Widget _camera(Color c) {
    final q = _pending;
    final what = _stepPending
        ? _topShot != null
            ? 'Now low from the side, aimed at the LED, so its legs show: it takes the photo by itself'
                '${_hint == null || _hint!.startsWith('Now from the side') ? '' : '\n$_hint'}'
            : (_stepArduino
            ? 'The breadboard and the Arduino in the outlines: it takes the photo by itself'
            : 'Straight above, the breadboard in the outline: it takes the photo by itself')
        : _lookQuestion != null
        ? 'Hold it up so Pip can see it'
        : q != null
            ? 'Close-up: ${q.message}'
            : _lego
                ? 'Lay the pieces flat, a little apart'
                : _photos.isEmpty
                    ? 'Photo 1: all the parts, straight from above, a little apart'
                    : _photos.length == 1 && _hasResistor
                        ? 'Photo 2: the resistor close up, on white paper, filling the photo'
                        : 'Another photo, or tap Check';
    final thumbs = _photos.isNotEmpty && q == null && _lookQuestion == null && !_stepPending;
    final checkBtn = q == null && _lookQuestion == null && !_stepPending;
    return kIsWeb && (!_stepPending || _camError != null)
        ? _cameraBrowser(c, what, thumbs, checkBtn)
        : _cameraLive(c, what, thumbs, checkBtn);
  }

  /// A phone's browser: the phone's own camera app takes the photo (full screen, its focus, full quality).
  Widget _cameraBrowser(Color c, String what, bool thumbs, bool checkBtn) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: Column(children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: (_pending != null || _lookQuestion != null ? Pq.check : c).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(what, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          Expanded(
            child: thumbs
                ? GridView.count(
                    padding: const EdgeInsets.only(top: 14),
                    crossAxisCount: 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    children: [
                      for (var i = 0; i < _photos.length; i++)
                        Stack(fit: StackFit.expand, children: [
                          ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(_photos[i].bytes, fit: BoxFit.cover)),
                          Positioned(
                            right: 6,
                            top: 6,
                            child: GestureDetector(
                              onTap: () => setState(() => _photos.removeAt(i)),
                              child: const CircleAvatar(radius: 14, backgroundColor: Colors.white, child: Icon(Icons.close_rounded, size: 16, color: Pq.ink)),
                            ),
                          ),
                        ]).animate().scale(curve: Curves.easeOutBack, duration: 300.ms),
                    ],
                  )
                : _stepPending
                    ? const SingleChildScrollView(padding: EdgeInsets.only(top: 14), child: BoardGuide())
                    : Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.photo_camera_rounded, size: 72, color: c)
                          .animate(onPlay: (a) => a.repeat(reverse: true))
                          .scale(begin: const Offset(0.94, 0.94), end: const Offset(1.05, 1.05), duration: 1100.ms),
                      const SizedBox(height: 12),
                      const Text("Your phone's camera opens full screen.\nOne clear photo is enough.",
                          textAlign: TextAlign.center, style: TextStyle(color: Pq.muted, height: 1.4)),
                    ]),
                  ),
          ),
          const SizedBox(height: 12),
          // one clear photo is enough: once there is one, checking is the big button
          if (thumbs && checkBtn)
            BigButton(label: 'Check (${_photos.length})', icon: Icons.check_rounded, color: Pq.have, onTap: _checkTapped)
          else
            BigButton(label: 'Take photo', icon: Icons.photo_camera_rounded, color: c, onTap: _phoneCamera),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: SoftButton(label: 'From gallery', icon: Icons.photo_library_rounded, onTap: _gallery)),
            const SizedBox(width: 10),
            Expanded(
              child: thumbs && checkBtn
                  ? SoftButton(label: 'Add another', icon: Icons.add_a_photo_rounded, onTap: _photos.length >= 3 ? null : _phoneCamera)
                  : !checkBtn
                      ? SoftButton(
                          label: 'Cancel',
                          icon: Icons.close_rounded,
                          color: Pq.muted,
                          onTap: () {
                            setState(() {
                              _pending = null;
                              _lookQuestion = null;
                              _stepPending = false;
                            });
                            if (_b != null && _stage == Stage.camera) _go(Stage.build);
                          },
                        )
                      : const SizedBox.shrink(),
            ),
          ]),
        ]),
      );

  /// The installed app: the camera live and filling the screen; the photo is cropped to what was on it.
  Widget _cameraLive(Color c, String what, bool thumbs, bool checkBtn) {
    final cam = _cam;
    return Container(
      color: Colors.black,
      child: SafeArea(child: Stack(fit: StackFit.expand, children: [
        if (cam != null && cam.value.isInitialized)
          CameraFill(controller: cam, visible: _visible, overlay: _stepPending && _topShot == null ? BoardOutline(arduino: _stepArduino, hint: _hint, ready: _ready, onOutline: (o) => _outline = o) : null)
        else
          Center(
            child: _camError == null
                ? const CircularProgressIndicator(color: Colors.white)
                : Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text("The camera isn't available here: $_camError\nPick photos from the gallery instead.",
                        textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                  ),
          ),
        IgnorePointer(child: AnimatedOpacity(opacity: _flash ? 0.8 : 0, duration: 90.ms, child: const ColoredBox(color: Colors.white))),
        const Positioned(top: 0, left: 0, right: 0, height: 120, child: IgnorePointer(child: Shade(top: true))),
        const Positioned(bottom: 0, left: 0, right: 0, height: 220, child: IgnorePointer(child: Shade(top: false))),
        Positioned(
          top: 12,
          left: 16,
          right: 16,
          child: Text(what,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15, shadows: [Shadow(blurRadius: 8, color: Colors.black54)])),
        ),
        if (cam != null && cam.value.isInitialized)
          Positioned(
            top: kIsWeb && _stepPending ? 74 : 34,
            right: 8,
            child: Material(
              color: _torch ? const Color(0xFFFFD54F) : Colors.black45,
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: _torch ? 'Light off' : 'Light on',
                onPressed: _toggleTorch,
                icon: Icon(_torch ? Icons.flash_on_rounded : Icons.flash_off_rounded, color: _torch ? Colors.black : Colors.white),
              ),
            ),
          ),
        if (_torchNote != null)
          Positioned(
            top: kIsWeb && _stepPending ? 126 : 86,
            right: 12,
            left: 60,
            child: Text(_torchNote!,
                textAlign: TextAlign.right,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 8, color: Colors.black)])),
          ),
        if (kIsWeb && _stepPending)
          Positioned(
            top: 34,
            right: 4,
            child: TextButton.icon(
              onPressed: _phoneCamera,
              style: TextButton.styleFrom(foregroundColor: Colors.white70),
              icon: const Icon(Icons.photo_camera_outlined, size: 18),
              label: const Text('Phone camera'),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 12,
          child: Column(children: [
            if (thumbs)
              SizedBox(
                height: 56,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                  for (var i = 0; i < _photos.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: GestureDetector(
                        onTap: () => setState(() => _photos.removeAt(i)),
                        child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(_photos[i].bytes, width: 56, height: 56, fit: BoxFit.cover)),
                      ),
                    ),
                ]),
              ),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _RoundBtn(icon: Icons.photo_library_rounded, label: 'Photos', onTap: _gallery),
              Bouncy(
                onTap: cam == null ? null : _shutter,
                scale: 0.88,
                child: Container(
                  width: 76,
                  height: 76,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 5)),
                  child: const DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white)),
                ),
              ),
              checkBtn
                  ? _RoundBtn(
                      icon: Icons.check_rounded,
                      label: _photos.isEmpty ? 'Check' : 'Check (${_photos.length})',
                      color: _photos.isEmpty ? null : Pq.have,
                      onTap: _photos.isEmpty ? null : _checkTapped,
                    )
                  : _RoundBtn(
                      icon: Icons.close_rounded,
                      label: 'Cancel',
                      onTap: () {
                        final step = _stepPending;
                        setState(() {
                          _pending = null;
                          _stepPending = false;
                        });
                        if (step && _b != null) _go(Stage.build); // back to the step (and the camera off)
                      }),
            ]),
          ]),
        ),
      ])),
    );
  }

  Widget _result(Color c) {
    if (_working != null || _last == null) {
      return _photos.isEmpty
          ? Center(child: Text(_working ?? 'No check yet.', style: Theme.of(context).textTheme.titleLarge))
          : ScanningView(photo: _photos.first.bytes, lego: _lego);
    }
    final r = CheckResult.fromJson(_last!);
    return Stack(children: [
      ResultsView(
        result: r,
        accent: c,
        busyAsk: null,
        bottom: 100,
        onCloseup: (a) {
          _pending = a;
          _openCamera();
          _tell('(The learner opened the camera for the close-up, key ${a.key}: call take_closeup when they say they are holding it up.)');
        },
        onCloseupAll: () {
          _pending = Ask(key: '*', kind: 'closeup', message: 'All ${r.asks.length} together: hold them up close in one photo');
          _openCamera();
          _tell('(The learner opened the camera for one close-up of all the parts asked about: call take_closeup_all when they say they are ready.)');
        },
        onDismiss: (a) {
          if (pip.on) {
            _tell('(The learner tapped "I don\'t have it" for key ${a.key}: call skip_question.)');
          } else {
            runTool('skip_question', {'key': a.key});
          }
        },
      ),
      _bottom(Row(children: [
        Expanded(
          child: BigButton(
            label: _lego ? 'Back to building' : 'Start building',
            icon: Icons.construction_rounded,
            color: r.allFound ? Pq.have : c,
            onTap: () {
              if (_lego) {
                final n = _showStep(_gcard + 1);
                _tell('(The learner tapped Back to building: the screen shows card $n. Teach it.)');
              } else {
                // the app moves on at once; Pip is told the new step (taps through Pip were answered by repeating)
                runTool('start_building', {}).then((r) {
                  if (pip.on) _toldStep('The learner tapped Start building', '${r['step']}' == '0' ? 1 : (r['step'] as int? ?? 1));
                });
              }
            },
          ),
        ),
        const SizedBox(width: 10),
        _RoundBtn(
          icon: Icons.refresh_rounded,
          label: '',
          dark: false,
          onTap: () {
            setState(() {
              _photos.clear();
              _pending = null;
            });
            _tell('(The learner wants to give new photos.)');
            _openCamera();
          },
        ),
      ])),
    ]);
  }

  Widget _build(Color c) {
    final b = _b!;
    final st = b.steps[_i];
    final n = _i + 1;
    final find = _lego && st.isGather;
    final got = _got.putIfAbsent(n, () => {});
    final t = Theme.of(context).textTheme;
    final first = find && !b.steps.take(_i).any((x) => !x.isGather);
    return Stack(children: [
      ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 140), children: [
        _Dots(steps: b.steps, at: _i, done: _done, lego: _lego, color: c, onTap: (k) {
          final stop = _uncheckedBefore(k);
          if (stop != null) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Step $stop needs its check first.')));
            k = stop;
          }
          _showStep(k);
          _toldStep('The learner opened it on the screen', k);
        }),
        const SizedBox(height: 10),
        if (_is3d)
          _ThreeD(lessonId: s.id, controller: _viewer, tag: find ? (first ? "What you'll build" : 'Built so far') : null),
        if (st.picture != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GestureDetector(
              onTap: () => _zoom(_api.link(st.picture!)),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: ColoredBox(
                  color: Pq.card,
                  child: Image.network(_api.link(st.picture!), fit: BoxFit.contain, height: 300, width: double.infinity),
                ),
              ),
            ),
          ),
        Text(st.title, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3)),
        const SizedBox(height: 8),
        _ColText(text: st.text, cols: _colsAll, swaps: _swaps, style: t.bodyLarge?.copyWith(height: 1.45, color: Pq.muted, fontSize: 17)),
        if ((st.goal ?? '').isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: c.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.flag_rounded, color: c, size: 20),
              const SizedBox(width: 8),
              Expanded(child: _ColText(text: st.goal!, cols: _colsAll, swaps: _swaps, style: const TextStyle(fontWeight: FontWeight.w600))),
            ]),
          ),
        ],
        if (_swaps.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(children: [
            const Icon(Icons.swap_horiz_rounded, color: Pq.swap, size: 20),
            const SizedBox(width: 6),
            Expanded(
              child: Text('Yours: ${_swaps.entries.map((e) => '${e.key} → ${e.value}').join(', ')}',
                  style: const TextStyle(color: Pq.swap, fontWeight: FontWeight.w700)),
            ),
            TextButton(
              onPressed: () {
                setState(_swaps.clear);
                _tell("(The learner switched the screen back to the lesson's own colours and parts.)");
              },
              child: const Text("Use the lesson's"),
            ),
          ]),
        ],
        if (_cols.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Text('Your columns: ${_cols.entries.map((e) => '${e.key} → ${e.value}').join(', ')}',
                  style: const TextStyle(color: Pq.swap, fontWeight: FontWeight.w700)),
            ),
            TextButton(
              onPressed: () {
                setState(_cols.clear);
                _tell("(The learner switched the screen back to the lesson's own columns.)");
              },
              child: const Text("Use the lesson's"),
            ),
          ]),
        ],
        if (st.parts.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(find ? 'Find these' : 'You need', style: t.titleMedium),
          const SizedBox(height: 8),
          if (find)
            for (var i = 0; i < st.parts.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: PieceRow(
                  piece: st.parts[i],
                  got: got.contains(i),
                  expanded: false,
                  accent: c,
                  onTick: () {
                    HapticFeedback.lightImpact();
                    setState(() => got.contains(i) ? got.remove(i) : got.add(i));
                    if (got.length == st.parts.length) _tell('(The learner ticked every piece on card $n: they have them all.)');
                  },
                ),
              )
          else
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final p in st.parts)
                // tap a part: the explainer opens and Pip explains it
                ActionChip(
                  avatar: p.colour == null ? const Icon(Icons.view_in_ar_rounded, size: 16, color: Pq.blue)
                      : CircleAvatar(backgroundColor: Pq.brick(p.colour)),
                  label: Text('${p.count > 1 ? '${p.count}× ' : ''}${p.what}'),
                  backgroundColor: Pq.card,
                  onPressed: () {
                    _openPart(p.what);
                    _tell('(The learner opened the part explainer for "${p.what}": a 3D model they can turn is on the '
                        'screen. Explain simply in two or three sentences what it is for, how to use it and anything special.)');
                  },
                ),
            ]),
        ],
        if (find)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: SoftButton(
              label: 'Check my pieces',
              icon: Icons.photo_camera_rounded,
              color: c,
              onTap: () {
                _tell('(The learner tapped Check my pieces on card $_gcard: ask them to lay the pieces out flat, open the camera, and check them.)');
                _openCamera();
              },
            ),
          ),
        if (_checkable(st)) ...[
          const SizedBox(height: 14),
          _StepCheck(
            result: _stepResultFor == n ? _stepResult : null,
            busy: _checkingStep && _stepResultFor == n,
            color: c,
            onTell: (places) async {
              final r = await _tellPlaces(places);
              _tell('(The learner typed where the legs are for step $n: ${jsonEncode(r)}. Tell them what it means.)');
            },
            onCheck: () {
              setState(() => _stepPending = true);
              _openCamera();
              _tell('(The learner tapped Check my step on step $n: they take a NEW photo of the board now. NO RESULT YET: do not say whether it is right; the result comes to you.)');
            },
          ),
        ],
        if (st.code != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFF1C1B19), borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Text('The sketch', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                const Spacer(),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: st.code!));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied: paste it into the Arduino IDE.')));
                    _tell('(The learner copied the sketch.)');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copy'),
                ),
              ]),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Text(st.code!, style: const TextStyle(color: Color(0xFFE8E6DF), fontFamily: 'monospace', fontSize: 12.5)),
              ),
            ]),
          ),
        ],
      ]),
      // Pip could not start or lost its connection: its message by the orb (its bar, which said it, is hidden here)
      if (!pip.on && pip.lines.isNotEmpty && pip.lines.last.who == 'sys')
        Positioned(
          right: 16,
          left: 70,
          bottom: 112,
          child: Align(
            alignment: Alignment.bottomRight,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 300),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: const Color(0xFFFFF1F0), borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFFFC9C4))),
              child: Text('${pip.lines.last.text}\nTap Pip to try again.',
                  style: const TextStyle(fontSize: 14, height: 1.35, color: Color(0xFF9A1C12))),
            ),
          ),
        )
      // the browser paused Pip's sound (no tap yet): say so by the orb (its bar, which said it, is hidden here)
      else if (pip.on && pip.soundBlocked)
        Positioned(
          right: 16,
          bottom: 112,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: Pq.ink, borderRadius: BorderRadius.circular(16)),
            child: const Text('Tap me to hear Pip', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
          ).animate(onPlay: (a) => a.repeat(reverse: true)).fade(begin: 0.75, end: 1, duration: 800.ms),
        )
      // Pip's words over the step while Pip speaks (its bar is hidden on a build step)
      else if (pip.state == PipState.speaking && _pipSaid() != null)
        Positioned(
          right: 16,
          left: 70,
          bottom: 112,
          child: Align(
            alignment: Alignment.bottomRight,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 280),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(18), topRight: Radius.circular(18), bottomLeft: Radius.circular(18), bottomRight: Radius.circular(6)),
                border: Border.all(color: const Color(0xFFE3EBFA)),
                boxShadow: [BoxShadow(color: const Color(0xFF003CA0).withValues(alpha: 0.15), blurRadius: 20, offset: const Offset(0, 6))],
              ),
              child: Text(_pipSaid()!, maxLines: 4, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, height: 1.35, color: Pq.ink)),
            ).animate().fadeIn(duration: 180.ms).slideY(begin: 0.15),
          ),
        ),
      Positioned(
        left: 12,
        right: 12,
        bottom: 14,
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 84,
            child: Row(children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: st.hints.isNotEmpty
                      ? TextButton(onPressed: () => _hints(st), child: const Text('Hint', style: TextStyle(fontSize: 16, color: Pq.muted)))
                      : n > 1
                          ? TextButton(
                              onPressed: () {
                                _showStep(n - 1);
                                _toldStep('The learner tapped Back', n - 1);
                              },
                              child: const Text('Back', style: TextStyle(fontSize: 16, color: Pq.muted)))
                          : const SizedBox.shrink(),
                ),
              ),
              if (_checkable(st) && !_passed.contains(n))
                _Shutter(
                  busy: _checkingStep,
                  onTap: () {
                    // the check comes first: it cannot be skipped
                    setState(() => _stepPending = true);
                    _openCamera();
                    _tell('(The learner tapped the camera button on step $n, which has not been checked yet: they are taking a NEW photo '
                        'of the board now. NO RESULT YET: do not say whether it is right; the result comes to you.)');
                  },
                )
              else
                Bouncy(
                  onTap: () {
                    _done.add(n);
                    if (n >= b.steps.length) {
                      runTool('finish_lesson', {});
                      _tell('(The learner tapped Finish: the lesson is complete.)');
                      return;
                    }
                    _advance?.cancel();
                    _showStep(n + 1);
                    if (_announced != n + 1) _toldStep('The learner tapped Next: ${_lego ? 'card' : 'step'} $n is done', n + 1);
                    _announced = null;
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 16),
                    decoration: BoxDecoration(color: Pq.ink, borderRadius: BorderRadius.circular(30)),
                    child: Text(n == b.steps.length ? 'Finish' : find ? 'Got them' : 'Next',
                        style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
                ),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Bouncy(
                      onTap: () => !pip.on
                          ? _startPip()
                          : pip.soundBlocked
                              ? pip.wake() // the browser paused the sound: this tap turns it back on
                              : pip.state == PipState.speaking ? pip.hush() : _pipControls(),
                      child: Orb(state: pip.state, size: 52),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    ]);
  }

  bool _partOpen = false;

  /// The part explainer over whatever is on screen (Pip's explain_part, or a tapped part).
  void _openPart(String name, [Map<String, dynamic>? facts]) {
    if (!mounted || _partOpen) return;
    _partOpen = true;
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => PartScreen(name: name, lesson: s.id, pip: pip, info: facts)))
        .whenComplete(() => _partOpen = false);
  }

  /// What Pip is saying now (its last line), for the bubble on a build step.
  String? _pipSaid() {
    final l = pip.lines.where((x) => x.who == 'tutor').lastOrNull;
    final t = l?.text.trim() ?? '';
    return t.isEmpty ? null : t;
  }

  void _hints(LessonStep st) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Hints', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              for (final h in st.hints)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _ColText(text: h, cols: _colsAll, swaps: _swaps, style: const TextStyle(fontSize: 16, height: 1.4)),
                ),
            ]),
          ),
        ),
      );

  void _pipControls() => showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (_) => PipBar(pip: pip, onStart: _startPip),
      );

  Widget _doneView(Color c) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('🏆', style: TextStyle(fontSize: 84)).animate().scale(curve: Curves.elasticOut, duration: 1200.ms),
            const SizedBox(height: 12),
            Text(Pip.name.isEmpty ? 'Lesson complete!' : 'Well done, ${Pip.name}!', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 6),
            Text('You finished ${s.name}.', style: const TextStyle(color: Pq.muted)),
            const SizedBox(height: 24),
            BigButton(label: 'Choose another lesson', icon: Icons.apps_rounded, color: c, onTap: () => Navigator.of(context).pop()),
          ]),
        ),
      );

  Widget _bottom(Widget child) => Positioned(left: 16, right: 16, bottom: 12, child: child);

  void _zoom(String url) => showDialog<void>(
        context: context,
        builder: (_) => Dialog.fullscreen(
          backgroundColor: Colors.white,
          child: Stack(children: [
            InteractiveViewer(maxScale: 5, child: Center(child: Image.network(url))),
            Positioned(top: 8, right: 8, child: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context))),
          ]),
        ),
      );
}

// ---------------------------------------------------------------- small pieces

/// The step text with the learner's versions in place of the lesson's (columns, wire colours, stand-ins), marked.
class _ColText extends StatelessWidget {
  const _ColText({required this.text, required this.cols, required this.swaps, this.style});

  final String text;
  final Map<String, String> cols;
  final Map<String, String> swaps;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final edits = theirEdits(text, cols, swaps);
    if (edits.isEmpty) return Text(text, style: style);
    final spans = <InlineSpan>[];
    var at = 0;
    for (final e in edits) {
      spans.add(TextSpan(text: text.substring(at, e.start)));
      spans.add(TextSpan(
          text: e.text,
          style: const TextStyle(backgroundColor: Color(0x337D5BD6), color: Pq.swap, fontWeight: FontWeight.w800)));
      at = e.end;
    }
    spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(TextSpan(style: style, children: spans));
  }
}

class _ThreeD extends StatefulWidget {
  const _ThreeD({required this.lessonId, required this.controller, this.tag});

  final String lessonId;
  final ViewerController controller;
  final String? tag;

  @override
  State<_ThreeD> createState() => _ThreeDState();
}

class _ThreeDState extends State<_ThreeD> {
  bool _big = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          height: _big ? 440 : 260,
          margin: const EdgeInsets.only(bottom: 12),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
          child: Stack(children: [
            Positioned.fill(child: Viewer3D(lessonId: widget.lessonId, controller: widget.controller)),
            if (!widget.controller.ready)
              Positioned.fill(
                child: ColoredBox(
                  color: Colors.white,
                  child: Center(
                    child: Text(widget.controller.error ?? 'Building the 3D model…',
                        textAlign: TextAlign.center, style: const TextStyle(color: Pq.muted)),
                  ),
                ),
              ),
            if (widget.tag != null)
              Positioned(
                left: 10,
                top: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: Pq.lego, borderRadius: BorderRadius.circular(20)),
                  child: Text(widget.tag!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                ),
              ),
            Positioned(
              right: 6,
              top: 6,
              child: IconButton.filledTonal(
                tooltip: _big ? 'Smaller' : 'Bigger',
                icon: Icon(_big ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded, size: 18),
                onPressed: () => setState(() => _big = !_big),
              ),
            ),
          ]),
        ),
      );
}

class _Dots extends StatelessWidget {
  const _Dots({required this.steps, required this.at, required this.done, required this.lego, required this.color, required this.onTap});

  final List<LessonStep> steps;
  final int at;
  final Set<int> done;
  final bool lego;
  final Color color;
  final void Function(int) onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 22,
        child: Row(children: [
          for (var i = 0; i < steps.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onTap(i + 1),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: steps.length > 30 ? 0.5 : 3, vertical: 9),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    decoration: BoxDecoration(
                      color: i <= at || done.contains(i + 1) ? Pq.blue : const Color(0xFFD1D1D6),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}

class _Track extends StatelessWidget {
  const _Track({required this.stage, required this.lego, required this.color});

  final Stage stage;
  final bool lego;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final order = lego ? [Stage.hello, Stage.build] : [Stage.hello, Stage.parts, Stage.camera, Stage.result, Stage.build];
    final j = stage == Stage.done ? order.length : order.indexOf(stage);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(children: [
        for (var i = 0; i < order.length; i++) ...[
          Expanded(
            child: Column(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                height: 5,
                decoration: BoxDecoration(
                  color: i < j ? Pq.have : i == j ? color : color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 4),
              Text(_stageName[order[i]]!,
                  style: TextStyle(fontSize: 11, fontWeight: i == j ? FontWeight.w800 : FontWeight.w500, color: i == j ? color : Pq.muted)),
            ]),
          ),
          if (i < order.length - 1) const SizedBox(width: 6),
        ],
      ]),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
        ]),
      );
}

class _RoundBtn extends StatelessWidget {
  const _RoundBtn({required this.icon, required this.label, this.onTap, this.color, this.dark = true});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  final bool dark;

  @override
  Widget build(BuildContext context) => Bouncy(
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color ?? (dark ? Colors.white24 : Theme.of(context).cardTheme.color),
              boxShadow: dark ? null : [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10)],
            ),
            child: Icon(icon, color: dark || color != null ? Colors.white : null),
          ),
          if (label.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ]),
      );
}

/// Voice and level settings.
class _Menu extends StatelessWidget {
  const _Menu({required this.pip, required this.onLevel});

  final Pip pip;
  final void Function(String) onLevel;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        icon: const Icon(Icons.tune_rounded),
        onSelected: (v) async {
          if (v.startsWith('level:')) return onLevel(v.substring(6));
          if (v == 'live' || v == 'free') {
            await pip.stop();
            pip.mode = v == 'live' ? PipMode.live : PipMode.free;
          }
          if (v == 'speakers') {
            await pip.stop();
            pip.speakers = !pip.speakers;
          }
          pip.refresh();
        },
        itemBuilder: (_) => [
          const PopupMenuItem(enabled: false, child: Text('Voice', style: TextStyle(fontWeight: FontWeight.w800))),
          CheckedPopupMenuItem(value: 'live', checked: pip.mode == PipMode.live, child: const Text('Pip, live (best, ≤ €4 a lesson)')),
          CheckedPopupMenuItem(value: 'free', checked: pip.mode == PipMode.free, child: const Text('Free voice (slower)')),
          CheckedPopupMenuItem(value: 'speakers', checked: !pip.speakers, child: const Text("I'm wearing headphones")),
          const PopupMenuDivider(),
          const PopupMenuItem(enabled: false, child: Text('My level', style: TextStyle(fontWeight: FontWeight.w800))),
          for (final l in const ['beginner', 'some', 'advanced'])
            CheckedPopupMenuItem(value: 'level:$l', checked: Pip.level == l, child: Text(_levelName[l]!)),
          CheckedPopupMenuItem(value: 'level:', checked: Pip.level.isEmpty, child: const Text('Let Pip ask')),
        ],
      );
}


/// The step check on a build step: the button, then what the photo of the board showed.
class _StepCheck extends StatelessWidget {
  const _StepCheck({required this.result, required this.busy, required this.color, required this.onCheck, required this.onTell});

  final Map<String, dynamic>? result;
  final bool busy;
  final Color color;
  final VoidCallback onCheck;
  final Future<void> Function(Map<String, dynamic> places) onTell; // where the learner says the unseen legs are

  /// "Move X 1 hole right": from where a part is and where it should be ("22t", "23t"). On the board's picture the
  /// top half's numbers grow to the right and the bottom half's to the left.
  static String? _move(Map l) {
    final a = RegExp(r'^(-?\d+)([tb])$').firstMatch('${l['at'] ?? ''}');
    final w = RegExp(r'^(-?\d+)([tb])$').firstMatch('${l['want'] ?? ''}');
    if (a == null || w == null || a.group(2) != w.group(2)) return null;
    final d = int.parse(w.group(1)!) - int.parse(a.group(1)!);
    if (d == 0) return null;
    final right = (d > 0) == (a.group(2) == 't');
    final who = '${l['who']}'.replaceFirst(RegExp(r'^the ', caseSensitive: false), 'the ');
    return 'Move $who ${d.abs()} hole${d.abs() > 1 ? 's' : ''} ${right ? 'right' : 'left'}';
  }

  @override
  Widget build(BuildContext context) {
    if (busy) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Pq.card, borderRadius: BorderRadius.circular(18)),
        child: const Row(children: [
          SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Pq.blue)),
          SizedBox(width: 12),
          Text('Checking your board…', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
        ]),
      ).animate(onPlay: (a) => a.repeat(reverse: true)).fade(begin: 0.7, end: 1, duration: 700.ms);
    }
    final r = result;
    if (r == null) return const SizedBox.shrink(); // the shutter in the bottom bar checks the step
    final v = '${r['verdict']}';
    final (tone, caption) = switch (v) {
      'pass' => (Pq.blueDeep, r['the_app_moves_on_to'] != null ? 'Looks right · moving on…' : 'Looks right'),
      'harmless' => (Pq.blueDeep, 'All good'),
      'moved' => (Pq.blueDeep, 'All connected, in your own columns'),
      'unsure' => (Pq.fixDeep, "I couldn't see everything"),
      'retake' => (Pq.fixDeep, 'Take it again'),
      'wrong' => (Pq.fixDeep, 'Almost there'),
      _ => (Pq.muted, "The check didn't work"),
    };
    final legs = (r['legs'] as List? ?? const []).cast<Map>().toList();
    final fix = r['fix_picture'] is Map ? r['fix_picture'] as Map : null;
    final firstWrong = legs.where((l) => l['status'] == 'wrong').firstOrNull;
    final headline = firstWrong == null ? null : (_move(firstWrong) ?? 'Fix ${'${firstWrong['who']}'.replaceFirst('the ', 'the ')}');
    Widget row(Map l) {
      final st = '${l['status']}';
      final want = RegExp(r'^(-?\d+)').firstMatch('${l['want'] ?? ''}')?.group(1);
      final (dot, label) = switch (st) {
        'ok' => (Pq.blue, 'Right'),
        'moved' => (Pq.blue, 'Fine'),
        'wrong' => (Pq.fix, want != null ? 'Move to $want' : 'Fix it'),
        _ => (Pq.faint, 'Not sure'),
      };
      final who = '${l['who']}'.replaceFirst('the ', 'The ');
      final sub = st == 'ok' || st == 'moved' ? (l['place'] ?? '') : (l['words'] ?? '');
      return Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: Pq.card, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Icon(Icons.circle, size: 12, color: dot),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(who, style: const TextStyle(fontSize: 16)),
              if ('$sub'.isNotEmpty)
                Text('$sub', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Pq.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: st == 'wrong' ? Pq.fixDeep : st == 'ok' || st == 'moved' ? Pq.blueDeep : Pq.muted)),
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(caption.toUpperCase(), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.6, color: tone)),
      if (headline != null) ...[
        const SizedBox(height: 6),
        Text(headline, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3)),
      ],
      if (fix != null) ...[
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Image.memory(base64Decode('${fix['jpeg']}'), width: double.infinity, fit: BoxFit.cover, gaplessPlayback: true),
        ),
      ],
      if (v == 'error' || v == 'retake') Padding(padding: const EdgeInsets.only(top: 6), child: Text('${r['say']}')),
      for (final l in legs) row(l),
      if (v == 'pass' || v == 'harmless' || v == 'moved' || v == 'wrong')
        // the photo reading can be a column off: the learner, who sees the board, can put it right
        _TellWhere(legs: legs, onTell: onTell, title: 'Is that where they are? Put right any I misread', startOpen: false),
      if (v != 'pass' && v != 'harmless' && v != 'moved') ...[
        const SizedBox(height: 10),
        if (v == 'unsure') _TellWhere(legs: legs.where((l) => l['status'] == 'unsure').toList(), onTell: onTell),
        SizedBox(
          width: double.infinity,
          child: Bouncy(
            onTap: onCheck,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Pq.ink, borderRadius: BorderRadius.circular(16)),
              child: Text(v == 'unsure' ? 'Take another photo' : v == 'retake' ? 'Take it again' : 'Check again',
                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ],
    ]).animate().fadeIn().slideY(begin: 0.06);
  }
}

/// The legs the photo could not show: the learner types where they are (column and half, or the Arduino pin).
class _TellWhere extends StatefulWidget {
  const _TellWhere({required this.legs, required this.onTell, this.title = "I couldn't see these. Where are they?", this.startOpen = true});

  final List<Map> legs;
  final String title;
  final bool startOpen;
  final Future<void> Function(Map<String, dynamic> places) onTell;

  @override
  State<_TellWhere> createState() => _TellWhereState();
}

class _TellWhereState extends State<_TellWhere> {
  final Map<String, TextEditingController> _text = {};
  final Map<String, String> _half = {};
  bool _busy = false;
  late bool _open = widget.startOpen;

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !_open
      ? Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _open = true),
            icon: const Icon(Icons.edit_location_alt_rounded, size: 18),
            label: const Text('Not right? Tell me where they are'),
          ),
        )
      : Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          for (final l in widget.legs) _row(l),
          const SizedBox(height: 4),
          SoftButton(
            label: _busy ? 'Checking…' : 'That\'s where they are',
            icon: Icons.check_rounded,
            color: Pq.have,
            onTap: _busy
                ? null
                : () async {
                    final places = <String, dynamic>{};
                    for (final l in widget.legs) {
                      final k = '${l['key']}', t = _text[k]?.text.trim() ?? '';
                      if (t.isEmpty) continue;
                      places[k] = l['kind'] == 'pin'
                          ? {'pin': t}
                          : l['kind'] == 'rail'
                              ? {'rail': t}
                              : {'column': int.tryParse(t), 'half': _half[k] ?? 'top'};
                    }
                    if (places.isEmpty) return;
                    setState(() => _busy = true);
                    await widget.onTell(places);
                    if (mounted) setState(() => _busy = false);
                  },
          ),
        ]),
      );

  Widget _row(Map l) {
    final k = '${l['key']}';
    final read = RegExp(r'column (\d+) \((top|bottom)').firstMatch('${l['place'] ?? ''}');
    final c = _text.putIfAbsent(k, () => TextEditingController(text: l['status'] == 'unsure' ? '' : read?.group(1) ?? ''));
    if (read != null) _half.putIfAbsent(k, () => read.group(2)!);
    final kind = '${l['kind']}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Expanded(child: Text('${l['who']}'.replaceFirst('the ', 'The '), style: const TextStyle(height: 1.2))),
        const SizedBox(width: 8),
        SizedBox(
          width: kind == 'strip' ? 64 : 90,
          child: TextField(
            controller: c,
            keyboardType: kind == 'strip' ? TextInputType.number : TextInputType.text,
            decoration: InputDecoration(
              isDense: true,
              hintText: kind == 'pin' ? 'pin' : kind == 'rail' ? 'top -' : 'col',
              filled: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
            ),
          ),
        ),
        if (kind == 'strip') ...[
          const SizedBox(width: 6),
          ToggleButtons(
            isSelected: [(_half[k] ?? 'top') == 'top', _half[k] == 'bottom'],
            onPressed: (i) => setState(() => _half[k] = i == 0 ? 'top' : 'bottom'),
            borderRadius: BorderRadius.circular(10),
            constraints: const BoxConstraints(minHeight: 34, minWidth: 52),
            children: const [Text('top'), Text('bottom')],
          ),
        ],
      ]),
    );
  }
}


/// The round camera button of a build step (the phone's camera app): checks the step from a new photo.
class _Shutter extends StatelessWidget {
  const _Shutter({required this.onTap, this.busy = false});

  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Check this step with a photo',
        child: Bouncy(
          onTap: busy ? null : onTap,
          child: Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Pq.ink, width: 4)),
            alignment: Alignment.center,
            child: Container(
              width: 62,
              height: 62,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Pq.ink),
              child: busy
                  ? const Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : const Icon(Icons.photo_camera_rounded, color: Colors.white, size: 26),
            ),
          ),
        ),
      );
}
