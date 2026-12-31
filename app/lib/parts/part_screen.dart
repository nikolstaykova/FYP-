// The part explainer (30 Dec 2026): opens whatever the learner is doing, when they ask Pip about a part or tap it.
// A 3D model they can turn (drag; it turns slowly by itself), its pieces labelled, then what it is, how to use it
// and how to recognise it, from the lesson's part cards (the same lookup Pip uses). Pip's orb and words at the
// bottom: Pip explains it simply while the screen is open.
import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../api.dart';
import '../pip/pip.dart';
import '../pip/pip_bar.dart' show Orb;
import '../session/guide_3d.dart';
import '../theme.dart';

/// A part's 3D model: what is drawn, and its labelled pieces (a label, a short line, the point it names).
class PartModel {
  PartModel(this.objects, this.labels, {this.distance = 6.5, this.centre = const V3(0, 0, 0), this.az = 30, this.el = 18});
  final List<Obj3> objects;
  final List<(String, String, V3)> labels; // title, what it is for, where
  final double distance;
  final V3 centre;
  final double az, el; // the side it is first seen from (degrees)

  /// The model for a part, by its name; null when there is none yet (the explainer shows the facts only).
  static PartModel? forName(String name) {
    final n = name.toLowerCase();
    if (n.contains('led') && !n.contains('segment')) return _led();
    if (n.contains('resist')) return _resistor();
    if (n.contains('wire') || n.contains('jumper') || n.contains('cable')) return _wire();
    return null;
  }

  static const _metal = Color(0xFFC2C0B8);

  static PartModel _led() {
    const red = Color(0xFFFF5A5F);
    const base = V3(0, 0, 0);
    return PartModel([
      Obj3(2, [
        ...cyl3(base, const V3(0, 0, 1), 0.18, 0.62, const Color(0xFFF04C51), n: 22), // the rim
        ...cyl3(const V3(0, 0, 0.18), const V3(0, 0, 1), 1.0, 0.5, red, n: 22),
        ...cyl3(const V3(0, 0, 1.18), const V3(0, 0, 1), 0.55, 0.5, red, n: 22, capR: 0.12), // the dome
      ]),
      Obj3(1, [], lines: [
        Line3([const V3(-0.2, 0, 0), const V3(-0.2, 0, -3.1)], _metal, 0.09), // the long leg (+)
        Line3([const V3(0.2, 0, 0), const V3(0.2, 0, -2.4)], _metal, 0.09), // the short leg (-)
      ]),
    ], [
      ('Dome', 'the light comes out here', const V3(0, 0, 1.6)),
      ('Flat edge', 'on the rim, by the short leg: the − side', const V3(0.62, 0, 0.09)),
      ('Long leg  +', 'the anode: goes towards + (the Arduino pin)', const V3(-0.2, 0, -2.9)),
      ('Short leg  −', 'the cathode: goes towards − (GND)', const V3(0.2, 0, -2.2)),
    ], distance: 9, centre: const V3(0, 0, -0.6));
  }

  static PartModel _resistor() {
    const body = Color(0xFFD9C08F);
    const a = V3(-0.9, 0, 0);
    return PartModel([
      Obj3(2, [
        ...cyl3(a, const V3(1, 0, 0), 1.8, 0.32, body, n: 18),
        for (final (dx, col) in [(0.25, const Color(0xFFE5484D)), (0.55, const Color(0xFFE5484D)), (0.85, const Color(0xFF6B3E1F)), (1.35, const Color(0xFFC9A227))])
          ...cyl3(a + V3(dx, 0, 0), const V3(1, 0, 0), 0.16, 0.335, col, n: 18),
      ]),
      Obj3(1, [], lines: [
        Line3([const V3(-0.9, 0, 0), const V3(-2.6, 0, 0)], _metal, 0.07),
        Line3([const V3(0.9, 0, 0), const V3(2.6, 0, 0)], _metal, 0.07),
      ]),
    ], [
      ('Colour bands', 'the value: red red brown = 220 Ω', const V3(-0.4, 0, 0.34)),
      ('Gold band', 'how exact it is (±5%)', const V3(0.53, 0, 0.34)),
      ('Legs', 'either way round: a resistor has no + or −', const V3(2.3, 0, 0)),
    ], distance: 8, az: 80, el: 22);
  }

