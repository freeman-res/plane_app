import '../../mobile/android_ui.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../projects/project.dart';
import '../tasks/task.dart';
import '../tasks/timeline_period.dart';
import 'day_plan_chart.dart';
import 'calendar_import_dialog.dart';
import 'schedule_dialog.dart';
import 'occurrence_actions.dart';
import 'schedule_entry.dart';

class SchedulePage extends StatefulWidget {
  const SchedulePage({
    super.key,
    required this.api,
    required this.projects,
    required this.onChanged,
    required this.onShowCalendar,
    required this.tasks,
    required this.onTaskTap,
    required this.onCreateTask,
    this.showMenu = false,
    this.selectedProjectId,
    this.onlyWithoutProject = false,
  });

  final ApiClient api;
  final List<Project> projects;
  final VoidCallback onChanged;
  final VoidCallback onShowCalendar;
  final List<Task> tasks;
  final ValueChanged<Task> onTaskTap;
  final VoidCallback onCreateTask;
  final bool showMenu;
  final int? selectedProjectId;
  final bool onlyWithoutProject;

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  bool _dayView = androidUI;
  List<ScheduleEntry> _entries = [];
  TimelinePeriod? _period;
  DateTime _focusDate = DateUtils.dateOnly(DateTime.now());
  bool _monthView = false;
  bool _agendaMode = false;
  bool _showEntries = false;
  bool _includeLessons = true;
  int _rangeRequest = 0;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _period = null;
    });
    try {
      final entries = await widget.api.getSchedule();
      if (mounted) setState(() => _entries = entries);
      if (mounted) await _loadRange();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  DateTime get _firstDay => _monthView
      ? DateTime(_focusDate.year, _focusDate.month)
      : DateTime(
          _focusDate.year,
          _focusDate.month,
          _focusDate.day - _focusDate.weekday + 1,
        );

  DateTime get _lastDay => _monthView
      ? DateTime(_focusDate.year, _focusDate.month + 1, 0)
      : DateTime(_firstDay.year, _firstDay.month, _firstDay.day + 6);

  String _iso(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  Future<void> _loadRange() async {
    final request = ++_rangeRequest;
    final first = _firstDay;
    final last = _lastDay;
    final includeLessons = _includeLessons;
    setState(() {
      _loading = true;
      _error = null;
      _period = null;
    });
    try {
      final period = await widget.api.getTimeline(
        start: _iso(first),
        end: _iso(last),
        projectId: widget.selectedProjectId,
        includeSchedule: includeLessons,
      );
      if (mounted && request == _rangeRequest) {
        setState(() => _period = period);
      }
    } catch (error) {
      if (mounted && request == _rangeRequest) {
        setState(() => _error = error.toString());
      }
    } finally {
      if (mounted && request == _rangeRequest) {
        setState(() => _loading = false);
      }
    }
  }

  void _navigate(int step) {
    setState(
      () => _focusDate = _monthView
          ? DateTime(
              _focusDate.year,
              _focusDate.month + step,
              _focusDate.day.clamp(1, 28),
            )
          : DateTime(
              _focusDate.year,
              _focusDate.month,
              _focusDate.day + step * (_dayView ? 1 : 7),
            ),
    );
    _loadRange();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _focusDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() => _focusDate = picked);
    _loadRange();
  }

  void _editOccurrence(ScheduleOccurrence event) {
    for (final entry in _entries) {
      if (entry.id == event.scheduleId) {
        showOccurrenceActions(
          context,
          event,
          widget.api,
          _perform,
          editSeries: () => _edit(entry),
        );
        return;
      }
    }
    setState(() => _showEntries = true);
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) {
        await _load();
        widget.onChanged();
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit([ScheduleEntry? entry]) async {
    final draft = await showDialog<ScheduleDraft>(
      context: context,
      builder: (context) => ScheduleDialog(
        entry: entry,
        projects: widget.projects,
        projectId: widget.selectedProjectId,
        initialDate: entry == null ? _focusDate : null,
      ),
    );
    if (draft == null || !mounted) return;
    await _perform(() async {
      if (entry == null) {
        await widget.api.createSchedule(draft);
      } else {
        await widget.api.updateSchedule(entry.id, draft);
      }
    });
  }

  Future<void> _export(String kind) async {
    if (!Platform.isWindows) {
      setState(
        () => _error =
            'Сохранение из приложения пока доступно в Windows. '
            'Для других платформ откройте /calendar/export в браузере.',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final bytes = await widget.api.exportCalendar(
        kind: kind,
        projectId: widget.selectedProjectId,
        withoutProject: widget.onlyWithoutProject,
      );
      final home = Platform.environment['USERPROFILE'];
      if (home == null)
        throw const ApiException('Не найдена домашняя папка Windows.');
      final downloads = Directory('$home\\Downloads');
      if (!await downloads.exists()) await downloads.create();
      final name =
          'worknotes-$kind-${DateTime.now().millisecondsSinceEpoch}.ics';
      final file = File('${downloads.path}\\$name');
      await file.writeAsBytes(bytes, flush: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Календарь сохранён: ${file.path}')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _importCalendar() async {
    final result = await showDialog<Map<String, int>>(
      context: context,
      builder: (context) => CalendarImportDialog(api: widget.api),
    );
    if (result == null || !mounted) return;
    await _load();
    widget.onChanged();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Импортировано: задач ${result['tasks'] ?? 0}, '
          'занятий ${result['schedule'] ?? 0}; '
          'пропущено повторов ${result['skipped'] ?? 0}.',
        ),
      ),
    );
  }

  Future<void> _delete(ScheduleEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить занятие?'),
        content: Text(
          '«${entry.title}» и вся его серия будут удалены из расписания.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _perform(() => widget.api.deleteSchedule(entry.id));
  }

  Future<void> _restore(ScheduleEntry entry, String date) async {
    await _perform(() async {
      await widget.api.restoreScheduleDate(entry.id, date);
    });
  }

  String _repeatLabel(ScheduleEntry entry) {
    final unit =
        entry.repeatUnit ?? (entry.repeatEveryWeeks == 0 ? 'once' : 'week');
    final interval = entry.repeatUnit == null
        ? entry.repeatEveryWeeks
        : entry.repeatInterval;
    if (unit == 'once') return 'Одно занятие';
    if (interval == 1)
      return switch (unit) {
        'day' => 'Каждый день',
        'month' => 'Каждый месяц',
        'year' => 'Каждый год',
        _ => 'Каждую неделю',
      };
    return 'Каждые $interval ${switch (unit) {
      'day' => 'дн.',
      'month' => 'мес.',
      'year' => 'г.',
      _ => 'нед.',
    }}';
  }

  String _projectLabel(int? id) {
    if (id == null) return 'Без проекта';
    for (final project in widget.projects) {
      if (project.id == id) return project.name;
    }
    return 'Проект #$id';
  }

  Widget _entryCard(ScheduleEntry entry) => Card(
    color: Theme.of(context).colorScheme.surface,
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.event_repeat_outlined,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Изменить занятие',
                onPressed: _saving ? null : () => _edit(entry),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: 'Удалить серию',
                onPressed: _saving ? null : () => _delete(entry),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${scheduleTime(entry.startTime)}–${scheduleTime(entry.endTime)}  ·  '
            '${_repeatLabel(entry)}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            'С ${entry.firstDate}${entry.endsOn == null ? '' : ' до ${entry.endsOn}'}'
            '  ·  ${_projectLabel(entry.projectId)}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          if (entry.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              entry.description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if (entry.excludedDates.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Отменённые даты · нажмите ×, чтобы восстановить',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final date in entry.excludedDates)
                  InputChip(
                    label: Text(date),
                    onDeleted: _saving ? null : () => _restore(entry, date),
                  ),
              ],
            ),
          ],
        ],
      ),
    ),
  );

  Widget _planControls() => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    runSpacing: 10,
    children: [
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Неделя')),
          ButtonSegment(value: true, label: Text('Месяц')),
        ],
        selected: {_monthView},
        onSelectionChanged: (value) {
          setState(() => _monthView = value.first);
          _loadRange();
        },
      ),
      IconButton(
        tooltip: 'Предыдущий период',
        onPressed: () => _navigate(-1),
        icon: const Icon(Icons.chevron_left_rounded),
      ),
      OutlinedButton.icon(
        onPressed: _pickDate,
        icon: const Icon(Icons.today_outlined),
        label: Text(
          _monthView
              ? '${_firstDay.month.toString().padLeft(2, '0')}.${_firstDay.year}'
              : '${_firstDay.day.toString().padLeft(2, '0')}.'
                    '${_firstDay.month.toString().padLeft(2, '0')} – '
                    '${_lastDay.day.toString().padLeft(2, '0')}.'
                    '${_lastDay.month.toString().padLeft(2, '0')}',
        ),
      ),
      IconButton(
        tooltip: 'Следующий период',
        onPressed: () => _navigate(1),
        icon: const Icon(Icons.chevron_right_rounded),
      ),
      TextButton(
        onPressed: () {
          setState(() => _focusDate = DateUtils.dateOnly(DateTime.now()));
          _loadRange();
        },
        child: const Text('Сегодня'),
      ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Занятия', style: TextStyle(fontSize: 12)),
          Switch(
            value: _includeLessons,
            onChanged: (value) {
              setState(() => _includeLessons = value);
              _loadRange();
            },
          ),
        ],
      ),
    ],
  );

  Widget _planBody() {
    if (_loading) {
      return const SizedBox(
        height: 220,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null && _period == null) return const SizedBox.shrink();
    final tasks = widget.tasks
        .where(
          (task) => widget.onlyWithoutProject
              ? task.projectId == null
              : widget.selectedProjectId == null ||
                    task.projectId == widget.selectedProjectId,
        )
        .toList();
    final lessons = <ScheduleOccurrence>[
      if (_includeLessons)
        for (final day in _period?.days ?? [])
          for (final event in day.schedule)
            if (!widget.onlyWithoutProject || event.projectId == null) event,
    ];
    if (_dayView || (androidUI && _agendaMode)) {
      final first = _iso(_dayView ? _focusDate : _firstDay);
      final last = _iso(_dayView ? _focusDate : _lastDay);
      final agenda =
          <
            ({
              String day,
              String time,
              String title,
              String label,
              VoidCallback open,
              IconData icon,
            })
          >[];
      for (final lesson in lessons) {
        if (lesson.date.compareTo(first) < 0 || lesson.date.compareTo(last) > 0)
          continue;
        final from = scheduleTime(lesson.startTime);
        agenda.add((
          day: lesson.date,
          time: from,
          title: lesson.title,
          label: '$from–${scheduleTime(lesson.endTime)}',
          icon: Icons.school_outlined,
          open: () => _editOccurrence(lesson),
        ));
      }
      for (final task in tasks) {
        final day = task.deadline ?? task.startDate;
        if (day == null || day.compareTo(first) < 0 || day.compareTo(last) > 0)
          continue;
        final due = task.deadlineClock;
        final start = task.startTime == null
            ? null
            : scheduleTime(task.startTime!);
        final label = task.deadline == null
            ? (start == null ? 'Без срока' : 'Начало в $start')
            : due == null
            ? 'До конца дня'
            : task.startDate == day && start != null
            ? '$start–$due'
            : 'До $due';
        agenda.add((
          day: day,
          time: (task.deadline == null ? start : due) ?? '24:00',
          title: task.title,
          label: label,
          icon: Icons.task_alt,
          open: () => widget.onTaskTap(task),
        ));
      }
      agenda.sort((a, b) {
        final order = a.day.compareTo(b.day);
        return order == 0 ? a.time.compareTo(b.time) : order;
      });
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Занятия и сроки задач',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (agenda.isEmpty)
            ListTile(
              title: Text(
                _dayView
                    ? 'На этот день ничего не запланировано'
                    : 'На этот период нет событий',
              ),
            ),
          for (final (index, item) in agenda.indexed) ...[
            if (!_dayView && (index == 0 || item.day != agenda[index - 1].day))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  item.day.split('-').reversed.join('.'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            Card(
              child: ListTile(
                leading: Icon(
                  item.icon,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(item.title),
                subtitle: Text(item.label),
                onTap: item.open,
              ),
            ),
          ],
          if (tasks.any((e) => e.deadline == null && e.startDate == null))
            ExpansionTile(
              title: const Text('Без даты'),
              children: [
                for (final task in tasks)
                  if (task.deadline == null && task.startDate == null)
                    ListTile(
                      title: Text(task.title),
                      onTap: () => widget.onTaskTap(task),
                    ),
              ],
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            'Задачи',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
        DayPlanChart(
          firstDay: _firstDay,
          lastDay: _lastDay,
          tasks: tasks,
          schedule: lessons,
          projects: widget.projects,
          onTaskTap: widget.onTaskTap,
          onScheduleTap: _editOccurrence,
        ),
        if (tasks.any((task) => task.deadline == null)) ...[
          const SizedBox(height: 22),
          Text(
            'Без срока',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final task in tasks)
                if (task.deadline == null)
                  ActionChip(
                    avatar: const Icon(Icons.event_busy_outlined, size: 16),
                    label: Text(task.title),
                    onPressed: () => widget.onTaskTap(task),
                  ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (_loading || _saving) const LinearProgressIndicator(minHeight: 2),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: androidUI
                ? const EdgeInsets.fromLTRB(12, 4, 12, 24)
                : const EdgeInsets.fromLTRB(24, 26, 24, 40),
            children: [
              if (androidUI) ...[
                MobileHeader(
                  _showEntries ? 'Серии занятий' : 'План',
                  menu: widget.showMenu
                      ? () => Scaffold.of(context).openDrawer()
                      : null,
                  actions: [
                    PopupMenuButton<String>(
                      tooltip: 'Действия',
                      enabled: !_saving,
                      onSelected: (v) {
                        switch (v) {
                          case 'import':
                            _importCalendar();
                          case 'calendar':
                            widget.onShowCalendar();
                          case 'entries':
                            setState(() => _showEntries = !_showEntries);
                          default:
                            _export(v);
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'entries',
                          child: Text(
                            _showEntries ? 'К плану' : 'Серии занятий',
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'calendar',
                          child: Text('Открыть календарь'),
                        ),
                        const PopupMenuItem(
                          value: 'import',
                          child: Text('Открыть .ics'),
                        ),
                        const PopupMenuItem(
                          value: 'all',
                          child: Text('Экспорт всего .ics'),
                        ),
                        const PopupMenuItem(
                          value: 'tasks',
                          child: Text('Экспорт задач .ics'),
                        ),
                        const PopupMenuItem(
                          value: 'schedule',
                          child: Text('Экспорт занятий .ics'),
                        ),
                      ],
                    ),
                    PopupMenuButton<int>(
                      tooltip: 'Добавить',
                      enabled: !_saving,
                      icon: Icon(
                        Icons.add_circle,
                        color: Theme.of(context).colorScheme.primary,
                        size: 32,
                      ),
                      onSelected: (v) {
                        if (v == 0) {
                          widget.onCreateTask();
                        } else {
                          _edit();
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 0, child: Text('Новая задача')),
                        PopupMenuItem(
                          value: 1,
                          child: Text('Добавить занятие'),
                        ),
                      ],
                    ),
                  ],
                ),
                if (!_showEntries) ...[
                  const SizedBox(height: 10),
                  SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0, label: Text('День')),
                      ButtonSegment(value: 1, label: Text('Неделя')),
                      ButtonSegment(value: 2, label: Text('Месяц')),
                    ],
                    selected: {
                      _dayView
                          ? 0
                          : _monthView
                          ? 2
                          : 1,
                    },
                    onSelectionChanged: (v) {
                      setState(() {
                        _dayView = v.first == 0;
                        _monthView = v.first == 2;
                      });
                      _loadRange();
                    },
                  ),
                  if (!_dayView)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () =>
                            setState(() => _agendaMode = !_agendaMode),
                        icon: Icon(
                          _agendaMode
                              ? Icons.stacked_line_chart
                              : Icons.view_list_outlined,
                        ),
                        label: Text(
                          _agendaMode ? 'Показать шкалу' : 'Показать список',
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Назад',
                        onPressed: () => _navigate(-1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: TextButton(
                          onPressed: _pickDate,
                          child: Text(
                            _dayView
                                ? '${_focusDate.day}.${_focusDate.month}.${_focusDate.year}'
                                : _monthView
                                ? '${_focusDate.month}.${_focusDate.year}'
                                : '${_firstDay.day}.${_firstDay.month} – ${_lastDay.day}.${_lastDay.month}',
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Вперёд',
                        onPressed: () => _navigate(1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton(
                        onPressed: () {
                          setState(
                            () =>
                                _focusDate = DateUtils.dateOnly(DateTime.now()),
                          );
                          _loadRange();
                        },
                        child: const Text('Сегодня'),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Занятия'),
                          Switch(
                            value: _includeLessons,
                            onChanged: (v) {
                              setState(() => _includeLessons = v);
                              _loadRange();
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
              ] else ...[
                if (widget.showMenu)
                  Builder(
                    builder: (context) => Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        tooltip: 'Разделы приложения',
                        onPressed: () => Scaffold.of(context).openDrawer(),
                        icon: const Icon(Icons.menu),
                      ),
                    ),
                  ),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'План по дням',
                          style: TextStyle(
                            fontSize: 31,
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          'Задачи и занятия на одной временной шкале',
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _saving ? null : _importCalendar,
                          icon: const Icon(Icons.file_open_outlined),
                          label: const Text('Открыть .ics'),
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'Сохранить календарь в формате ICS',
                          enabled: !_saving,
                          onSelected: _export,
                          itemBuilder: (context) => const [
                            PopupMenuItem(
                              value: 'all',
                              child: Text('Всё: задачи и расписание'),
                            ),
                            PopupMenuItem(
                              value: 'tasks',
                              child: Text('Только задачи'),
                            ),
                            PopupMenuItem(
                              value: 'schedule',
                              child: Text('Только расписание'),
                            ),
                          ],
                          child: const Padding(
                            padding: EdgeInsets.all(10),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.download_outlined),
                                SizedBox(width: 6),
                                Text('Экспорт .ics'),
                              ],
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              setState(() => _showEntries = !_showEntries),
                          icon: Icon(
                            _showEntries
                                ? Icons.stacked_line_chart_rounded
                                : Icons.event_repeat_outlined,
                          ),
                          label: Text(
                            _showEntries ? 'План по дням' : 'Серии занятий',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: widget.onShowCalendar,
                          icon: const Icon(Icons.calendar_month_outlined),
                          label: const Text('Открыть календарь'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: widget.onCreateTask,
                          icon: const Icon(Icons.add_task_rounded),
                          label: const Text('Новая задача'),
                        ),
                        FilledButton.icon(
                          onPressed: _saving ? null : () => _edit(),
                          icon: const Icon(Icons.add),
                          label: const Text('Добавить занятие'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                if (!_showEntries) ...[
                  _planControls(),
                  const SizedBox(height: 16),
                ],
              ],
              if (_error != null)
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(child: Text(_error!)),
                        TextButton(
                          onPressed: _load,
                          child: const Text('Повторить'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (!_showEntries) _planBody(),
              if (_showEntries &&
                  !_loading &&
                  _entries.isEmpty &&
                  _error == null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 58,
                    horizontal: 18,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.event_note_outlined,
                        size: 46,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      SizedBox(height: 10),
                      Text(
                        'Занятий пока нет',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text('Добавьте разовое или повторяющееся занятие.'),
                    ],
                  ),
                ),
              if (_showEntries)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 870),
                  child: Column(
                    children: [for (final entry in _entries) _entryCard(entry)],
                  ),
                ),
            ],
          ),
        ),
      ),
    ],
  );
}
