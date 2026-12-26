import 'package:material_ui/material_ui.dart';

import '../schedule/schedule_entry.dart';
import 'calendar_month.dart';
import 'task.dart';
import 'timeline_layout.dart';

class TaskTimeline extends StatefulWidget {
  const TaskTimeline({
    super.key,
    required this.start,
    required this.end,
    required this.days,
    required this.week,
    required this.loading,
    required this.error,
    required this.onNavigate,
    required this.onToday,
    required this.onDateSelected,
    required this.onWeekChanged,
    required this.onRetry,
    required this.onTaskTap,
    required this.onScheduleTap,
  });

  final DateTime start;
  final DateTime end;
  final List<CalendarDay> days;
  final bool week;
  final bool loading;
  final String? error;
  final ValueChanged<int> onNavigate;
  final VoidCallback onToday;
  final ValueChanged<DateTime> onDateSelected;
  final ValueChanged<bool> onWeekChanged;
  final VoidCallback onRetry;
  final ValueChanged<Task> onTaskTap;
  final ValueChanged<ScheduleOccurrence> onScheduleTap;

  @override
  State<TaskTimeline> createState() => _TaskTimelineState();
}

class _TimelineItem {
  const _TimelineItem({
    required this.key,
    required this.title,
    required this.start,
    required this.end,
    required this.color,
    required this.onTap,
  });

  final String title;
  final Key key;
  final String start;
  final String end;
  final Color color;
  final VoidCallback onTap;
}

class _TaskTimelineState extends State<TaskTimeline> {
  static const double hourHeight = 64;
  static const double axisWidth = 54;
  static const weekdays = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
  final _vertical = ScrollController(initialScrollOffset: 8 * hourHeight);

  @override
  void dispose() {
    _vertical.dispose();
    super.dispose();
  }

  bool _isInterval(Task task) =>
      task.startTime != null &&
      task.endTime != null &&
      (task.startDate == null || task.startDate == task.deadline);

  List<_TimelineItem> _items(CalendarDay day) => [
    for (final task in day.tasks)
      if (_isInterval(task))
        _TimelineItem(
          key: ValueKey('timeline-task-${task.id}'),
          title: task.title,
          start: task.startTime!,
          end: task.endTime!,
          color: const Color(0xFF36580C),
          onTap: () => widget.onTaskTap(task),
        ),
    for (final event in day.schedule)
      _TimelineItem(
        key: ValueKey(
          'timeline-schedule-${event.scheduleId}-${event.originalDate ?? event.date}',
        ),
        title: event.title,
        start: event.startTime,
        end: event.endTime,
        color: const Color(0xFF914600),
        onTap: () => widget.onScheduleTap(event),
      ),
  ];

