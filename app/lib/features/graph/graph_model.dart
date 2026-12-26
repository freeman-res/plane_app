import 'package:material_ui/material_ui.dart';

const projectColors = [
  Color(0xff3f69cc),
  Color(0xff00877e),
  Color(0xff875db6),
  Color(0xffbf7439),
  Color(0xffbf5578),
  Color(0xff467d94),
];

class Vertex {
  Vertex(
    this.kind,
    this.id,
    this.title, {
    this.project,
    this.status,
    this.overdue = false,
  });
  final String kind, title;
  final int id;
  final int? project;
  final String? status;
  final bool overdue;
  String get key => '$kind$id';
  bool get task => kind == 't';
  bool get done => status == 'done';
  String get label => switch (kind) {
    'p' => 'Проект',
    'n' => 'Заметка',
    _ => 'Задача',
  };
  Color get color => kind == 'n'
      ? const Color(0xffb78529)
      : project == null
      ? const Color(0xff62778f)
      : projectColors[(project! - 1) % projectColors.length];
}

class Edge {
  Edge(this.a, this.b, this.type, [this.id]);
  final String a, b, type;
  final int? id;
  String other(String node) => a == node ? b : a;
  String label(String node) => switch (type) {
    'related' => 'Связано',
    'child' => node == a ? 'Подзадача' : 'Родитель',
    'project' => node == a ? 'Задача проекта' : 'Проект',
    'note' => node == a ? 'Заметка' : 'Задача',
    'blocks' => node == a ? 'Блокирует' : 'Заблокирована задачей',
    _ => node == a ? 'Предшествует' : 'Зависит от',
  };
}

// Traverse from the roots, then aggregate descendants from the leaves up.
// The same linear pass works for both the live board and historical graphs.
Map<K, (int, int)> descendantProgress<K extends Object>(
  Map<K, bool> completed,
  Map<K, K> parents,
) {
  final children = <K, List<K>>{};
  final order = <K>[];
  for (final key in completed.keys) {
    final parent = parents[key];
    if (parent == null || !completed.containsKey(parent)) {
      order.add(key);
    } else {
      (children[parent] ??= []).add(key);
    }
  }
  for (var i = 0; i < order.length; i++) {
    order.addAll(children[order[i]] ?? []);
  }
  final progress = <K, (int, int)>{};
  for (final key in order.reversed) {
    var done = 0, total = 0;
    for (final child in children[key] ?? <K>[]) {
      final sub = progress[child]!;
      done += sub.$1 + (completed[child]! ? 1 : 0);
      total += sub.$2 + 1;
    }
    progress[key] = (done, total);
  }
  return progress;
}

class TaskGraph {
  final nodes = <String, Vertex>{};
  final edges = <Edge>[];
  final adjacent = <String, List<Edge>>{};
  final blocked = <String>{};
  final critical = <String>[];
  final parents = <String, String>{};
  final children = <String, List<String>>{};
  final progress = <String, (int, int)>{};
  final String today, day, first;
  final int minutes;
  TaskGraph(Map<String, dynamic> data)
    : today = data['today'],
      day = data['day'],
      first = data['first_day'],
      minutes = data['critical_minutes'] {
    void add(Vertex v) {
      nodes[v.key] = v;
      adjacent[v.key] = [];
    }

    void connect(Edge e) {
      if (!nodes.containsKey(e.a) || !nodes.containsKey(e.b)) return;
      edges.add(e);
      adjacent[e.a]!.add(e);
      adjacent[e.b]!.add(e);
      if (e.type == 'blocks' && !nodes[e.a]!.done && !nodes[e.b]!.done)
        blocked.add(e.b);
      if (e.type == 'child') {
        parents[e.b] = e.a;
        (children[e.a] ??= []).add(e.b);
      }
    }

    for (final p in data['projects']) {
      add(Vertex('p', p['id'], p['name'], project: p['id']));
    }
    for (final n in data['notes']) {
      add(Vertex('n', n['id'], n['title']));
    }
    for (final t in data['tasks']) {
      add(
        Vertex(
          't',
          t['id'],
          t['title'],
          project: t['project_id'],
          status: t['status'],
          overdue:
              t['is_overdue'] as bool? ??
              (t['status'] != 'done' &&
                  t['deadline'] != null &&
                  (t['deadline'] as String).compareTo(day) < 0),
        ),
      );
    }
    for (final t in data['tasks']) {
      final key = 't${t['id']}';
      if (t['project_id'] != null)
        connect(Edge('p${t['project_id']}', key, 'project'));
      if (t['parent_id'] != null)
        connect(Edge('t${t['parent_id']}', key, 'child'));
    }
    for (final l in data['links']) {
      connect(Edge('t${l['source']}', 't${l['target']}', l['kind'], l['id']));
    }
    for (final l in data['note_tasks']) {
      connect(Edge('t${l['task_id']}', 'n${l['note_id']}', 'note'));
    }
    for (final id in data['critical_path']) {
      critical.add('t$id');
    }
    progress.addAll(
      descendantProgress({
        for (final v in nodes.values)
          if (v.task) v.key: v.done,
      }, parents),
    );
  }

  Set<String> branch(String root) {
    final ids = [root];
    for (var i = 0; i < ids.length; ++i) {
      ids.addAll(children[ids[i]] ?? const []);
    }
    return ids.toSet();
  }

  Set<String> nearby(String root, int depth) {
    final result = {root};
    var frontier = {root};
    for (var i = 0; i < depth && frontier.isNotEmpty; i++) {
      final next = <String>{};
      for (final node in frontier) {
        for (final edge in adjacent[node] ?? const <Edge>[]) {
          final key = edge.other(node);
          if (result.add(key)) next.add(key);
        }
      }
      frontier = next;
    }
    return result;
  }

  List<(String, int)> tree(Set<String> visible, Set<String> collapsed) {
    final roots = visible.where(
      (k) => nodes[k]!.task && !visible.contains(parents[k]),
    );
    final stack = [for (final k in roots.toList().reversed) (k, 0)];
    final rows = <(String, int)>[];
    while (stack.isNotEmpty) {
      final (key, level) = stack.removeLast();
      rows.add((key, level));
      if (!collapsed.contains(key)) {
        for (final child in (children[key] ?? const <String>[]).reversed) {
          if (visible.contains(child)) stack.add((child, level + 1));
        }
      }
    }
    return rows;
  }
}