  static PartModel _wire() {
    const green = Color(0xFF2E9E57);
    return PartModel([
      Obj3(2, [
        ...box3(const V3(-2.2, 0, 0), 0.9, 0.36, 0.36, const Color(0xFF222222)),
        ...box3(const V3(2.2, 0, 0), 0.9, 0.36, 0.36, const Color(0xFF222222)),
      ]),
      Obj3(1, [], lines: [
        Line3([const V3(-2.65, 0, 0), const V3(-3.25, 0, 0)], _metal, 0.08), // the pins
        Line3([const V3(2.65, 0, 0), const V3(3.25, 0, 0)], _metal, 0.08),
        Line3([const V3(-1.75, 0, 0), const V3(-1.0, 0, 0.9), const V3(0, 0, 1.25), const V3(1.0, 0, 0.9), const V3(1.75, 0, 0)], green, 0.16),
      ]),
    ], [
      ('Metal pin', 'goes into the hole (the black part stays above)', const V3(-3.15, 0, 0)),
      ('Connector', 'hold it here to push it in or pull it out', const V3(2.2, 0, 0.2)),
      ('Wire', 'any colour does the same job', const V3(0, 0, 1.25)),
    ], distance: 9, centre: const V3(0, 0, 0.3), az: 80, el: 15);
  }
}

class PartScreen extends StatefulWidget {
  const PartScreen({super.key, required this.name, this.lesson, this.pip, this.info});

  final String name; // the part, in any words
  final String? lesson; // the lesson it comes from (its part cards)
  final Pip? pip; // Pip, to show its orb and words while it explains
  final Map<String, dynamic>? info; // the facts, when they were already looked up

  @override
  State<PartScreen> createState() => _PartScreenState();
}

class _PartScreenState extends State<PartScreen> with SingleTickerProviderStateMixin {
  late final PartModel? _model = PartModel.forName(widget.name);
  late final _spin = AnimationController(vsync: this, duration: const Duration(seconds: 24))..repeat();
  late double _az = _model?.az ?? 30, _el = _model?.el ?? 18; // degrees
  bool _dragged = false;
  late final Future<Map<String, dynamic>?> _facts = _load();

