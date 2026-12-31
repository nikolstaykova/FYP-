// The learner's own versions of the lesson: their breadboard columns (use_column), their wire colours and stand-in
// parts (use_instead, or found by the check). The step text shows theirs, marked, and Pip calls things their way.

const wireColours = [
  'black', 'brown', 'red', 'orange', 'yellow', 'green', 'blue', 'purple', 'violet', 'grey', 'gray', 'white', 'pink',
];

/// From a check result: the lesson's wire colours the learner does not have → colours they do have.
/// lessonColours: the lesson's jumper-wire colours, e.g. [black, orange]. A colour they have stays; one they lack
/// takes the next colour they have that the lesson does not use ("orange wire" → "green wire"); when those run out,
/// it reuses one ("black wire" → "other green wire").
Map<String, String> wireSwaps(List<String> lessonColours, Map<String, dynamic> result) {
  final want = [for (final c in lessonColours) c.toLowerCase().trim()].where(wireColours.contains).toList();
  if (want.isEmpty) return {};
  final rows = (result['parts'] as List? ?? const []).cast<Map<String, dynamic>>();
  final row = rows.where((r) => '${r['type']}'.contains('jumper') || '${r['type']}'.contains('wire')).firstOrNull;
  if (row == null) return {};
  final seen = <String>[];
  for (final h in [...(row['have'] as List? ?? const []), ...(row['use_instead'] as List? ?? const [])].cast<Map>()) {
    for (final w in '${h['value'] ?? ''} ${h['object'] ?? ''}'.toLowerCase().split(RegExp('[^a-z]+'))) {
      final c = w == 'gray' ? 'grey' : w;
      if (wireColours.contains(c) && !seen.contains(c)) seen.add(c);
    }
  }
  // "various colours" with no colour named, or nothing seen: nothing to change
  if (seen.isEmpty) return {};
  final free = seen.where((c) => !want.contains(c)).toList();
  final out = <String, String>{};
  String? last;
  for (final c in want) {
    if (seen.contains(c)) continue;
    if (free.isNotEmpty) {
      last = free.removeAt(0);
      out['$c wire'] = '$last wire';
    } else if (last != null) {
      out['$c wire'] = 'other $last wire';
    } else {
      last = seen.first;
      out['$c wire'] = '$last wire';
    }
  }
  return out;
}

/// One change to the step text: replace [start, end) with [text].
class Edit {
  Edit(this.start, this.end, this.text);
  final int start;
  final int end;
  final String text;
}

/// The changes that turn the lesson's words into the learner's: columns, then "[colour] (jumper) wire(s)" and any
/// other phrase they use instead. Sorted, never overlapping.
List<Edit> theirEdits(String text, Map<String, String> cols, Map<String, String> swaps) {
  final edits = <Edit>[];
  if (cols.isNotEmpty) {
    final re = RegExp(r'\b(columns?)(\s+)(\d+(?:\s*(?:,|and|or|to)\s*\d+)*)', caseSensitive: false);
    for (final m in re.allMatches(text)) {
      final from = m.start + m[1]!.length + m[2]!.length;
      // which half: "... column 10 on the bottom half": the board's halves can be numbered differently (3 Dec: the
      // learner's bottom half counts the other way), so a column is looked up with its half when the step says it
      final rest = text.substring(m.end);
      final stop = rest.indexOf(RegExp(r'[.;]|\bcolumns?\b|\bthen\b', caseSensitive: false));
      final near = (stop < 0 ? rest : rest.substring(0, stop)).toLowerCase();
      final half = near.contains('top') ? 't' : near.contains('bottom') ? 'b' : '';
      // the columns named together ("columns 15 and 16": one part's legs) move together: the same shift for all, so
      // the legs stay as far apart as in the lesson (31 Dec: one leg was mapped and the other not, "26 and 15")
      final ds = RegExp(r'\d+').allMatches(m[3]!).toList();
      int? mineOf(String n) {
        final v = (half.isEmpty ? null : cols['$n$half']) ?? cols[n];
        return v == null ? null : int.tryParse(v.replaceAll(RegExp(r'[tb]$'), ''));
      }
      final mapped = [for (final d in ds) mineOf(d[0]!)];
      var anchor = mapped.indexWhere((v) => v != null);
      if (anchor < 0) {
        // none of these is mapped ("Put its short leg in column 15.", another sentence from its partner's 14): it
        // follows the nearest mapped column, keeping the lesson's distance (31 Dec: "26 and 15", 14 was 26)
        final n0 = int.parse(ds.first[0]!);
        (int, int)? best;
        for (final e in cols.entries) {
          final kh = RegExp(r'[tb]$').firstMatch(e.key)?[0] ?? '';
          if (half.isNotEmpty && kh.isNotEmpty && kh != half) continue;
          final k = int.tryParse(e.key.replaceAll(RegExp(r'[tb]$'), ''));
          final v = int.tryParse(e.value.replaceAll(RegExp(r'[tb]$'), ''));
          if (k == null || v == null) continue;
          if (best == null || (k - n0).abs() < (best.$1 - n0).abs()) best = (k, v);
        }
        if (best == null || (best.$1 - n0).abs() > 6) continue; // too far to tell
        final (k, v) = best;
        for (final d in ds) {
          final want = v + (int.parse(d[0]!) - k);
          if (want >= 0 && want <= 63) edits.add(Edit(from + d.start, from + d.end, '$want'));
        }
        continue;
      }
      final a0 = int.parse(ds[anchor][0]!), m0 = mapped[anchor]!;
      // which way their numbers run against the lesson's: from two mapped columns of this group if it has them,
      // else from the map as a whole (a board turned round counts the other way), else the same way
      var sign = 1;
      final other = [for (var i = 0; i < ds.length; i++) if (i != anchor && mapped[i] != null) i].firstOrNull;
      if (other != null && int.parse(ds[other][0]!) != a0) {
        sign = ((mapped[other]! - m0) * (int.parse(ds[other][0]!) - a0)) >= 0 ? 1 : -1;
      } else {
        final probe = cols['${a0 + 1}$half'] ?? cols['${a0 + 1}'];
        if (probe != null && int.tryParse(probe.replaceAll(RegExp(r'[tb]$'), '')) == m0 - 1) sign = -1;
      }
      for (var i = 0; i < ds.length; i++) {
        final n = int.parse(ds[i][0]!);
        final want = m0 + sign * (n - a0); // as far from the anchor as in the lesson
        if (want < 0 || want > 63) continue;
        edits.add(Edit(from + ds[i].start, from + ds[i].end, '$want'));
      }
    }
  }
  for (final e in swaps.entries) {
    final lesson = e.key.toLowerCase().trim();
    final colour = RegExp(r'^(\w+) wire$').firstMatch(lesson);
    final theirsColour = RegExp(r'^(.+?) wire$').firstMatch(e.value.trim());
    if (colour != null && theirsColour != null) {
      // "orange wire", "orange jumper wire", "orange wires": only the colour changes
      final re = RegExp('\\b(${RegExp.escape(colour[1]!)})(?=\\s+(?:jumper\\s+)?wires?\\b)', caseSensitive: false);
      for (final m in re.allMatches(text)) {
        edits.add(Edit(m.start, m.end, theirsColour[1]!));
      }
    } else if (lesson.isNotEmpty) {
      for (final m in RegExp('\\b${RegExp.escape(lesson)}\\b', caseSensitive: false).allMatches(text)) {
        edits.add(Edit(m.start, m.end, e.value));
      }
    }
  }
  edits.sort((a, b) => a.start.compareTo(b.start));
  final kept = <Edit>[];
  for (final e in edits) {
    if (kept.isEmpty || e.start >= kept.last.end) kept.add(e);
  }
  return kept;
}

