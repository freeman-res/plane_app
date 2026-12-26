import '../../mobile/android_ui.dart';

import 'package:material_ui/material_ui.dart';

import '../projects/project.dart';
import 'task.dart';

class MonthlyAnalyticsPage extends StatefulWidget {
  const MonthlyAnalyticsPage({
    super.key,
    required this.tasks,
    required this.projects,
    required this.projectId,
    required this.onProjectChanged,
    required this.onOpenTask,
    this.onMenu,
  });

  final List<Task> tasks;
  final List<Project> projects;
  final int? projectId;
  final ValueChanged<int?> onProjectChanged;
  final ValueChanged<Task> onOpenTask;
  final VoidCallback? onMenu;

  @override
  State<MonthlyAnalyticsPage> createState() => _MonthlyAnalyticsPageState();
}

class _MonthlyAnalyticsPageState extends State<MonthlyAnalyticsPage> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  static const _months = [
    'январь',
    'февраль',
    'март',
    'апрель',
    'май',
    'июнь',
    'июль',
    'август',
    'сентябрь',
    'октябрь',
    'ноябрь',
    'декабрь',
  ];

  String _projectName(int? id) {
    if (id == null) return 'Без проекта';
    for (final project in widget.projects) {
      if (project.id == id) return project.name;
    }
    return 'Проект #' + id.toString();
  }

  bool _inMonth(String? value) {
    final day = DateTime.tryParse(value ?? '');
    return day != null && day.year == _month.year && day.month == _month.month;
  }

  Widget _metric(
    BuildContext context,
    String label,
    int count,
    String hint,
    IconData icon,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 213,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: scheme.primary),
              const SizedBox(height: 8),
              Text(
                count.toString(),
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(
                hint,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scoped = widget.tasks
        .where(
          (task) =>
              widget.projectId == null || task.projectId == widget.projectId,
        )
        .toList();
    final created = scoped.where((task) => _inMonth(task.startDate)).toList();
    final due = scoped.where((task) => _inMonth(task.deadline)).toList()
      ..sort((a, b) => (a.deadline ?? '').compareTo(b.deadline ?? ''));
    final done = scoped
        .where(
          (task) =>
              task.isDone &&
              task.completedAt?.year == _month.year &&
              task.completedAt?.month == _month.month,
        )
        .length;
    final overdue = due.where((task) => task.isOverdue && !task.isDone).length;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final counts = List.generate(
      daysInMonth,
      (i) => due
          .where((task) => DateTime.parse(task.deadline!).day == i + 1)
          .length,
    );
    final maximum = counts.fold<int>(1, (a, b) => a > b ? a : b);
    final title = widget.projectId == null
        ? 'Аналитика за месяц'
        : 'Аналитика проекта: ' + _projectName(widget.projectId);
    final projectIds = due.map((task) => task.projectId).toSet().toList()
      ..sort((a, b) => _projectName(a).compareTo(_projectName(b)));

    return ListView(
      padding: androidUI
          ? const EdgeInsets.fromLTRB(12, 4, 12, 24)
          : const EdgeInsets.all(24),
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
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.headlineMedium),
              const SizedBox(height: 6),
              Text(
                'Показатели по задачам выбранного месяца',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                    onPressed: () => setState(
                      () => _month = DateTime(_month.year, _month.month - 1),
                    ),
                    tooltip: 'Предыдущий месяц',
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Text(
                    _months[_month.month - 1] + ' ' + _month.year.toString(),
                    style: theme.textTheme.titleLarge,
                  ),
                  IconButton(
                    onPressed: () => setState(
                      () => _month = DateTime(_month.year, _month.month + 1),
                    ),
                    tooltip: 'Следующий месяц',
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                  TextButton(
                    onPressed: () => setState(
                      () => _month = DateTime(
                        DateTime.now().year,
                        DateTime.now().month,
                      ),
                    ),
                    child: const Text('Текущий месяц'),
                  ),
                  SizedBox(
                    width: 260,
                    child: DropdownButtonFormField<int>(
                      key: ValueKey(widget.projectId),
                      initialValue: widget.projectId ?? 0,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Проект'),
                      items: [
                        const DropdownMenuItem(
                          value: 0,
                          child: Text('Все проекты'),
                        ),
                        for (final project in widget.projects)
                          DropdownMenuItem(
                            value: project.id,
                            child: Text(project.name),
                          ),
                      ],
                      onChanged: (id) =>
                          widget.onProjectChanged(id == 0 ? null : id),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (androidUI) ...[
                Row(
                  children: [
                    Expanded(child: MobileMetric('Создано', created.length)),
                    Expanded(child: MobileMetric('В плане', due.length)),
                  ],
                ),
                Row(
                  children: [
                    Expanded(child: MobileMetric('Готово', done)),
                    Expanded(
                      child: MobileMetric('Просрочено', overdue, alert: true),
                    ),
                  ],
                ),
              ] else
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _metric(
                      context,
                      'Создано',
                      created.length,
                      'Дата начала в этом месяце',
                      Icons.add_task_rounded,
                    ),
                    _metric(
                      context,
                      'Запланировано',
                      due.length,
                      'Дедлайн в этом месяце',
                      Icons.event_note_rounded,
                    ),
                    _metric(
                      context,
                      'Готово',
                      done,
                      'Завершено в этом месяце',
                      Icons.task_alt_rounded,
                    ),
                    _metric(
                      context,
                      'Просрочено',
                      overdue,
                      'Из задач с дедлайном в месяце',
                      Icons.warning_amber_rounded,
                    ),
                  ],
                ),
              if (scoped.any((task) => task.isDone && task.completedAt == null))
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'Старые задачи без даты завершения не входят в число выполненных за месяц.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              const SizedBox(height: 24),
              Text('Дедлайны по дням', style: theme.textTheme.titleLarge),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
                  final columns =
                      ((constraints.maxWidth + 7) /
                              ((androidUI ? 34 : 75) * scale + 7))
                          .floor()
                          .clamp(1, androidUI ? 7 : 10);
                  final cellWidth =
                      (constraints.maxWidth - (columns - 1) * 7) / columns;
                  return Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (var index = 0; index < counts.length; index++)
                        SizedBox(
                          width: cellWidth,
                          child: Tooltip(
                            message:
                                (index + 1).toString() +
                                ' ' +
                                _months[_month.month - 1] +
                                ': ' +
                                counts[index].toString() +
                                ' задач',
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 56),
                              decoration: BoxDecoration(
                                color: Color.lerp(
                                  scheme.surfaceContainerHighest,
                                  Color.alphaBlend(
                                    scheme.primary.withValues(alpha: .15),
                                    scheme.surface,
                                  ),
                                  counts[index] / maximum,
                                ),
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: scheme.outlineVariant,
                                ),
                              ),
                              padding: androidUI
                                  ? const EdgeInsets.symmetric(vertical: 8)
                                  : null,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    (index + 1).toString(),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    androidUI
                                        ? (counts[index] == 0
                                              ? '–'
                                              : counts[index].toString())
                                        : counts[index].toString() + ' задач',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (widget.projectId == null && projectIds.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text('По проектам', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                for (final id in projectIds)
                  Card(
                    child: ListTile(
                      title: Text(_projectName(id)),
                      trailing: androidUI
                          ? Text(
                              taskCount(
                                due
                                    .where((task) => task.projectId == id)
                                    .length,
                              ),
                            )
                          : Text(
                              due
                                      .where((task) => task.projectId == id)
                                      .length
                                      .toString() +
                                  ' задач',
                            ),
                      onTap: id == null
                          ? null
                          : () => widget.onProjectChanged(id),
                    ),
                  ),
              ],
              const SizedBox(height: 24),
              Text(
                'Задачи с дедлайном в месяце',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              if (due.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'Задач со сроком в этом месяце нет',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                )
              else
                for (final task in due)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        title: Text(task.title),
                        subtitle: Text(
                          _projectName(task.projectId) +
                              ' · ' +
                              (task.deadline ?? ''),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => widget.onOpenTask(task),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}