  Future<Map<String, dynamic>?> _load() async {
    if (widget.info != null) return widget.info;
    if (widget.lesson == null) return null;
    try {
      final r = await Api.instance.lookup(widget.lesson!, 'part_info', {'name': widget.name});
      final found = (r is Map ? r['found'] : null) as List?;
      return found == null || found.isEmpty ? null : Map<String, dynamic>.from(found.first as Map);
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final pip = widget.pip;
    return Scaffold(
      appBar: AppBar(title: FutureBuilder<Map<String, dynamic>?>(
          future: _facts, builder: (_, snap) => Text(_title('${snap.data?['name'] ?? widget.name}')))),
      body: Stack(children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 140), children: [
              if (_model != null) _viewer() else _noModel(),
              const SizedBox(height: 18),
              FutureBuilder<Map<String, dynamic>?>(
                future: _facts,
                builder: (_, snap) {
                  final f = snap.data;
                  final sections = <(String, String)>[];
                  if (f != null) {
                    if (f['what_it_is'] != null) sections.add(('What it is', '${f['what_it_is']}'));
                    for (final k in ['how_to_recognise', 'recognise', 'looks_like', 'tell_apart']) {
                      if (f[k] != null) sections.add(('How to recognise it', _text(f[k])));
                    }
                    if (f['tips'] is List && (f['tips'] as List).isNotEmpty) {
                      sections.add(('How to use it', [for (final x in f['tips'] as List) '• $x'].join('\n')));
                    }
                    final swap = _text(f['can_swap']);
                    if (swap.trim().isNotEmpty) sections.add(('What can stand in for it', swap));
                  }
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (_model != null) ...[
                      Text('Its parts', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      for (final (title, what, _) in _model.labels)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Padding(padding: EdgeInsets.only(top: 6), child: Icon(Icons.circle, size: 8, color: Pq.blue)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text.rich(TextSpan(children: [
                                TextSpan(text: '$title: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                                TextSpan(text: what, style: const TextStyle(color: Pq.muted)),
                              ]), style: const TextStyle(fontSize: 16, height: 1.35)),
                            ),
                          ]),
                        ),
                      const SizedBox(height: 10),
                    ],
                    if (snap.connectionState != ConnectionState.done) const LinearProgressIndicator(color: Pq.blue),
                    for (final (h, body) in sections) ...[
                      Text(h, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Text(body, style: const TextStyle(fontSize: 16, height: 1.45, color: Pq.muted)),
                      const SizedBox(height: 16),
                    ],
                  ]);
                },
              ),
            ]),
          ),
        ),
        if (pip != null)
          Positioned(
            left: 16,
            right: 16,
            bottom: 20,
            child: SafeArea(
              top: false,
              child: ListenableBuilder(
                listenable: pip,
                builder: (_, _) {
                  final said = pip.lines.where((l) => l.who == 'tutor').lastOrNull?.text.trim() ?? '';
                  return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                      child: pip.state == PipState.speaking && said.isNotEmpty
                          ? Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: const Color(0xFFE3EBFA)),
                                boxShadow: [BoxShadow(color: const Color(0xFF003CA0).withValues(alpha: 0.15), blurRadius: 20, offset: const Offset(0, 6))],
                              ),
                              child: Text(said, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, height: 1.35)),
                            ).animate().fadeIn(duration: 180.ms)
                          : const SizedBox.shrink(),
                    ),
                    const SizedBox(width: 12),
                    GestureDetector(
                      onTap: () => pip.soundBlocked ? pip.wake() : pip.state == PipState.speaking ? pip.hush() : null,
                      child: Orb(state: pip.state, size: 52),
                    ),
                  ]);
                },
              ),
            ),
          ),
      ]),
    );
  }

  /// "led" -> "LED", "jumper wire" -> "Jumper wire" (a card's own name is used when there is one).
  static String _title(String n) {
    if (n.isEmpty) return 'Part';
    final fixed = n.replaceAllMapped(RegExp(r'\bled\b', caseSensitive: false), (_) => 'LED');
    return fixed[0].toUpperCase() + fixed.substring(1);
  }

  /// A fact as plain lines; empty lists and maps (and missing facts) give ''.
  static String _text(dynamic v) {
    if (v == null) return '';
    if (v is Map) {
      return v.entries.where((e) => _text(e.value).trim().isNotEmpty).map((e) => '${e.key}: ${_text(e.value)}').join('\n');
    }
    if (v is List) return v.map(_text).where((x) => x.trim().isNotEmpty).join(', ');
    return '$v';
  }

  Widget _noModel() => Container(
        height: 120,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: Pq.card, borderRadius: BorderRadius.circular(28)),
        child: const Text('No 3D model of this part yet', style: TextStyle(color: Pq.muted)),
      );

  Widget _viewer() => ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Container(
          height: 340,
          color: Pq.card,
          child: Stack(children: [
            GestureDetector(
              onPanUpdate: (d) => setState(() {
                _dragged = true;
                _az -= d.delta.dx * 0.5;
                _el = (_el + d.delta.dy * 0.4).clamp(-60.0, 75.0);
              }),
              child: AnimatedBuilder(
                animation: _spin,
                builder: (_, _) => CustomPaint(
                  size: Size.infinite,
                  painter: _PartPainter(_model!, _dragged ? _az : _az + _spin.value * 360, _el),
                ),
              ),
            ),
            if (!_dragged)
              const Positioned(
                left: 0,
                right: 0,
                bottom: 12,
                child: Text('Drag to turn it', textAlign: TextAlign.center, style: TextStyle(color: Pq.faint, fontSize: 13)),
              ),
          ]),
        ),
      );
}

