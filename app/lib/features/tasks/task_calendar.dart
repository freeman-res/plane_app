import 'package:material_ui/material_ui.dart';

import 'task.dart';
import '../schedule/schedule_entry.dart';

class TaskCalendar extends StatefulWidget {
  const TaskCalendar({
    super.key,
    required this.month,
    required this.tasksByDay,
    required this.scheduleByDay,
    required this.showSchedule,
    required this.selectedDay,
    required this.mobile,
    required this.loading,
    required this.error,
    required this.onMonthChanged,
    required this.onDaySelected,
    required this.onRetry,
    required this.taskBuilder,
    required this.onCancelOccurrence,
  });

  final DateTime month;
  final Map<int, List<Task>> tasksByDay;
  final Map<int, List<ScheduleOccurrence>> scheduleByDay;
  final bool showSchedule;
  final int? selectedDay;
  final bool mobile;
  final bool loading;
  final String? error;
  final ValueChanged<DateTime> onMonthChanged;
  final ValueChanged<int> onDaySelected;
  final VoidCallback onRetry;
  final Widget Function(Task) taskBuilder;
  final ValueChanged<ScheduleOccurrence> onCancelOccurrence;

  @override
  State<TaskCalendar> createState() => _TaskCalendarState();
}

class _TaskCalendarState extends State<TaskCalendar> {
  bool _agenda = false;

