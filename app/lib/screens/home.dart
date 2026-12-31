import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/bouncy.dart';
import 'connect.dart';
import '../pip/pip.dart';
import '../progress.dart';
import 'profile.dart';
import '../session/session.dart';

/// Home (30 Dec 2026 redesign): a big title, the lesson in progress to continue, then every lesson as a tile,
/// grouped. A tile opens the lesson straight away (one path through a lesson, Pip built in).
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<List<LessonSummary>> _lessons = Api.instance.lessons();
  late Future<_Where> _where = _Where.load();

  Future<void> _refresh() async {
    final f = Api.instance.lessons(fresh: true);
    setState(() {
      _lessons = f;
      _where = _Where.load();
    });
    await f.catchError((_) => <LessonSummary>[]);
  }

  Future<void> _open(LessonSummary l, {int step = 0}) async {
    Pip.primeSound(); // in the tap: the browser lets Pip's voice play once the lesson opens
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionScreen(summary: l, resumeStep: step)));
    if (mounted) setState(() => _where = _Where.load()); // back home: where they are now
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final now = DateTime.now();
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
      'November', 'December'];
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(slivers: [
          // on a computer the page is a centred column, not stretched across the screen
          SliverToBoxAdapter(child: SizedBox(height: MediaQuery.sizeOf(context).width > 700 ? 24 : 0)),
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(_side(context) + 4, 12, _side(context) - 8, 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${days[now.weekday - 1]}, ${now.day} ${months[now.month - 1]}',
                          style: t.bodyMedium?.copyWith(color: Pq.faint, fontWeight: FontWeight.w500)),
                      const SizedBox(height: 2),
                      Text('Lessons', style: t.displaySmall?.copyWith(fontSize: 34)),
                    ]),
                  ),
                  // the profile: completed lessons, plan, Pip's voice, level (and the server)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, bottom: 4),
                    child: Bouncy(
                      onTap: () async {
                        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfileScreen()));
                        if (mounted) setState(() {});
                      },
                      child: Semantics(
                        button: true,
                        label: 'Profile',
                        child: CircleAvatar(
                          radius: 19,
                          backgroundColor: Pq.blue,
                          child: Text(Pip.name.isEmpty ? '?' : Pip.name.characters.first.toUpperCase(),
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 17)),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          FutureBuilder<List<LessonSummary>>(
            future: _lessons,
            builder: (context, snap) {
              if (snap.hasError) {
                return SliverFillRemaining(hasScrollBody: false, child: _Problem(error: '${snap.error}', retry: _refresh));
              }
              if (!snap.hasData) return const _Loading();
              final all = [for (final l in snap.data!) if (l.verified) l]; // only lessons a person built and checked
              return FutureBuilder<_Where>(
                future: _where,
                builder: (context, w) {
                  final where = w.data ?? _Where.empty;
                  final cont = where.last == null ? null : all.where((l) => l.id == where.last!.$1).firstOrNull;
                  final groups = <String, List<LessonSummary>>{
                    'Electronics': [for (final l in all) if (!l.isLego) l],
                    'LEGO': [for (final l in all) if (l.isLego) l],
                  };
                  return SliverPadding(
                    padding: EdgeInsets.fromLTRB(_side(context), 8, _side(context), 40),
                    sliver: SliverList.list(children: [
                      if (cont != null)
                        _ContinueCard(
                          lesson: cont,
                          step: where.last!.$2,
                          steps: where.last!.$3,
                          onTap: () => _open(cont, step: where.last!.$2),
                        ).animate().fadeIn(duration: 250.ms).slideY(begin: 0.06, curve: Curves.easeOutCubic),
                      for (final g in groups.entries)
                        if (g.value.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
                            child: Text(g.key.toUpperCase(),
                                style: t.labelMedium?.copyWith(color: Pq.faint, letterSpacing: 0.6, fontWeight: FontWeight.w500)),
                          ),
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            padding: EdgeInsets.zero,
                            // two tiles a row on a phone, more on a wider screen
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: ((MediaQuery.sizeOf(context).width - 2 * _side(context)) / 210).floor().clamp(2, 4),
                                mainAxisExtent: 118, crossAxisSpacing: 12, mainAxisSpacing: 12),
                            itemCount: g.value.length,
                            itemBuilder: (_, i) => _LessonTile(
                              lesson: g.value[i],
                              where: where,
                              onTap: () => _open(g.value[i]),
                            ).animate().fadeIn(delay: (30 * (i % 12)).ms, duration: 240.ms),
                          ),
                        ],
                    ]),
                  );
                },
              );
            },
          ),
        ]),
      ),
    );
  }
}