  Widget _dayGrid(CalendarDay day, double width) {
    final items = _items(day);
    final placements = layoutTimeline([
      for (final item in items)
        TimelineInterval(minuteOfDay(item.start), minuteOfDay(item.end)),
    ]);
    const height = hourHeight * 24;
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: Color(0xFFE4EAF2))),
              ),
            ),
          ),
          for (var hour = 0; hour < 24; hour++)
            Positioned(
              top: hour * hourHeight,
              left: 0,
              right: 0,
              child: const Divider(
                height: 1,
                thickness: 1,
                color: Color(0xFFE8EDF5),
              ),
            ),
          // Paint easy-to-tap padding first. A neighbouring event's actual
          // rectangle always wins hit testing over this transparent padding.
          for (final slot in placements)
            if ((slot.end - slot.start) * hourHeight / 60 < 48)
              Positioned(
                top: (((slot.start + slot.end) / 120) * hourHeight - 24).clamp(
                  0,
                  height - 48,
                ),
                left: slot.column * width / slot.columns,
                width: width / slot.columns,
                height: 48,
                child: GestureDetector(
                  key: ValueKey('timeline-hit-${day.date}-${slot.index}'),
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.opaque,
                  onTap: items[slot.index].onTap,
                ),
              ),
          for (final slot in placements)
            Positioned(
              top: slot.start / 60 * hourHeight,
              left: slot.column * width / slot.columns + 2,
              width: (width / slot.columns - 4).clamp(1.0, width),
              height: (slot.end - slot.start) / 60 * hourHeight,
              child: ClipRect(
                child: Tooltip(
                  message:
                      '${items[slot.index].title} · '
                      '${scheduleTime(items[slot.index].start)}–${scheduleTime(items[slot.index].end)}',
                  child: Material(
                    key: items[slot.index].key,
                    color: items[slot.index].color,
                    borderRadius: BorderRadius.circular(5),
                    child: InkWell(
                      onTap: items[slot.index].onTap,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        child: Text(
                          '${items[slot.index].title}\n'
                          '${scheduleTime(items[slot.index].start)}–${scheduleTime(items[slot.index].end)}',
                          maxLines: 3,
                          overflow: TextOverflow.clip,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _label(DateTime day) =>
      '${weekdays[day.weekday - 1]} ${day.day.toString().padLeft(2, '0')}.'
      '${day.month.toString().padLeft(2, '0')}';

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: widget.start,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date != null && mounted) widget.onDateSelected(date);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final count = widget.week ? 7 : 1;
        final usable = (constraints.maxWidth - axisWidth).clamp(160.0, 2000.0);
        final dayWidth = widget.week
            ? (usable / 7).clamp(158.0, 320.0)
            : usable;
        final days = widget.days;
        final scheme = Theme.of(context).colorScheme;
        return Container(
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      widget.week
                          ? '${_label(widget.start)} — ${_label(widget.end)}'
                          : _label(widget.start),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton(
                      onPressed: widget.onToday,
                      child: const Text('Сегодня'),
                    ),
                    IconButton(
                      tooltip: 'Выбрать дату',
                      onPressed: _pickDate,
                      icon: const Icon(Icons.date_range_outlined),
                    ),
                    IconButton(
                      tooltip: 'Назад',
                      onPressed: () => widget.onNavigate(-1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      tooltip: 'Вперёд',
                      onPressed: () => widget.onNavigate(1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('День')),
                        ButtonSegment(value: true, label: Text('Неделя')),
                      ],
                      selected: {widget.week},
                      onSelectionChanged: (value) =>
                          widget.onWeekChanged(value.first),
                    ),
                  ],
                ),
              ),
              if (widget.loading) const LinearProgressIndicator(minHeight: 2),
              if (widget.error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(child: Text(widget.error!)),
                      TextButton(
                        onPressed: widget.onRetry,
                        child: const Text('Повторить'),
                      ),
                    ],
                  ),
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: axisWidth + count * dayWidth,
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const SizedBox(width: axisWidth),
                            for (var index = 0; index < days.length; index++)
                              SizedBox(
                                width: dayWidth,
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Text(
                                      _label(DateTime.parse(days[index].date)),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(
                              width: axisWidth,
                              child: Padding(
                                padding: EdgeInsets.only(top: 5),
                                child: Text(
                                  'Сроки',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 11),
                                ),
                              ),
                            ),
                            for (final day in days)
                              SizedBox(
                                width: dayWidth,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    4,
                                    2,
                                    4,
                                    8,
                                  ),
                                  child: Wrap(
                                    spacing: 4,
                                    runSpacing: 4,
                                    children: [
                                      for (final task in day.tasks)
                                        if (!_isInterval(task))
                                          ActionChip(
                                            label: Text(
                                              task.deadlineClock == null
                                                  ? task.title
                                                  : 'До ${task.deadlineClock} · ${task.title}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            onPressed: () =>
                                                widget.onTaskTap(task),
                                          ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const Divider(height: 1),
                        SizedBox(
                          height: 620,
                          child: Scrollbar(
                            controller: _vertical,
                            child: SingleChildScrollView(
                              controller: _vertical,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: axisWidth,
                                    height: hourHeight * 24,
                                    child: Stack(
                                      children: [
                                        for (var hour = 0; hour < 24; hour++)
                                          Positioned(
                                            top: hour * hourHeight,
                                            left: 4,
                                            child: Text(
                                              '${hour.toString().padLeft(2, '0')}:00',
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  for (final day in days)
                                    _dayGrid(day, dayWidth),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
