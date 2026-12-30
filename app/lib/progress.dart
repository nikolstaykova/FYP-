// What the learner has done, kept on the phone: finished gather cards and ticked pieces.
import 'package:shared_preferences/shared_preferences.dart';

class Progress {
  static SharedPreferences? _p;
  static Future<SharedPreferences> get _prefs async => _p ??= await SharedPreferences.getInstance();

  static Future<Set<int>> doneCards(String lesson) async =>
      ((await _prefs).getStringList('done:$lesson') ?? const []).map(int.parse).toSet();

  static Future<void> markDone(String lesson, int card) async {
    final s = await doneCards(lesson)..add(card);
    await (await _prefs).setStringList('done:$lesson', [for (final c in s) '$c']);
  }

  static Future<Set<int>> ticked(String lesson, int card) async =>
      ((await _prefs).getStringList('got:$lesson:$card') ?? const []).map(int.parse).toSet();

  static Future<void> setTicked(String lesson, int card, Set<int> got) async =>
      (await _prefs).setStringList('got:$lesson:$card', [for (final g in got) '$g']);

  /// The lesson in progress, for Home's Continue card: {lesson, step, steps}.
  static Future<void> setLast(String lesson, int step, int steps) async {
    final p = await _prefs;
    await p.setString('last:lesson', lesson);
    await p.setInt('last:step', step);
    await p.setInt('last:steps', steps);
    await p.setInt('step:$lesson', step);
    await p.setInt('steps:$lesson', steps);
  }

  static Future<(String, int, int)?> last() async {
    final p = await _prefs;
    final l = p.getString('last:lesson');
    if (l == null || (p.getStringList('finished') ?? const []).contains(l)) return null;
    return (l, p.getInt('last:step') ?? 1, p.getInt('last:steps') ?? 0);
  }

  /// Where each lesson is: (step, steps), or null if not started; and the finished lessons.
  static Future<Map<String, (int, int)>> steps() async {
    final p = await _prefs;
    return {
      for (final k in p.getKeys().where((k) => k.startsWith('step:')))
        k.substring(5): (p.getInt(k) ?? 1, p.getInt('steps:${k.substring(5)}') ?? 0),
    };
  }

  static Future<Set<String>> finished() async => ((await _prefs).getStringList('finished') ?? const []).toSet();

  static Future<void> markFinished(String lesson) async {
    final p = await _prefs;
    await p.setStringList('finished', {...(p.getStringList('finished') ?? const []), lesson}.toList());
  }
}
