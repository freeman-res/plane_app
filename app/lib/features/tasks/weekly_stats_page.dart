import 'package:material_ui/material_ui.dart';

import 'task.dart';
import '../projects/project.dart';

/// A weekly view of deadlines. Completion is measured among tasks due this week.
class WeeklyStatsPage extends StatefulWidget {
  const WeeklyStatsPage({super.key, required this.tasks, this.projectId, this.onOpenTask,
    this.onMenu, required this.projects, this.onCreateTask});

  final List<Task> tasks;
  final List<Project> projects;
  final VoidCallback? onCreateTask;
  final int? projectId;
  final ValueChanged<Task>? onOpenTask;
  final VoidCallback? onMenu;

  @override
  State<WeeklyStatsPage> createState() => _WeeklyStatsPageState();
}

class _WeeklyStatsPageState extends State<WeeklyStatsPage> {
  DateTime _week = DateUtils.dateOnly(DateTime.now());
  DateTime _selectedDay = DateUtils.dateOnly(DateTime.now());
  static const _days = ['Понедельник', 'Вторник', 'Среда', 'Четверг', 'Пятница', 'Суббота', 'Воскресенье'];

  String _date(DateTime day) => '${day.day.toString().padLeft(2, '0')}.'
      '${day.month.toString().padLeft(2, '0')}';

  List<Task> _tasksOn(DateTime day) => widget.tasks.where((task) {
    if (widget.projectId == -1 && task.projectId != null) return false;
    if (widget.projectId != null && widget.projectId != -1 &&
        task.projectId != widget.projectId) return false;
    final date = DateTime.tryParse(task.deadline ?? '') ??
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
    return ListView(padding: const EdgeInsets.all(24), children: [
      if (widget.onMenu != null)
        Align(alignment: Alignment.centerLeft, child: IconButton(
          onPressed: widget.onMenu, tooltip: 'Меню',
          icon: const Icon(Icons.menu_rounded))),
      ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1180),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Сводка недели', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 8),
          Text('Сегодня, завтра и следующие дни — задачи всех проектов',
            style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          Wrap(spacing: 10, runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center, children: [
              IconButton(onPressed: () => _moveWeek(-1),
                tooltip: 'Предыдущая неделя', icon: const Icon(Icons.chevron_left)),
              Text(_date(start) + ' — ' + _date(end),
                style: theme.textTheme.titleMedium),
              IconButton(onPressed: () => _moveWeek(1),
                tooltip: 'Следующая неделя', icon: const Icon(Icons.chevron_right)),
              TextButton(onPressed: () => setState(() {
                _week = DateUtils.dateOnly(DateTime.now());
                _selectedDay = _week;
              }), child: const Text('Сегодня')),
              if (widget.onCreateTask != null)
                FilledButton.icon(onPressed: widget.onCreateTask,
                  icon: const Icon(Icons.add), label: const Text('Добавить задачу')),
            ]),
          const SizedBox(height: 18),
          Wrap(spacing: 10, runSpacing: 10, children: [
            _metric(context, 'На неделе', tasks.length.toString(), Icons.event_note_rounded),
            _metric(context, 'Выполнено',
              tasks.where((t) => t.isDone).length.toString(), Icons.task_alt_rounded),
            _metric(context, 'Просрочено',
              tasks.where((t) => t.isOverdue).length.toString(), Icons.schedule_rounded),
          ]),
          const SizedBox(height: 20),
          LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth;
            final columns = width < 550 ? 1 : width < 900 ? 2 : 4;
            return Wrap(spacing: 10, runSpacing: 10, children: [
              for (var i = 0; i < days.length; i++)
                SizedBox(width: (width - (columns - 1) * 10) / columns,
                  child: _dayCard(context, days[i], _days[i])),
            ]);
          }),
          const SizedBox(height: 22),
          Text(_days[_selectedDay.weekday - 1] + ', ' + _date(_selectedDay) +
              ' · ' + selected.length.toString() + ' задач',
            style: theme.textTheme.titleLarge),
          const SizedBox(height: 10),
          if (selected.isEmpty)
            Card(child: Padding(padding: const EdgeInsets.all(20),
              child: Text('На этот день задач нет',
                style: TextStyle(color: scheme.onSurfaceVariant))))
          else for (final task in selected)
            Padding(padding: const EdgeInsets.only(bottom: 8),
              child: Card(child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                title: Text(task.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_project(task), style: TextStyle(color: scheme.primary)),
                  Text(task.deadline == null ? 'Начало: ' + (task.startDate ?? '')
                    : 'Дедлайн: ' + task.deadline! + (task.isOverdue ? ' · просрочено' : '')),
                  if (task.description.trim().isNotEmpty)
                    Text(task.description.trim(), maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                ]),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: widget.onOpenTask == null ? null : () => widget.onOpenTask!(task),
              ))),
        ])),
    ]);
  }

  Widget _dayCard(BuildContext context, DateTime day, String name) {
    final scheme = Theme.of(context).colorScheme;
    final tasks = _tasksOn(day);
    final selected = DateUtils.isSameDay(day, _selectedDay);
    return Card(color: selected ? scheme.primaryContainer : scheme.surface,
      child: InkWell(onTap: () => setState(() => _selectedDay = day),
        borderRadius: BorderRadius.circular(12),
        child: Padding(padding: const EdgeInsets.all(15),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(name + ', ' + _date(day),
                style: const TextStyle(fontWeight: FontWeight.w700))),
              CircleAvatar(radius: 15, backgroundColor: scheme.primary,
                child: Text(tasks.length.toString(),
                  style: TextStyle(color: scheme.onPrimary))),
            ]),
            const SizedBox(height: 10),
            if (tasks.isEmpty) Text('Задач нет',
              style: TextStyle(color: scheme.onSurfaceVariant)),
            for (final task in tasks.take(3))
              Text('• ' + task.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (tasks.length > 3)
              Text('И ещё ' + (tasks.length - 3).toString()),
            const SizedBox(height: 8),
            Text('Показать задачи →',
              style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600)),
          ]))));
  }

  Widget _metric(BuildContext context, String label, String value, IconData icon) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(width: 188, child: Card(child: Padding(
      padding: const EdgeInsets.all(16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: scheme.primary), const SizedBox(height: 14),
          Text(value, style: Theme.of(context).textTheme.headlineMedium),
          Text(label, style: TextStyle(color: scheme.onSurfaceVariant)),
        ]))));
  }
}