/// The text with the edits made (for Pip, or plain text).
String applyEdits(String text, List<Edit> edits) {
  final b = StringBuffer();
  var at = 0;
  for (final e in edits) {
    b
      ..write(text.substring(at, e.start))
      ..write(e.text);
    at = e.end;
  }
  b.write(text.substring(at));
  return b.toString();
}

/// From a check result: the lesson's LED colour when theirs is another one ("red LED" → "green LED"), so the step
/// text and Pip say their colour. lessonColours: the lesson's LED values, e.g. [red].
Map<String, String> ledSwaps(List<String> lessonColours, Map<String, dynamic> result) {
  final want = [for (final c in lessonColours) c.toLowerCase().trim()].where(wireColours.contains).toList();
  if (want.isEmpty) return {};
  final rows = (result['parts'] as List? ?? const []).cast<Map<String, dynamic>>();
  final row = rows.where((r) => RegExp(r'\bled\b').hasMatch('${r['type']} ${r['part']}'.toLowerCase())).firstOrNull;
  if (row == null) return {};
  final seen = <String>[];
  for (final h in [...(row['have'] as List? ?? const []), ...(row['use_instead'] as List? ?? const [])].cast<Map>()) {
    for (final w in '${h['value'] ?? ''} ${h['object'] ?? ''}'.toLowerCase().split(RegExp('[^a-z]+'))) {
      if (wireColours.contains(w) && !seen.contains(w)) seen.add(w);
    }
  }
  if (seen.isEmpty || seen.any(want.contains)) return {};
  return {for (final c in want) '$c led': '${seen.first} LED'};
}

/// Their columns ([cols]: lesson → theirs, from the checks ("10t": "31t", per half) and use_column ("10": "31")),
/// with every other column of a half filled in the same way when that half's known ones all fit one shift, either way
/// round (theirs = a + s × (lesson − b), s = 1 or −1): the lesson's other parts then go beside theirs as in the
/// lesson. Each half on its own (a board's halves can count opposite ways). Fewer than two, or no single shift: as given.
Map<String, String> theirColumns(Map<String, String> cols, {int last = 63}) {
  final out = <String, String>{};
  for (final half in const ['', 't', 'b']) {
    final pairs = [
      for (final e in cols.entries)
        if (RegExp('^\\d+$half\$').hasMatch(e.key) && RegExp(r'^\d+[tb]?$').hasMatch(e.value))
          (int.parse(e.key.replaceAll(RegExp(r'[tb]$'), '')), int.parse(e.value.replaceAll(RegExp(r'[tb]$'), '')))
    ];
    if (pairs.length < 2) continue;
    final (l0, t0) = pairs.first;
    int? s;
    var ok = true;
    for (final (l, t) in pairs.skip(1)) {
      if (l == l0) continue;
      final k = (t - t0) / (l - l0);
      if ((k != 1 && k != -1) || (s != null && s != k)) {
        ok = false;
        break;
      }
      s = k.toInt();
    }
    if (!ok || s == null) continue;
    for (var c = 0; c <= last; c++) {
      final t = t0 + s * (c - l0);
      if (t >= 0 && t <= last) out['$c$half'] = '$t$half';
    }
  }
  return {...out, ...cols};
}
