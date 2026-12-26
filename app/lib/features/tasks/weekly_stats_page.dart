import '../../mobile/android_ui.dart';

import 'package:material_ui/material_ui.dart';

import '../../ui/app_theme.dart';
import 'task.dart';
import '../projects/project.dart';

/// Deadlines and actual completions can fall in different weeks.
class WeeklyStatsPage extends StatefulWidget {
  const WeeklyStatsPage({
    super.key,
    required this.tasks,
    this.projectId,
    this.onOpenTask,
    this.onDeleteTask,
    this.onMenu,
    required this.projects,
    this.onCreateTask,
  });

  final List<Task> tasks;
  final List<Project> projects;
  final VoidCallback? onCreateTask;
  final int? projectId;
  final ValueChanged<Task>? onOpenTask;
  final ValueChanged<Task>? onDeleteTask;
  final VoidCallback? onMenu;

  @override
  State<WeeklyStatsPage> createState() => _WeeklyStatsPageState();
}

class _WeeklyStatsPageState extends State<WeeklyStatsPage> {
  DateTime _week = DateUtils.dateOnly(DateTime.now());
  DateTime _selectedDay = DateUtils.dateOnly(DateTime.now());
  static const _days = [
    'Понедельник',
    'Вторник',
    'Среда',
    'Четверг',
    'Пятница',
    'Суббота',
    'Воскресенье',
  ];

  String _date(DateTime day) =>
      '${day.day.toString().padLeft(2, '0')}.'
      '${day.month.toString().padLeft(2, '0')}';

  List<Task> _tasksOn(DateTime day) => widget.tasks.where((task) {
    if (widget.projectId == -1 && task.projectId != null) return false;
    if (widget.projectId != null &&
        widget.projectId != -1 &&
        task.projectId != widget.projectId)
      return false;
    final date =
        DateTime.tryParse(task.deadline ?? '') ??
        DateTime.tryParse(task.startDate ?? '');
    return date != null && DateUtils.isSameDay(date, day);
  }).toList()..sort((a, b) => a.title.compareTo(b.title));

  String _project(Task task) {
    if (task.projectId == null) return 'Без проекта';
    for (final item in widget.projects) {
      if (item.id == task.projectId) return item.name;
    }
    return 'Проект #' + task.projectId.toString();
  }

  Widget? _deleteButton(Task task) => widget.onDeleteTask == null ? null : IconButton(
    tooltip: 'В корзину · ${task.title}',
    icon: const Icon(Icons.delete_outline),
    onPressed: () => widget.onDeleteTask!(task),
  );