/// Draws a part from any side (azimuth and elevation in degrees), flat-shaded, with its labels and their lines.
class _PartPainter extends CustomPainter {
  _PartPainter(this.m, this.az, this.el);
  final PartModel m;
  final double az, el;

  static const _light = V3(-0.35, -0.55, 0.76);

  @override
  void paint(Canvas canvas, Size s) {
    final a = az * math.pi / 180, e = el * math.pi / 180;
    final c = m.centre;
    final eye = c + V3(math.cos(e) * math.cos(a), math.cos(e) * math.sin(a), math.sin(e)) * m.distance;
    final w = (c - eye).unit;
    var right = w.cross(const V3(0, 0, 1));
    right = right.len < 1e-3 ? const V3(1, 0, 0) : right.unit;
    final up = right.cross(w);
    final focal = s.shortestSide * 1.25;
    final mid = Offset(s.width * 0.42, s.height / 2);
    Offset? proj(V3 p) {
      final v = p - eye;
      final z = v.dot(w);
      if (z < 0.3) return null;
      return mid + Offset(v.dot(right) / z, -v.dot(up) / z) * focal;
    }
    double depth(V3 p) => (p - eye).dot(w);

    final objs = [...m.objects]..sort((p, q) => depth(q.mid).compareTo(depth(p.mid)));
    for (final o in objs) {
      for (final l in o.lines) {
        final pts = [for (final p in l.pts) ?proj(p)];
        if (pts.length < 2) continue;
        final path = Path()..moveTo(pts.first.dx, pts.first.dy);
        for (final p in pts.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(path, Paint()
          ..color = l.colour
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = math.max(1.5, focal * l.width / depth(o.mid)));
      }
      final faces = [...o.faces]..sort((p, q) => depth(q.mid).compareTo(depth(p.mid)));
      for (final f in faces) {
        if (f.normal.dot(eye - f.mid) <= 0) continue;
        final pts = f.pts.map(proj).toList();
        if (pts.any((p) => p == null)) continue;
        final k = 0.72 + 0.34 * math.max(0, f.normal.unit.dot(_light.unit)); // bright, soft shading
        final col = Color.fromARGB(255, (f.colour.r * 255 * k).round().clamp(0, 255),
            (f.colour.g * 255 * k).round().clamp(0, 255), (f.colour.b * 255 * k).round().clamp(0, 255));
        canvas.drawPath(Path()..addPolygon(pts.cast<Offset>(), true), Paint()..color = col);
      }
    }

    // the labels: a dot on the piece, a line to its name at the right, names kept apart
    final placed = <double>[];
    final items = [
      for (final (title, _, p) in m.labels)
        if (proj(p) case final q?) (title, q)
    ]..sort((x, y) => x.$2.dy.compareTo(y.$2.dy));
    for (final (title, q) in items) {
      var y = q.dy;
      for (final py in placed) {
        if ((y - py).abs() < 26) y = py + 26;
      }
      placed.add(y);
      final tx = s.width - 14.0;
      final tp = TextPainter(
          text: TextSpan(text: title, style: const TextStyle(color: Pq.ink, fontSize: 13, fontWeight: FontWeight.w600)),
          textDirection: TextDirection.ltr)
        ..layout();
      final left = tx - tp.width;
      canvas.drawPoints(PointMode.points, [q], Paint()
        ..color = Pq.blue
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round);
      canvas.drawLine(q, Offset(left - 8, y), Paint()
        ..color = Pq.blue.withValues(alpha: 0.6)
        ..strokeWidth = 1.2);
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(left - 6, y - tp.height / 2 - 3, tp.width + 12, tp.height + 6), const Radius.circular(8));
      canvas.drawRRect(r, Paint()..color = Colors.white);
      tp.paint(canvas, Offset(left, y - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_PartPainter o) => o.az != az || o.el != el || o.m != m;
}