/// The side margin: 16 on a phone; on a wider screen enough to keep the page a centred column at most 880 wide.
double _side(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  return w <= 912 ? 16 : (w - 880) / 2;
}

/// Where the learner is: the lesson to continue, each lesson's step, the finished ones (kept on the phone).
class _Where {
  const _Where(this.last, this.steps, this.finished);

  final (String, int, int)? last;
  final Map<String, (int, int)> steps;
  final Set<String> finished;

  static const empty = _Where(null, {}, {});

  static Future<_Where> load() async => _Where(await Progress.last(), await Progress.steps(), await Progress.finished());
}

/// A plain picture for a lesson, from its name (electronics) or its kind (LEGO).
String lessonEmoji(LessonSummary l) {
  final n = l.name.toLowerCase();
  if (l.isLego) return '🧱';
  if (n.contains('segment') || n.contains('display')) return '🔢';
  if (n.contains('button') || n.contains('switch')) return '🔘';
  if (n.contains('servo') || n.contains('motor')) return '⚙️';
  if (n.contains('potentiometer') || n.contains('knob')) return '🎛️';
  if (n.contains('sound') || n.contains('buzzer') || n.contains('tone')) return '🔊';
  if (n.contains('led') || n.contains('blink') || n.contains('fade') || n.contains('light')) return '💡';
  return '🔌';
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.lesson, required this.step, required this.steps, required this.onTap});

  final LessonSummary lesson;
  final int step;
  final int steps;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final frac = steps > 0 ? ((step - 1) / steps).clamp(0.0, 1.0) : 0.0;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFE3EEFF), Color(0xFFF5F9FF)]),
        border: Border.all(color: const Color(0xFFCFE0FA)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('CONTINUE', style: t.labelMedium?.copyWith(color: Pq.blueDeep, letterSpacing: 0.6, fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        Text(lesson.name, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                  value: frac, minHeight: 6, color: Pq.blue, backgroundColor: const Color(0xFFDCE6F5)),
            ),
          ),
          const SizedBox(width: 12),
          Text(steps > 0 ? 'Step $step of $steps' : 'Step $step', style: t.bodyMedium?.copyWith(color: Pq.muted)),
        ]),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: Bouncy(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 15),
              decoration: BoxDecoration(color: Pq.ink, borderRadius: BorderRadius.circular(14)),
              alignment: Alignment.center,
              child: const Text('Continue',
                  style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ]),
    );
  }
}

class _LessonTile extends StatelessWidget {
  const _LessonTile({required this.lesson, required this.where, required this.onTap});

  final LessonSummary lesson;
  final _Where where;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final done = where.finished.contains(lesson.id);
    final at = where.steps[lesson.id];
    final (status, color) = done
        ? ('Done', Pq.blueDeep)
        : at != null
            ? (at.$2 > 0 ? 'Step ${at.$1} of ${at.$2}' : 'Step ${at.$1}', Pq.muted)
            : (lesson.isLego ? 'LEGO · ${lesson.id.replaceAll('-pdf', '')}' : '${lesson.parts.length} parts', Pq.muted);
    return Bouncy(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Pq.card, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(lessonEmoji(lesson), style: const TextStyle(fontSize: 24)),
          const Spacer(),
          Text(lesson.name, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.15)),
          const SizedBox(height: 4),
          Text(status, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: t.bodySmall?.copyWith(color: color, fontWeight: done ? FontWeight.w600 : FontWeight.w400)),
        ]),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: const EdgeInsets.all(16),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 260, mainAxisExtent: 142, crossAxisSpacing: 12, mainAxisSpacing: 12),
          itemCount: 8,
          itemBuilder: (_, i) => const Card(child: SizedBox.expand())
              .animate(onPlay: (c) => c.repeat(reverse: true))
              .fade(begin: 0.5, end: 1, duration: 700.ms, delay: (60 * i).ms),
        ),
      );
}

class _Problem extends StatelessWidget {
  const _Problem({required this.error, required this.retry});

  final String error;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.wifi_off_rounded, size: 56, color: Pq.muted),
          const SizedBox(height: 12),
          Text("Can't load the lessons", style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(error, textAlign: TextAlign.center, style: const TextStyle(color: Pq.muted)),
          const SizedBox(height: 20),
          Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
            SoftButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: retry),
            SoftButton(
              label: 'Change server',
              icon: Icons.settings_rounded,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectScreen())),
            ),
          ]),
        ]),
      );
}