  void _moveWeek(int delta) => setState(() {
    _week = _week.add(Duration(days: delta * 7));
    _selectedDay = _selectedDay.add(Duration(days: delta * 7));
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final start = _week.subtract(Duration(days: _week.weekday - 1));
    final end = start.add(const Duration(days: 6));
    final days = List.generate(7, (i) => start.add(Duration(days: i)));
    final tasks = [for (final day in days) ..._tasksOn(day)];
    final selected = _tasksOn(_selectedDay);
    final completed = widget.tasks.where((task) {
      final time = task.completedAt;
      if (!task.isDone || time == null) return false;
      if (widget.projectId != null &&
          (task.projectId ?? -1) != widget.projectId)
        return false;
      return days.any((day) => DateUtils.isSameDay(time, day));
    }).length;
    if (androidUI) {
      final late = tasks
          .where((task) => task.isOverdue && !task.isDone)
          .toList();
      Widget tile(Task task) => Card(
        child: ListTile(
          leading: Icon(
            task.isDone ? Icons.check_circle_outline : Icons.circle_outlined,
            color: task.isOverdue ? _overdueColor(context) : scheme.primary,
          ),
          title: Text(task.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            [_project(task), if (task.deadlineClock != null) 'до ${task.deadlineClock}', if (task.isOverdue) 'Просрочено'].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: _deleteButton(task),
          onTap: widget.onOpenTask == null
              ? null
              : () => widget.onOpenTask!(task),
        ),
      );
      return ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        children: [
          MobileHeader(
            'Сводка недели',
            menu: widget.onMenu,
            actions: [
              IconButton.filled(
                tooltip: 'Добавить задачу',
                onPressed: widget.onCreateTask,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Предыдущая неделя',
                onPressed: () => _moveWeek(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  '${_date(start)} – ${_date(end)}',
                  textAlign: TextAlign.center,
                ),
              ),
              IconButton(
                tooltip: 'Следующая неделя',
                onPressed: () => _moveWeek(1),
                icon: const Icon(Icons.chevron_right),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _selectedDay = _week = DateUtils.dateOnly(DateTime.now());
                }),
                child: const Text('Сегодня'),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(child: MobileMetric('На неделе', tasks.length)),
              Expanded(child: MobileMetric('Готово', completed)),
              Expanded(
                child: MobileMetric('Просрочено', late.length, alert: true),
              ),
            ],
          ),
          const SizedBox(height: 14),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: (d) {
              final speed = d.primaryVelocity ?? 0;
              if (speed.abs() > 120) _moveWeek(speed < 0 ? 1 : -1);
            },
            child: Row(
              children: [
                for (final day in days)
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final chosen = DateUtils.isSameDay(day, _selectedDay);
                        final today = DateUtils.isSameDay(day, DateTime.now());
                        final events = _tasksOn(day);
                        return Semantics(
                          selected: chosen,
                          button: true,
                          label:
                              '${_days[day.weekday - 1]}, ${taskCount(events.length)}',
                          child: InkWell(
                            onTap: () => setState(() => _selectedDay = day),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 1),
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                color: chosen
                                    ? scheme.primary.withValues(alpha: .15)
                                    : scheme.surfaceContainerLow,
                                border: Border.all(
                                  color: chosen
                                      ? scheme.primary
                                      : Colors.transparent,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    const [
                                      'Пн',
                                      'Вт',
                                      'Ср',
                                      'Чт',
                                      'Пт',
                                      'Сб',
                                      'Вс',
                                    ][day.weekday - 1],
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    '${day.day}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: today
                                          ? scheme.primary
                                          : scheme.onSurface,
                                    ),
                                  ),
                                  Text(
                                    events.isEmpty ? '–' : '${events.length}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: events.any((e) => e.isOverdue)
                                          ? scheme.error
                                          : scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            '${_days[_selectedDay.weekday - 1]}, ${_date(_selectedDay)} · ${taskCount(selected.length)}',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (selected.isEmpty)
            const ListTile(title: Text('На этот день задач нет')),
          for (final task in selected) tile(task),
          if (late.isNotEmpty)
            ExpansionTile(
              title: Text(
                'Просрочено за неделю · ${late.length}',
                style: TextStyle(color: scheme.error),
              ),
              children: late.map(tile).toList(),
            ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (widget.onMenu != null)
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              onPressed: widget.onMenu,
              tooltip: 'Меню',
              icon: const Icon(Icons.menu_rounded),
            ),
          ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1600),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Сводка недели',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontSize: 40,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.2,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Сегодня, завтра и следующие дни — задачи всех проектов',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                    onPressed: () => _moveWeek(-1),
                    tooltip: 'Предыдущая неделя',
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text(
                    _date(start) + ' — ' + _date(end),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  IconButton(
                    onPressed: () => _moveWeek(1),
                    tooltip: 'Следующая неделя',
                    icon: const Icon(Icons.chevron_right),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _week = DateUtils.dateOnly(DateTime.now());
                      _selectedDay = _week;
                    }),
                    child: const Text(
                      'Сегодня',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (widget.onCreateTask != null)
                    FilledButton.icon(
                      onPressed: widget.onCreateTask,
                      icon: const Icon(Icons.add),
                      label: const Text(
                        'Добавить задачу',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 52),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 14.0;
                  final width = constraints.maxWidth;
                  final columns = width < 390 ? 1 : 3;
                  final cardWidth = ((width - (columns - 1) * gap) / columns)
                      .clamp(0.0, 260.0);
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      _metric(
                        context,
                        'На неделе',
                        tasks.length.toString(),
                        Icons.event_note_rounded,
                        cardWidth,
                      ),
                      _metric(
                        context,
                        'Выполнено',
                        completed.toString(),
                        Icons.task_alt_rounded,
                        cardWidth,
                      ),
                      _metric(
                        context,
                        'Просрочено',
                        tasks.where((t) => t.isOverdue).length.toString(),
                        Icons.schedule_rounded,
                        cardWidth,
                        overdue: true,
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 26),
              LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 14.0;
                  final width = constraints.maxWidth;
                  final columns = width < 500
                      ? 1
                      : width < 760
                      ? 2
                      : width < 980
                      ? 3
                      : 4;
                  final cardWidth = (width - (columns - 1) * gap) / columns;
                  // Each row has a common height, including empty days.
                  return Column(
                    children: [
                      for (var first = 0; first < days.length; first += columns)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 20),
                          child: IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (
                                  var i = first;
                                  i < first + columns && i < days.length;
                                  i++
                                ) ...[
                                  if (i > first) const SizedBox(width: gap),
                                  SizedBox(
                                    width: cardWidth,
                                    child: _dayCard(context, days[i], _days[i]),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 22),
              Text(
                _days[_selectedDay.weekday - 1] +
                    ', ' +
                    _date(_selectedDay) +
                    ' · ' +
                    selected.length.toString() +
                    ' задач',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              if (selected.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'На этот день задач нет',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                )
              else
                for (final task in selected)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 8,
                        ),
                        title: Text(
                          task.title,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: task.isOverdue
                                ? _overdueColor(context)
                                : scheme.onSurface,
                          ),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _project(task),
                              style: TextStyle(color: scheme.primary),
                            ),
                            Text(
                              task.deadline == null
                                  ? 'Начало: ' + (task.startDate ?? '')
                                  : 'Дедлайн: ' +
                                        task.deadline! +
                                        (task.deadlineClock == null ? '' : ' до ${task.deadlineClock}') +
                                        (task.isOverdue ? ' · просрочено' : ''),
                              style: TextStyle(
                                color: task.isOverdue
                                    ? _overdueColor(context)
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                            if (task.description.trim().isNotEmpty)
                              Text(
                                task.description.trim(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                        trailing: _deleteButton(task) ?? const Icon(Icons.chevron_right_rounded),
                        onTap: widget.onOpenTask == null
                            ? null
                            : () => widget.onOpenTask!(task),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  Color _overdueColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFFF8196)
      : const Color(0xFFB73548);

  Widget _dayCard(BuildContext context, DateTime day, String name) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final tasks = _tasksOn(day);
    final today = DateUtils.isSameDay(day, DateTime.now());
    final selected = DateUtils.isSameDay(day, _selectedDay);
    final background = today
        ? (dark ? const Color(0xFF223019) : const Color(0xFFE9F4D9))
        : scheme.surface;
    final border = today
        ? (dark ? AppTheme.lime : scheme.primary)
        : selected
        ? scheme.primary
        : scheme.outlineVariant;
    final foreground = scheme.onSurface;

    return Card(
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border, width: today ? 1.8 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _selectedDay = day),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 164),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$name, ${_date(day)}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: foreground,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: tasks.isEmpty
                          ? (dark
                                ? const Color(0xFF343E36)
                                : scheme.surfaceContainerHighest)
                          : AppTheme.lime,
                      child: Text(
                        '${tasks.length}',
                        style: TextStyle(
                          color: tasks.isEmpty
                              ? scheme.onSurfaceVariant
                              : AppTheme.ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (tasks.isEmpty)
                  Text(
                    'Задач нет',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                for (final task in tasks.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      '• ${task.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: task.isOverdue
                            ? _overdueColor(context)
                            : foreground,
                      ),
                    ),
                  ),
                if (tasks.length > 3)
                  Text(
                    'И ещё ${tasks.length - 3}',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                if (tasks.isNotEmpty) ...[
                  const Spacer(),
                  const SizedBox(height: 12),
                  Text(
                    'Показать задачи →',
                    style: TextStyle(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _metric(
    BuildContext context,
    String label,
    String value,
    IconData icon,
    double width, {
    bool overdue = false,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = overdue ? _overdueColor(context) : scheme.primary;
    return SizedBox(
      width: width,
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 28, color: accent),
              const SizedBox(height: 16),
              Text(
                value,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontSize: 40,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  color: overdue ? accent : scheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontSize: 15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