  static const _months = [
    'Январь',
    'Февраль',
    'Март',
    'Апрель',
    'Май',
    'Июнь',
    'Июль',
    'Август',
    'Сентябрь',
    'Октябрь',
    'Ноябрь',
    'Декабрь',
  ];
  static const _weekdays = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final firstWeekday =
        DateTime(widget.month.year, widget.month.month, 1).weekday - 1;
    final daysInMonth = DateUtils.getDaysInMonth(
      widget.month.year,
      widget.month.month,
    );
    final cells = ((firstWeekday + daysInMonth + 6) ~/ 7) * 7;
    final today = DateTime.now();
    final isCurrentMonth =
        widget.month.year == today.year && widget.month.month == today.month;
    final listMode = _agenda && widget.mobile;
    final activeDays = [
      for (int day = 1; day <= daysInMonth; day++)
        if (widget.tasksByDay[day]?.isNotEmpty == true ||
            (widget.showSchedule &&
                widget.scheduleByDay[day]?.isNotEmpty == true))
          day,
    ];
    final dayTasks = widget.tasksByDay[widget.selectedDay] ?? const <Task>[];
    final daySchedule = widget.showSchedule
        ? widget.scheduleByDay[widget.selectedDay] ??
              const <ScheduleOccurrence>[]
        : const <ScheduleOccurrence>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.all(widget.mobile ? 10 : 20),
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_months[widget.month.month - 1]} ${widget.month.year}',
                      style: TextStyle(
                        fontSize: widget.mobile ? 18 : 21,
                        fontWeight: FontWeight.w800,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  if (!widget.mobile)
                    TextButton(
                      onPressed: () => widget.onMonthChanged(DateTime.now()),
                      child: const Text('Сегодня'),
                    ),
                  IconButton(
                    tooltip: 'Предыдущий месяц',
                    onPressed: () => widget.onMonthChanged(
                      DateTime(widget.month.year, widget.month.month - 1),
                    ),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  IconButton(
                    tooltip: 'Следующий месяц',
                    onPressed: () => widget.onMonthChanged(
                      DateTime(widget.month.year, widget.month.month + 1),
                    ),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (widget.mobile) ...[
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('Сетка')),
                    ButtonSegment(value: true, label: Text('Список')),
                  ],
                  selected: {_agenda},
                  onSelectionChanged: (value) =>
                      setState(() => _agenda = value.first),
                ),
                const SizedBox(height: 12),
              ],
              if (!listMode) ...[
                Row(
                  children: [
                    for (final weekday in _weekdays)
                      Expanded(
                        child: Center(
                          child: Text(
                            weekday,
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                for (var row = 0; row < cells ~/ 7; row++)
                  Row(
                    children: [
                      for (var column = 0; column < 7; column++)
                        Expanded(
                          child: _dayCell(
                            scheme,
                            row * 7 + column - firstWeekday + 1,
                            daysInMonth,
                            isCurrentMonth ? today.day : null,
                          ),
                        ),
                    ],
                  ),
              ],
              if (widget.loading) const LinearProgressIndicator(minHeight: 2),
            ],
          ),
        ),
        const SizedBox(height: 22),
        if (widget.error != null)
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.error!,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
              TextButton(
                onPressed: widget.onRetry,
                child: const Text('Повторить'),
              ),
            ],
          )
        else if (listMode) ...[
          if (!widget.loading && activeDays.isEmpty)
            const Text('В этом месяце пока нет событий'),
          for (final day in activeDays) _agendaDay(context, day),
        ] else if (widget.selectedDay == null)
          Text(
            'Выберите день, чтобы посмотреть задачи с дедлайном.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          )
        else ...[
          Text(
            '${widget.selectedDay.toString().padLeft(2, '0')}.'
            '${widget.month.month.toString().padLeft(2, '0')}: '
            '${dayTasks.length} задач'
            '${widget.showSchedule ? ' · ${daySchedule.length} занятий' : ''}',
            style: TextStyle(
              color: scheme.onSurface,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          if (daySchedule.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                '${daySchedule.length} занятий',
                style: TextStyle(
                  color: scheme.secondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (dayTasks.isEmpty && daySchedule.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'На этот день задач нет.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          ..._entries(scheme, dayTasks, daySchedule),
        ],
      ],
    );
  }

  Widget _agendaDay(BuildContext context, int day) {
    final date = DateTime(widget.month.year, widget.month.month, day);
    final tasks = widget.tasksByDay[day] ?? const <Task>[];
    final lessons = widget.showSchedule
        ? widget.scheduleByDay[day] ?? const <ScheduleOccurrence>[]
        : const <ScheduleOccurrence>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextButton(
            style: TextButton.styleFrom(
              alignment: Alignment.centerLeft,
              minimumSize: const Size(48, 48),
            ),
            onPressed: () {
              widget.onDaySelected(day);
              setState(() => _agenda = false);
            },
            child: Text(
              '${_weekdays[date.weekday - 1]}, $day.${date.month.toString().padLeft(2, '0')}'
              '${DateUtils.isSameDay(date, DateTime.now()) ? ' · сегодня' : ''}',
            ),
          ),
          ..._entries(Theme.of(context).colorScheme, tasks, lessons),
        ],
      ),
    );
  }

  List<Widget> _entries(
    ColorScheme scheme,
    List<Task> dayTasks,
    List<ScheduleOccurrence> daySchedule,
  ) => [
    for (final task in dayTasks) widget.taskBuilder(task),
    for (final occurrence in daySchedule)
      Card(
        color: scheme.surface,
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.school_outlined, color: scheme.secondary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      occurrence.title,
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${scheduleTime(occurrence.startTime)}–${scheduleTime(occurrence.endTime)}'
                      '${occurrence.description.isEmpty ? '' : ' · ${occurrence.description}'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Изменить или отменить занятие',
                onPressed: () => widget.onCancelOccurrence(occurrence),
                icon: const Icon(Icons.more_horiz),
              ),
            ],
          ),
        ),
      ),
  ];

  Widget _dayCell(ColorScheme scheme, int day, int daysInMonth, int? today) {
    if (day < 1 || day > daysInMonth) {
      return SizedBox(height: widget.mobile ? 58 : 102);
    }
    final tasks = widget.tasksByDay[day] ?? const <Task>[];
    final schedule = widget.showSchedule
        ? widget.scheduleByDay[day] ?? const <ScheduleOccurrence>[]
        : const <ScheduleOccurrence>[];
    final selected = day == widget.selectedDay;
    return Semantics(
      button: true,
      selected: selected,
      label:
          '$day.${widget.month.month} · задач ${tasks.length}, занятий ${schedule.length}',
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: selected
              ? Color.alphaBlend(
                  scheme.primary.withValues(alpha: .10),
                  scheme.surface,
                )
              : scheme.surface,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => widget.onDaySelected(day),
            child: Container(
              height: widget.mobile ? 54 : 98,
              padding: EdgeInsets.all(widget.mobile ? 3 : 7),
              decoration: BoxDecoration(
                border: Border.all(
                  color: selected ? scheme.primary : scheme.outlineVariant,
                  width: selected ? 1.5 : 1,
                ),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: widget.mobile ? 22 : 25,
                    height: widget.mobile ? 22 : 25,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: day == today ? scheme.primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '$day',
                      style: TextStyle(
                        color: day == today
                            ? scheme.onPrimary
                            : scheme.onSurface,
                        fontWeight: FontWeight.w700,
                        fontSize: widget.mobile ? 11 : 13,
                      ),
                    ),
                  ),
                  if (tasks.isNotEmpty || schedule.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    if (widget.mobile)
                      Row(
                        children: [
                          if (tasks.isNotEmpty)
                            Container(
                              width: 9,
                              height: 5,
                              decoration: BoxDecoration(
                                color: scheme.primary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          if (tasks.isNotEmpty && schedule.isNotEmpty)
                            const SizedBox(width: 3),
                          if (schedule.isNotEmpty)
                            Container(
                              width: 9,
                              height: 5,
                              decoration: BoxDecoration(
                                color: const Color(0xFFDBA342),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                        ],
                      )
                    else
                      for (final task in tasks.take(schedule.isEmpty ? 2 : 1))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            '• ${task.title}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: scheme.primary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    if (!widget.mobile)
                      for (final item in schedule.take(tasks.isEmpty ? 2 : 1))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            '${scheduleTime(item.startTime)} ${item.title}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: scheme.secondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
