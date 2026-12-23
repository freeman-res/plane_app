import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'graph_model.dart';

// Lay out the forest iteratively. Cross-project links never change ancestry.
Map<String, Offset> hierarchyLayout(
  List<String> keys,
  List<Edge> links,
  Offset center,
) {
  final parent = <String, String>{};
  for (final e in links) {
    if (e.type == 'child') parent[e.b] = e.a;
    if (e.type == 'project' || e.type == 'note')
      parent.putIfAbsent(e.b, () => e.a);
  }
  final children = <String, List<String>>{};
  parent.forEach((child, p) => (children[p] ??= []).add(child));
  final seen = <String>{};
  final points = <String, Offset>{};
  var row = 0;
  for (final root in [
    ...keys.where((id) => !parent.containsKey(id)),
    ...keys,
  ]) {
    if (seen.contains(root)) continue;
    final stack = [(root, 0, false)];
    while (stack.isNotEmpty) {
      final (id, level, exit) = stack.removeLast();
      final kids = children[id] ?? const <String>[];
      if (exit) {
        final ys = kids
            .where(points.containsKey)
            .map((child) => points[child]!.dy);
        points[id] = Offset(
          level * 208.0,
          ys.isEmpty ? row++ * 124.0 : (ys.first + ys.last) / 2,
        );
      } else if (seen.add(id)) {
        stack.add((id, level, true));
        for (final child in kids.reversed) {
          stack.add((child, level + 1, false));
        }
      }
    }
  }
  var bounds = Rect.zero;
  for (final p in points.values) {
    bounds = bounds.expandToInclude(Rect.fromPoints(p, p));
  }
  return points.map((key, p) => MapEntry(key, p - bounds.center + center));
}

// Spatial buckets keep repulsion local even for large task series.
Map<String, Offset> layoutGraph(
  List<String> keys,
  List<Edge> links,
  Offset center,
) {
  final points = <String, Offset>{};
  for (var i = 0; i < keys.length; i++) {
    points[keys[i]] =
        center + Offset.fromDirection(i * 2.399963, 85 * math.sqrt(i));
  }
  for (var tick = 0; tick < 36; tick++) {
    final delta = <String, Offset>{};
    final grid = <(int, int), List<String>>{};
    final cooling = 1 - tick / 40;
    for (final key in keys) {
      final p = points[key]!;
      delta[key] = (center - p) * .007;
      final x = p.dx ~/ 190, y = p.dy ~/ 140;
      for (var i = x - 1; i <= x + 1; i++) {
        for (var j = y - 1; j <= y + 1; j++) {
          for (final peer in grid[(i, j)] ?? const <String>[]) {
            final d = p - points[peer]!;
            final length = math.max(.01, Offset(d.dx, d.dy * 1.6).distance);
            if (length >= 185) continue;
            final force = d * ((185 - length) * .21 / length);
            delta[key] = delta[key]! + force;
            delta[peer] = delta[peer]! - force;
          }
        }
      }
      (grid[(x, y)] ??= []).add(key);
    }
    for (final e in links) {
      final d = points[e.a]! - points[e.b]!;
      final length = math.max(1.0, d.distance);
      final force =
          d * ((length - 155) / length * (e.type == 'project' ? 0.022 : .07));
      delta[e.a] = delta[e.a]! - force;
      delta[e.b] = delta[e.b]! + force;
    }
    for (final k in keys) {
      final d = delta[k]!;
      points[k] =
          points[k]! +
          d * (cooling * math.min(1, 24 / math.max(1, d.distance)));
    }
  }
  return points;
}

class GraphLines extends CustomPainter {
  GraphLines(
    this.positions,
    this.links,
    this.highlight,
    this.critical,
    this.drag,
    this.start,
  );
  final Map<String, Offset> positions;
  final List<Edge> links;
  final String? highlight, start;
  final Set<(String, String)> critical;
  final Offset? drag;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (final e in links) {
      final a = positions[e.a]!, b = positions[e.b]!;
      final active = highlight == null || e.a == highlight || e.b == highlight;
      final directed = e.type == 'blocks' || e.type == 'depends';
      final strong = directed && critical.contains((e.a, e.b));
      final color = strong
          ? const Color(0xffffae48)
          : switch (e.type) {
              'blocks' => const Color(0xffff6677),
              'depends' => const Color(0xff76baff),
              'child' => const Color(0xffb4fa16),
              'note' => const Color(0xffeac875),
              _ => const Color(0xffa2b3a7),
            };
      paint
        ..color = color.withValues(
          alpha: strong
              ? 1
              : !active
              ? 0.12
              : highlight != null
              ? 0.96
              : directed
              ? 0.84
              : .55,
        )
        ..strokeWidth = strong
            ? 3
            : active && highlight != null
            ? 2.3
            : e.type == 'note'
            ? 1
            : 1.55;
      final length = (a - b).distance;
      if (length < 1) continue;
      final axis = (b - a) / length;
      final tangent = Offset(-axis.dy, axis.dx);
      final offset = e.type == 'related' ? tangent * 5 : Offset.zero;
      if (e.type == 'related') {
        for (double i = 0; i < length; i += 10) {
          canvas.drawLine(
            a + offset + axis * i,
            a + offset + axis * math.min(i + 5, length),
            paint,
          );
        }
      } else {
        canvas.drawLine(a, b, paint);
      }
      if (directed && length > 38) {
        final tip = b - axis * 25;
        for (final sign in [-1, 1]) {
          canvas.drawLine(tip, tip - axis * 10 + tangent * (sign * 5.0), paint);
        }
      }
    }
    if (drag != null && positions[start] != null) {
      paint
        ..color = const Color(0xffb4fa16)
        ..strokeWidth = 2;
      canvas.drawLine(positions[start]!, drag!, paint);
      canvas.drawCircle(drag!, 5, paint);
    }
  }

  @override
  bool shouldRepaint(GraphLines oldDelegate) => true;
}
