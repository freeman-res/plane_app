import '../../mobile/android_ui.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../tasks/task.dart';
import 'graph_model.dart';
import 'graph_canvas.dart';
import 'graph_positions.dart';
import 'graph_link_dialog.dart';

class GraphPage extends StatefulWidget {
  const GraphPage({
    super.key,
    required this.api,
    required this.tasks,
    required this.onCreate,
    required this.onEdit,
    required this.onOpenNote,
    required this.onChanged,
    required this.onProject,
    this.onMenu,
    this.initialTask,
    this.positions,
  });
  final ApiClient api;
  final GraphPositions? positions;
  final List<Task> tasks;
  final int? initialTask;
  final VoidCallback? onMenu;
  final Future<void> Function(Task?, int?) onCreate;
  final Future<void> Function(Task) onEdit;
  final Future<void> Function(int) onOpenNote;
  final ValueChanged<int> onProject;
  final Future<void> Function() onChanged;
  @override
  State<GraphPage> createState() => _GraphPageState();
}

class _GraphPageState extends State<GraphPage> {
  bool _focusMode = false;
  bool _tools = false;
  TaskGraph? graph;
  String? selected, root, history, error;
  int? project;
  int depth = 1, request = 0;
  bool hierarchy = false, tree = false, linking = false, busy = false;
  String mode = 'all';
  final kinds = {'t', 'n', 'p'};
  final collapsed = <String>{};
  bool get live => history == null;
  Task? taskOf(Vertex v) => widget.tasks.where((t) => t.id == v.id).firstOrNull;
  @override
  void initState() {
    super.initState();
    if (widget.initialTask != null) selected = root = 't${widget.initialTask}';
    _load();
  }

