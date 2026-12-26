import 'dart:io' show FileSystemException;
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../ui/app_theme.dart';
import 'graph_layout.dart';
import 'graph_model.dart';
import 'graph_positions.dart';

class GraphCanvas extends StatefulWidget {
  const GraphCanvas({
    super.key,
    required this.graph,
    required this.visible,
    required this.selected,
    required this.onPick,
    required this.onOpen,
    required this.onConnect,
    required this.linking,
    required this.showPath,
    this.hierarchy = false,
    this.allowAssignment = true,
    this.positions,
  });
  final TaskGraph graph;
  final GraphPositions? positions;
  final Set<String> visible;
  final String? selected;
  final ValueChanged<String> onPick, onOpen;
  final void Function(String, String) onConnect;
  final bool linking, showPath, hierarchy, allowAssignment;
  @override
  State<GraphCanvas> createState() => _GraphCanvasState();
}

class _GraphCanvasState extends State<GraphCanvas> {
  final _transform = TransformationController();
  final _surface = GlobalKey();
  Map<String, Offset> _positions = {};
  List<Edge> _edges = [];
  String? _hover, _origin, _focused;
  Offset? _drag;
  Offset? _previousPosition;
  String? _folder;
  late double _size;
  Size _viewport = Size.zero;

  @override
  void initState() {
    super.initState();
    _layout();
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(GraphCanvas old) {
    super.didUpdateWidget(old);
    if (old.positions != widget.positions ||
        old.hierarchy != widget.hierarchy ||
        old.graph != widget.graph ||
        old.visible.length != widget.visible.length ||
        !old.visible.containsAll(widget.visible)) {
      final keepView =
          old.hierarchy == widget.hierarchy &&
          old.positions == widget.positions &&
          old.visible.length == widget.visible.length &&
          old.visible.containsAll(widget.visible);
      _layout(fit: !keepView);
    } else if (old.selected != widget.selected && widget.selected != null) {
      _center(widget.selected!);
    }
  }

  void _layout({bool fit = true}) {
    _origin = null;
    _hover = null;
    _drag = null;
    _folder = null;
    _previousPosition = null;
    _size = math.max(3500, math.sqrt(widget.visible.length) * 300 + 1200);
    _edges = widget.graph.edges
        .where(
          (e) => widget.visible.contains(e.a) && widget.visible.contains(e.b),
        )
        .toList();
    if (widget.hierarchy)
      _size = math.max(_size, widget.visible.length * 250.0 + 500);
    final saved =
        widget.positions?.load(widget.hierarchy) ?? const <String, Offset>{};
    for (final id in widget.visible) {
      final point = saved[id];
      if (point != null) {
        _size = math.max(
          _size,
          2 * math.max(point.dx.abs(), point.dy.abs()) + 160,
        );
      }
    }
    final center = Offset(_size / 2, _size / 2);
    if (widget.visible.every(saved.containsKey)) {
      _positions = {for (final id in widget.visible) id: center + saved[id]!};
    } else {
      _positions = (widget.hierarchy ? hierarchyLayout : layoutGraph)(
        widget.visible.toList(),
        _edges,
        center,
      );
      for (final id in widget.visible) {
        final point = saved[id];
        if (point != null) _positions[id] = center + point;
      }
    }
    if (!fit) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _restoreView();
    });
  }

  static const _camera = 'view.center';
  static const _dimensions = 'view.size';
  static const _zoomLevel = 'view.scale';

  void _restoreView() {
    final saved = widget.positions?.load(widget.hierarchy);
    final target = saved?[_camera];
    final scale = saved?[_zoomLevel]?.dx;
    if (target != null &&
        scale != null &&
        scale >= .005 &&
        scale <= 4 &&
        saved?[_dimensions] == Offset(_viewport.width, _viewport.height) &&
        widget.visible.length == widget.graph.nodes.length &&
        widget.visible.every(saved!.containsKey)) {
      _move(target + Offset(_size / 2, _size / 2), scale);
    } else {
      _fit();
    }
  }

  void _save({bool reset = false}) {
    final store = widget.positions;
    if (store == null) return;
    final center = Offset(_size / 2, _size / 2);
    final saved = Map.of(store.load(widget.hierarchy));
    saved.removeWhere((id, _) => !widget.graph.nodes.containsKey(id));
    if (!reset && widget.visible.length == widget.graph.nodes.length) {
      saved[_camera] =
          _transform.toScene(_viewport.center(Offset.zero)) - center;
      saved[_dimensions] = Offset(_viewport.width, _viewport.height);
      saved[_zoomLevel] = Offset(_transform.value.getColumn(0).length, 0);
    }
    for (final entry in _positions.entries) {
      if (reset) {
        saved.remove(entry.key);
      } else {
        saved[entry.key] = entry.value - center;
      }
    }
    try {
      store.save(widget.hierarchy, saved);
    } on FileSystemException {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Не удалось сохранить расположение на диске. Оно доступно до закрытия приложения.',
          ),
        ),
      );
    }
  }

  void _resetLayout() {
    _save(reset: true);
    setState(() => _layout());
  }

  void _move(Offset point, double scale) {
    final offset = _viewport.center(Offset.zero) - point * scale;
    _transform.value = Matrix4.identity()
      ..translateByDouble(offset.dx, offset.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  void _center(String key) {
    final point = _positions[key];
    if (point != null)
      _move(point, math.max(.85, _transform.value.getColumn(0).length));
  }

  void _fit() {
    if (_positions.isEmpty || _viewport.isEmpty) return;
    var bounds = Rect.fromCircle(center: _positions.values.first, radius: 1);
    for (final point in _positions.values) {
      bounds = bounds.expandToInclude(
        Rect.fromCenter(center: point, width: 164, height: 152),
      );
    }
    final scale = math.min(
      (_viewport.width - 16) / bounds.width,
      (_viewport.height - 76) / bounds.height,
    );
    final factor = scale.clamp(.005, 1.3);
    _move(bounds.center + Offset(0, 26 / factor), factor);
  }

  void _zoom(double factor) {
    _move(
      _transform.toScene(_viewport.center(Offset.zero)),
      (_transform.value.getColumn(0).length * factor).clamp(.005, 4),
    );
  }

  void _rotate(double angle) {
    final pivot = Offset(_size / 2, _size / 2);
    final c = math.cos(angle), s = math.sin(angle);
    Offset turn(Offset point) {
      final p = point - pivot;
      return pivot + Offset(p.dx * c - p.dy * s, p.dx * s + p.dy * c);
    }

    final center = _transform.toScene(_viewport.center(Offset.zero));
    final scale = _transform.value.getColumn(0).length;
    setState(() {
      _positions = _positions.map((id, p) => MapEntry(id, turn(p)));
      _move(turn(center), scale);
    });
    _save();
  }

  String? _folderAt(Offset point) {
    String? closest;
    var distance = 44.0;
    for (final entry in _positions.entries) {
      if (widget.graph.nodes[entry.key]!.kind != 'p') continue;
      final gap = (entry.value - point).distance;
      if (gap < distance) {
        closest = entry.key;
        distance = gap;
      }
    }
    return closest;
  }

  void _pan(String key, DragUpdateDetails d) {
    final box = _surface.currentContext!.findRenderObject() as RenderBox;
    final p = box.globalToLocal(d.globalPosition);
    setState(() {
      final node = widget.graph.nodes[key]!;
      if (node.task && widget.allowAssignment) {
        _folder = _folderAt(p);
        _previousPosition ??= _positions[key];
      }
      if (widget.linking && node.kind != 'p') {
        _origin = key;
        _drag = p;
      } else if (widget.graph.nodes[key]!.kind == 'p') {
        _moveProject(key, p - _positions[key]!);
      } else {
        _positions[key] = Offset(
          p.dx.clamp(80, _size - 80),
          p.dy.clamp(60, _size - 70),
        );
      }
    });
  }

  void _moveProject(String key, Offset delta) {
    final graph = widget.graph;
    final project = graph.nodes[key]!.id;
    final group = {
      key,
      for (final id in widget.visible)
        if (graph.nodes[id]!.task && graph.nodes[id]!.project == project) id,
    };
    final tasks = group.toSet();
    for (final edge in graph.edges) {
      if (edge.type == 'note' &&
          tasks.contains(edge.a) &&
          _positions.containsKey(edge.b)) {
        group.add(edge.b);
      }
    }

    var bounds = Rect.fromPoints(_positions[key]!, _positions[key]!);
    for (final id in group) {
      final point = _positions[id]!;
      bounds = bounds.expandToInclude(Rect.fromPoints(point, point));
    }
    // Preserve distances between nodes when any part reaches the canvas edge.
    final move = Offset(
      delta.dx.clamp(
        math.min(0, 80 - bounds.left),
        math.max(0, _size - 80 - bounds.right),
      ),
      delta.dy.clamp(
        math.min(0, 60 - bounds.top),
        math.max(0, _size - 70 - bounds.bottom),
      ),
    );
    for (final id in group) {
      _positions[id] = _positions[id]! + move;
    }
  }

  void _finishDrag(String key, {bool cancel = false}) {
    final start = _origin, point = _drag, folder = _folder;
    setState(() {
      if ((cancel || folder != null) && _previousPosition != null) {
        _positions[key] = _previousPosition!;
      }
      _previousPosition = null;
      _folder = null;
      _origin = null;
      _drag = null;
    });
    if (cancel) return;
    if (folder != null && widget.allowAssignment) {
      widget.onConnect(key, folder);
      return;
    }
    if (start == null || point == null) {
      _save();
      return;
    }
    String? target;
    var nearest = 42.0;
    for (final e in _positions.entries) {
      if (e.key == start) continue;
      final distance = (e.value - point).distance;
      if (distance < nearest) {
        nearest = distance;
        target = e.key;
      }
    }
    if (target != null) widget.onConnect(start, target);
  }

  Widget _node(String key, Set<String>? emphasis) {
    final graph = widget.graph, node = graph.nodes[key]!;
    final destination = _folder == key;
    final focused = _focused == key;
    final selected =
        focused || destination || widget.selected == key || _hover == key;
    final isParent = graph.children.containsKey(key);
    final radius =
        (node.kind == 'p'
            ? 21.0
            : node.kind == 'n'
            ? 11.0
            : graph.parents.containsKey(key)
            ? 12.0
            : 15.0) +
        math.min(6, math.sqrt(graph.adjacent[key]!.length));
    final point = _positions[key]!;
    final danger = graph.blocked.contains(key) || node.overdue;
    final color = selected || node.kind == 'p'
        ? AppTheme.lime
        : node.done
        ? const Color(0xff9fada3)
        : node.kind == 'n'
        ? const Color(0xffffd18a)
        : Colors.white;
    return Positioned(
      key: ValueKey('node-$key'),
      left: point.dx - 69,
      top: point.dy - 32,
      child: Focus(
        key: ValueKey('graph-focus-$key'),
        onFocusChange: (hasFocus) {
          if (!mounted || (!hasFocus && _focused != key)) return;
          setState(() => _focused = hasFocus ? key : null);
          if (hasFocus) _center(key);
        },
        onKeyEvent: (_, event) {
          final input = event.logicalKey;
          final open =
              input == LogicalKeyboardKey.enter ||
              input == LogicalKeyboardKey.numpadEnter;
          if (!open && input != LogicalKeyboardKey.space)
            return KeyEventResult.ignored;
          if (event is KeyDownEvent) {
            if (open) {
              widget.onOpen(key);
            } else {
              widget.onPick(key);
            }
          }
          return KeyEventResult.handled;
        },
        child: Semantics(
          button: true,
          selected: widget.selected == key,
          hint: 'Enter — открыть, пробел — выбрать',
          onTap: () => widget.onOpen(key),
          child: MouseRegion(
            cursor: widget.linking && node.kind != 'p'
                ? SystemMouseCursors.precise
                : SystemMouseCursors.grab,
            onEnter: (_) => setState(() => _hover = key),
            onExit: (_) {
              if (mounted && _hover == key) setState(() => _hover = null);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.deferToChild,
              onTap: () => widget.onPick(key),
              onDoubleTap: () => widget.onOpen(key),
              onPanUpdate: (d) => _pan(key, d),
              onPanEnd: (_) => _finishDrag(key),
              onPanCancel: () {
                if (mounted) _finishDrag(key, cancel: true);
              },
              child: Opacity(
                opacity:
                    focused ||
                        destination ||
                        emphasis == null ||
                        emphasis.contains(key)
                    ? 1
                    : .63,
                child: SizedBox(
                  width: 138,
                  child: Column(
                    children: [
                      SizedBox(
                        height: 64,
                        width: 64,
                        child: Center(
                          child: Container(
                            width: radius * 2,
                            height: radius * 2,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                node.kind == 'p'
                                    ? 10
                                    : node.kind == 'n'
                                    ? 4
                                    : radius,
                              ),
                              color: color,
                              border: Border.all(
                                width: danger ? 3 : 1.6,
                                color: danger
                                    ? const Color(0xffff5369)
                                    : Colors.white,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: color.withValues(
                                    alpha: selected ? 0.25 : .12,
                                  ),
                                  spreadRadius: destination
                                      ? 12
                                      : selected
                                      ? 6
                                      : 1,
                                  blurRadius: 3,
                                ),
                              ],
                            ),
                            child: Icon(
                              node.kind == 'p'
                                  ? (destination
                                        ? Icons.create_new_folder_outlined
                                        : Icons.folder_outlined)
                                  : node.kind == 'n'
                                  ? Icons.notes
                                  : node.done
                                  ? Icons.check
                                  : graph.blocked.contains(key)
                                  ? Icons.lock_outline
                                  : isParent
                                  ? Icons.account_tree_outlined
                                  : Icons.circle,
                              size:
                                  node.task &&
                                      !node.done &&
                                      !isParent &&
                                      !graph.blocked.contains(key)
                                  ? 6
                                  : radius,
                              color: AppTheme.ink,
                            ),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: selected ? AppTheme.lime : AppTheme.ink,
                          border: focused
                              ? Border.all(color: Colors.white, width: 2)
                              : null,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          node.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.2,
                            fontWeight: selected || node.kind == 'p'
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: selected ? AppTheme.ink : Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.biggest != _viewport) {
        _viewport = box.biggest;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _restoreView();
        });
      }
      final key = _focused ?? _hover ?? widget.selected;
      final emphasis = key == null ? null : widget.graph.nearby(key, 1);
      final path = widget.graph.critical;
      return Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(
              color: AppTheme.ink,
              child: InteractiveViewer(
                transformationController: _transform,
                constrained: false,
                boundaryMargin: const EdgeInsets.all(double.infinity),
                minScale: .005,
                maxScale: 4,
                child: SizedBox(
                  key: _surface,
                  width: _size,
                  height: _size,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: GraphLines(
                            _positions,
                            _edges,
                            key,
                            {
                              if (widget.showPath)
                                for (var i = 1; i < path.length; i++)
                                  (path[i - 1], path[i]),
                            },
                            _drag,
                            _origin,
                          ),
                        ),
                      ),
                      for (final k in widget.visible)
                        if (k != _folder) _node(k, emphasis),
                      if (_folder != null) _node(_folder!, emphasis),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 8,
            left: 8,
            bottom: 8,
            child: Align(
              alignment: Alignment.centerRight,
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                elevation: 1,
                borderRadius: BorderRadius.circular(14),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Приблизить',
                        onPressed: () => _zoom(1.35),
                        icon: const Icon(Icons.add),
                      ),
                      IconButton(
                        tooltip: 'Отдалить',
                        onPressed: () => _zoom(1 / 1.35),
                        icon: const Icon(Icons.remove),
                      ),
                      for (final direction in [-1, 1])
                        IconButton(
                          tooltip: direction < 0
                              ? 'Повернуть влево'
                              : 'Повернуть вправо',
                          onPressed: () => _rotate(direction * math.pi / 12),
                          icon: Icon(
                            direction < 0
                                ? Icons.rotate_left
                                : Icons.rotate_right,
                          ),
                        ),
                      IconButton(
                        tooltip: 'Сбросить расположение',
                        onPressed: _resetLayout,
                        icon: const Icon(Icons.restart_alt),
                      ),
                      IconButton(
                        tooltip: 'Вся карта',
                        onPressed: _fit,
                        icon: const Icon(Icons.fit_screen),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