  @override
  void didUpdateWidget(GraphPage old) {
    super.didUpdateWidget(old);
    if (old.initialTask != widget.initialTask) {
      _reset();
      history = null;
      selected = root = widget.initialTask == null
          ? null
          : 't${widget.initialTask}';
      graph = null;
      _load();
    } else if (live && old.tasks != widget.tasks && !busy) {
      _load();
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _load() async {
    final token = ++request;
    try {
      final data = TaskGraph(
        await widget.api.getGraph(day: history, project: project),
      );
      if (!mounted || token != request) return;
      setState(() {
        graph = data;
        error = null;
        if (!data.nodes.containsKey(selected)) selected = null;
        if (!data.nodes.containsKey(root)) root = null;
        if (!data.nodes.containsKey('p$project')) project = null;
      });
    } catch (e) {
      if (mounted && token == request) setState(() => error = e.toString());
    }
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool refresh = false,
  }) async {
    if (busy || !live) return;
    setState(() => busy = true);
    try {
      await action();
      if (mounted && refresh) await widget.onChanged();
      if (mounted) await _load();
    } catch (e) {
      if (mounted) _message(e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _open(String key) async {
    final v = graph!.nodes[key]!;
    if (!live) {
      setState(() => selected = key);
      return;
    }
    if (v.kind == 'p') {
      widget.onProject(v.id);
      return;
    }
    if (v.kind == 'n') {
      await _run(() => widget.onOpenNote(v.id));
      return;
    }
    final task = taskOf(v);
    if (task != null) await _run(() => widget.onEdit(task));
  }

  Future<void> _moveToProject(Vertex task, Vertex destination) async {
    if (busy || !live || task.project == destination.id) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Переместить задачу в проект?'),
        content: Text('«${task.title}» → «${destination.title}»'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Переместить'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _run(() async {
      await widget.api.moveTaskToProject(task.id, destination.id);
      if (!mounted) return;
      setState(() {
        if (project != null) project = destination.id;
        selected = task.key;
        linking = false;
      });
      _message('Задача перенесена в «${destination.title}»');
    }, refresh: true);
  }

  Future<void> _connect(String key, [String? other]) async {
    final a = graph!.nodes[key]!, b = graph!.nodes[other];
    if (!live || busy) return;
    if (a.task && b?.kind == 'p') {
      await _moveToProject(a, b!);
      return;
    }
    if (a.kind == 'p' || b?.kind == 'p' || (a.kind == 'n' && b?.kind == 'n')) {
      _message(
        'Перетащите задачу на проект или выберите две задачи либо задачу и заметку.',
      );
      return;
    }
    final result = await showDialog<(Vertex, String)>(
      context: context,
      builder: (_) => GraphLinkDialog(graph: graph!, from: a, to: b),
    );
    if (!mounted || result == null) return;
    final (v, kind) = result;
    await _run(() async {
      switch (kind) {
        case 'child':
          await widget.api.setParent(a.id, v.id);
        case 'note':
          await widget.api.linkNoteTask(
            a.task ? v.id : a.id,
            a.task ? a.id : v.id,
          );
        case 'depends':
          await widget.api.connectTasks(v.id, a.id, kind);
        default:
          await widget.api.connectTasks(a.id, v.id, kind);
      }
      if (mounted)
        setState(() {
          selected = a.key;
          linking = false;
        });
    }, refresh: kind == 'child');
  }

  Future<void> _detach(Edge e) async {
    final g = graph!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Убрать связь?'),
        content: Text(
          '«${g.nodes[e.a]!.title}» и «${g.nodes[e.b]!.title}» останутся в приложении.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Назад'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Убрать связь'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _run(() async {
      if (e.type == 'child') {
        await widget.api.setParent(g.nodes[e.b]!.id, null);
      } else if (e.type == 'note') {
        await widget.api.unlinkNoteTask(g.nodes[e.b]!.id, g.nodes[e.a]!.id);
      } else {
        await widget.api.disconnectTasks(e.id!);
      }
    }, refresh: e.type == 'child');
  }

  void _reset() {
    root = null;
    mode = 'all';
    project = null;
    linking = false;
    kinds.addAll(['p', 'n', 't']);
    collapsed.clear();
  }

  Future<void> _search() async {
    var query = '';
    final g = graph!;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, change) {
          final list = g.nodes.values
              .where(
                (v) => ('${v.title} #${v.id}').toLowerCase().contains(query),
              )
              .toList();
          return AlertDialog(
            scrollable: true,
            title: const Text('Поиск по карте'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Название или #номер',
                    ),
                    onChanged: (s) =>
                        change(() => query = s.trim().toLowerCase()),
                  ),
                  SizedBox(
                    height: 280,
                    child: ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final v = list[i];
                        return ListTile(
                          leading: Icon(Icons.circle, color: v.color, size: 14),
                          title: Text(v.title),
                          subtitle: Text('${v.label} #${v.id}'),
                          onTap: () => Navigator.pop(context, v.key),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Закрыть'),
              ),
            ],
          );
        },
      ),
    );
    if (mounted && result != null) {
      final reload = project != null;
      setState(() {
        _reset();
        tree = false;
        root = selected = result;
      });
      if (reload) await _load();
    }
  }

  Future<void> _date() async {
    final g = graph!;
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(g.day),
      firstDate: DateTime.parse(g.first),
      lastDate: DateTime.parse(g.today),
      helpText: 'История карты с ${g.first}',
    );
    if (day == null || !mounted) return;
    final iso = day.toIso8601String().substring(0, 10);
    _changeDate(iso == g.today ? null : iso);
  }

  void _changeDate(String? date) {
    setState(() {
      _reset();
      selected = null;
      history = date;
      graph = null;
      error = null;
    });
    _load();
  }

  Set<String> _visible(TaskGraph g) {
    if (mode == 'critical') return g.critical.toSet();
    if (mode == 'blocked')
      return {
        for (final e in g.edges)
          if (e.type == 'blocks' &&
              g.blocked.contains(e.b) &&
              !g.nodes[e.a]!.done) ...[
            e.a,
            e.b,
          ],
      };
    if (tree && g.nodes[root]?.task == true) return g.branch(root!);
    final keys = root == null ? g.nodes.keys.toSet() : g.nearby(root!, depth);
    if (project != null) {
      final included = <String>{
        for (final edge in g.edges)
          if (edge.type == 'depends' || edge.type == 'blocks') ...[
            if (g.nodes[edge.a]!.project == project) edge.b,
            if (g.nodes[edge.b]!.project == project) edge.a,
          ],
        for (final e in g.edges)
          if (e.type == 'note' && g.nodes[e.a]!.project == project) e.b,
      };
      keys.removeWhere(
        (k) => g.nodes[k]!.project != project && !included.contains(k),
      );
    }
    keys.removeWhere((k) => !kinds.contains(g.nodes[k]!.kind));
    return keys;
  }

  Widget _tree(TaskGraph g, Set<String> visible) {
    final list = g.tree(visible, collapsed);
    if (list.isEmpty)
      return const Center(child: Text('Нет задач для этого фильтра'));
    return ListView.builder(
      itemCount: list.length,
      padding: const EdgeInsets.symmetric(vertical: 10),
      itemBuilder: (context, index) {
        final (key, level) = list[index];
        final v = g.nodes[key]!;
        final (done, total) = g.progress[key]!;
        final task = taskOf(v);
        return Padding(
          padding: EdgeInsets.only(left: math.min(level, 5) * 14.0),
          child: ListTile(
            selected: selected == key,
            selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
            contentPadding: const EdgeInsets.symmetric(horizontal: 6),
            leading: total == 0
                ? const SizedBox(
                    width: 40,
                    child: Icon(Icons.subdirectory_arrow_right, size: 18),
                  )
                : IconButton(
                    tooltip: collapsed.contains(key) ? 'Раскрыть' : 'Свернуть',
                    onPressed: () => setState(() {
                      if (!collapsed.add(key)) collapsed.remove(key);
                    }),
                    icon: Icon(
                      collapsed.contains(key)
                          ? Icons.chevron_right
                          : Icons.expand_more,
                    ),
                  ),
            title: Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                if (level > 0) 'Уровень ${level + 1}',
                if (total > 0) '$done из $total',
                if (g.blocked.contains(key)) 'Заблокирована',
                if (v.done) 'Готово',
                if (!v.done && total == 0)
                  v.status == 'todo' ? 'Сделать' : 'В работе',
              ].join(' · '),
            ),
            onTap: () => setState(() => selected = key),
            trailing: live && task != null
                ? IconButton(
                    tooltip: 'Добавить подзадачу',
                    onPressed: () =>
                        _run(() => widget.onCreate(task, task.projectId)),
                    icon: const Icon(Icons.add),
                  )
                : null,
          ),
        );
      },
    );
  }

  Widget _details(TaskGraph g, Vertex v) {
    final task = v.task ? taskOf(v) : null;
    final (done, total) = g.progress[v.key] ?? (0, 0);
    final links = g.adjacent[v.key]!;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 16),
        children: [
          Row(
            children: [
              Icon(Icons.circle, size: 12, color: v.color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  [
                    '${v.label} #${v.id}',
                    if (v.task)
                      g.nodes['p${v.project}']?.title ?? 'Без проекта',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              IconButton(
                tooltip: 'Закрыть',
                onPressed: () => setState(() => selected = null),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(v.title, style: Theme.of(context).textTheme.titleLarge),
          if (g.blocked.contains(v.key))
            Text(
              'Заблокирована',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (v.task)
            Text(switch (v.status) {
              'done' => 'Готово',
              'in_progress' => 'В работе',
              _ => 'Сделать',
            }),
          if (total > 0) ...[
            const SizedBox(height: 10),
            Text('Подзадачи · $done из $total'),
            const SizedBox(height: 5),
            LinearProgressIndicator(value: done / total),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              if (live)
                FilledButton.tonal(
                  onPressed: () => _open(v.key),
                  child: const Text('Открыть'),
                ),
              if (live && v.kind != 'p')
                OutlinedButton(
                  onPressed: () => _connect(v.key),
                  child: const Text('Связать'),
                ),
              if (live && task != null)
                TextButton.icon(
                  icon: const Icon(Icons.add, size: 18),
                  onPressed: () =>
                      _run(() => widget.onCreate(task, task.projectId)),
                  label: const Text('Подзадача'),
                ),
              TextButton.icon(
                icon: const Icon(Icons.hub_outlined, size: 17),
                onPressed: () {
                  final reload = project != null;
                  setState(() {
                    _reset();
                    root = v.key;
                    tree = false;
                  });
                  if (reload) _load();
                },
                label: const Text('Окружение'),
              ),
            ],
          ),
          const Divider(),
          Text(
            'Связи · ${links.length}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final e in links)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                g.nodes[e.other(v.key)]!.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  e.label(v.key),
                  if (g.nodes[e.other(v.key)]!.task)
                    g.nodes['p${g.nodes[e.other(v.key)]!.project}']?.title ??
                        'Без проекта',
                ].join(' · '),
              ),
              onTap: () => setState(() {
                selected = e.other(v.key);
                if (root != null) root = selected;
              }),
              trailing: live && e.type != 'project'
                  ? IconButton(
                      tooltip: 'Убрать связь',
                      onPressed: () => _detach(e),
                      icon: const Icon(Icons.link_off, size: 18),
                    )
                  : null,
            ),
        ],
      ),
    );
  }

  Widget _filters(TaskGraph g) => PopupMenuButton<String>(
    tooltip: 'Фильтры и анализ',
    icon: const Icon(Icons.tune),
    onSelected: (s) {
      final old = project;
      setState(() {
        selected = null;
        if (s == 'reset') {
          _reset();
        } else if (s == 'blocked' || s == 'critical') {
          mode = s;
          root = null;
          tree = false;
          linking = false;
          if (s == 'blocked') project = null;
        } else if (s.startsWith('project:')) {
          _reset();
          project = int.tryParse(s.substring(8));
        } else {
          mode = 'all';
          if (!kinds.add(s) && kinds.length > 1) kinds.remove(s);
        }
      });
      if (project != old) _load();
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'reset', child: Text('Показать всё')),
      const PopupMenuItem(value: 'critical', child: Text('Критический путь')),
      PopupMenuItem(
        value: 'blocked',
        child: Text('Блокировки · ${g.blocked.length}'),
      ),
      const PopupMenuDivider(),
      for (final item in {
        'p': 'Проекты',
        't': 'Задачи',
        'n': 'Заметки',
      }.entries)
        CheckedPopupMenuItem(
          value: item.key,
          checked: kinds.contains(item.key),
          child: Text(item.value),
        ),
      const PopupMenuDivider(),
      for (final v in g.nodes.values.where((v) => v.kind == 'p'))
        CheckedPopupMenuItem(
          value: 'project:${v.id}',
          checked: project == v.id,
          child: Text(v.title),
        ),
    ],
  );

  void _legend() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Как читать карту'),
        content: const SizedBox(
          width: 410,
          child: Text(
            'Лаймовая папка — проект, круг — задача, золотой квадрат — заметка. Выбранный узел подсвечен лаймовым. Красная обводка отмечает просрочку или блокировку.\n\n'
            'Серая линия ведёт к проекту, зелёная — к подзадаче, пунктир означает обычную связь. Синяя стрелка идёт от предшественника к следующей задаче, красная означает обязательную блокировку.\n\n'
            'Фильтр проекта сохраняет прямые зависимости и блокировки из других проектов. «Схема» выстраивает ветки слева направо. Кнопки поворота вращают карту на 15°. Перетаскивайте узлы и фон. Двойное нажатие открывает карточку. В режиме цепочки перетащите один узел на другой для создания связи. Чтобы сменить проект, перетащите задачу на папку в обычном режиме и подтвердите перенос. В обычном режиме папка двигается вместе с видимыми задачами и заметками проекта.\n\n'
            'Критический путь — самая длинная по плановому времени цепочка незавершённых зависимых задач. Для задач без времени считается весь срок в днях, без срока — один день.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = graph;
    final v = g?.nodes[selected];
    final visible = g == null ? <String>{} : _visible(g);
    final narrow = MediaQuery.sizeOf(context).width < 850;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (androidUI && _focusMode)
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: 'Вернуть панели',
              onPressed: () => setState(() => _focusMode = false),
              icon: const Icon(Icons.fullscreen_exit),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 6),
            child: Row(
              children: [
                if (widget.onMenu != null)
                  IconButton(
                    tooltip: 'Меню',
                    onPressed: widget.onMenu,
                    icon: const Icon(Icons.menu),
                  ),
                Expanded(
                  child: Text(
                    'Карта связей',
                    style: narrow
                        ? Theme.of(context).textTheme.titleLarge
                        : Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                if (g != null)
                  IconButton(
                    tooltip: 'Поиск',
                    onPressed: _search,
                    icon: const Icon(Icons.search),
                  ),
                if (g != null) _filters(g),

                IconButton(
                  tooltip: 'Как читать карту',
                  onPressed: _legend,
                  icon: const Icon(Icons.help_outline),
                ),
              ],
            ),
          ),
        if (error != null)
          ListTile(
            title: Text(error!),
            trailing: TextButton(
              onPressed: _load,
              child: const Text('Повторить'),
            ),
          ),
        if (g == null && error == null) const LinearProgressIndicator(),
        if (g != null) ...[
          if (!androidUI || !_focusMode) ...[
            if (androidUI)
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        isExpanded: true,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        value: tree
                            ? 2
                            : hierarchy
                            ? 1
                            : 0,
                        items: const [
                          DropdownMenuItem(value: 0, child: Text('Граф')),
                          DropdownMenuItem(value: 1, child: Text('Схема')),
                          DropdownMenuItem(value: 2, child: Text('Дерево')),
                        ],
                        onChanged: (v) => setState(() {
                          tree = v == 2;
                          hierarchy = v == 1;
                          if (tree) {
                            linking = false;
                            kinds.add('t');
                          }
                        }),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Инструменты карты',
                    isSelected: _tools,
                    onPressed: () => setState(() => _tools = !_tools),
                    icon: const Icon(Icons.build_outlined),
                  ),
                  IconButton(
                    tooltip: 'Скрыть панели',
                    onPressed: () => setState(() => _focusMode = true),
                    icon: const Icon(Icons.fullscreen),
                  ),
                ],
              ),
            if (!androidUI || _tools)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    if (!androidUI) ...[
                      ChoiceChip(
                        label: const Text('Граф'),
                        selected: !tree && !hierarchy,
                        onSelected: (_) => setState(() {
                          tree = false;
                          hierarchy = false;
                        }),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Схема'),
                        selected: !tree && hierarchy,
                        onSelected: (_) => setState(() {
                          tree = false;
                          hierarchy = true;
                        }),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Дерево'),
                        selected: tree,
                        onSelected: (_) => setState(() {
                          tree = true;
                          linking = false;
                          kinds.add('t');
                        }),
                      ),
                    ],
                    if (live && !tree)
                      IconButton(
                        tooltip: 'Создание связей перетаскиванием',
                        isSelected: linking,
                        onPressed: () => setState(() => linking = !linking),
                        icon: const Icon(Icons.link),
                      ),
                    IconButton(
                      tooltip: 'История по дням',
                      onPressed: _date,
                      icon: const Icon(Icons.history),
                    ),
                    if (!live)
                      InputChip(
                        label: Text(history!),
                        onDeleted: () => _changeDate(null),
                      ),
                    if (root != null && !(tree && g.nodes[root]?.task == true))
                      DropdownButton<int>(
                        value: depth,
                        items: [
                          for (final n in [1, 2, 3, 4, 5])
                            DropdownMenuItem(
                              value: n,
                              child: Text('Глубина $n'),
                            ),
                        ],
                        onChanged: (d) => setState(() => depth = d!),
                      ),
                    if (root != null ||
                        project != null ||
                        mode != 'all' ||
                        kinds.length != 3)
                      TextButton.icon(
                        icon: const Icon(Icons.close, size: 16),
                        label: Text(
                          project == null
                              ? 'Вся карта'
                              : g.nodes['p$project']?.title ?? 'Все проекты',
                        ),
                        onPressed: () {
                          setState(() {
                            selected = null;
                            _reset();
                          });
                          _load();
                        },
                      ),
                    if (live)
                      TextButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text('Задача'),
                        onPressed: () =>
                            _run(() => widget.onCreate(null, project)),
                      ),
                    IconButton(
                      tooltip: 'Обновить',
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
              ),
          ],
          if (!androidUI || !_focusMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: Text(
                linking
                    ? 'Перетащите задачу на другую задачу или заметку'
                    : mode == 'critical'
                    ? 'Критический путь · ${g.critical.length} задач · ${g.minutes ~/ 60} ч ${g.minutes % 60} мин'
                    : mode == 'blocked'
                    ? 'Блокировки · ${g.blocked.length} задач ожидают выполнения других'
                    : root != null
                    ? '${tree && g.nodes[root]?.task == true ? 'Ветка' : 'Окружение'} · ${g.nodes[root]?.title}'
                    : '${visible.length} узлов · ${g.edges.where((e) => visible.contains(e.a) && visible.contains(e.b)).length} связей${live ? "" : " · Только просмотр"}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (busy) const LinearProgressIndicator(minHeight: 2),
          const Divider(height: 1),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final compact = narrow || box.maxWidth < 700;
                final area = visible.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text(
                            mode == 'critical'
                                ? 'Нет цепочек незавершённых задач'
                                : mode == 'blocked'
                                ? 'Нет заблокированных задач'
                                : g.nodes.isEmpty
                                ? 'Создайте задачу, проект или заметку, чтобы начать карту.'
                                : 'По фильтру ничего не найдено',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : tree
                    ? _tree(g, visible)
                    : GraphCanvas(
                        positions: live ? widget.positions : null,
                        allowAssignment: live && !busy,
                        graph: g,
                        hierarchy: hierarchy,
                        visible: visible,
                        selected: selected,
                        onPick: (key) => setState(() => selected = key),
                        onOpen: _open,
                        onConnect: _connect,
                        linking: linking,
                        showPath: mode == 'critical',
                      );
                if (compact)
                  return Column(
                    children: [
                      Expanded(child: area),
                      if (v != null)
                        SizedBox(
                          height: math.min(box.maxHeight * .49, 300),
                          child: _details(g, v),
                        ),
                    ],
                  );
                return Row(
                  children: [
                    Expanded(child: area),
                    if (v != null) ...[
                      const VerticalDivider(width: 1),
                      SizedBox(width: 290, child: _details(g, v)),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}
