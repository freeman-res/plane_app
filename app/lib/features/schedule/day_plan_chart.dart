import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../projects/project.dart';
import '../tasks/task.dart';
import '../tasks/timeline_layout.dart' show minuteOfDay;
import 'schedule_entry.dart';

/// Dates are whole calendar days; UTC arithmetic avoids daylight saving shifts.
int dayOffset(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

class DayPlanSpan {
  const DayPlanSpan(this.first, this.length);

  final int first;
  final int length;
}

/// Clip an inclusive task period to the visible days, including month edges.
DayPlanSpan? visibleDaySpan(
  DateTime start,
  DateTime end,
  DateTime firstVisible,
  DateTime lastVisible,
) {
  if (end.isBefore(start) ||
      end.isBefore(firstVisible) ||
      start.isAfter(lastVisible)) {
    return null;
  }
  final clippedStart = start.isBefore(firstVisible) ? firstVisible : start;
  final clippedEnd = end.isAfter(lastVisible) ? lastVisible : end;
  return DayPlanSpan(
    dayOffset(firstVisible, clippedStart),
    dayOffset(clippedStart, clippedEnd) + 1,
  );
}

class DayPlanChart extends StatelessWidget {
  const DayPlanChart({
    super.key,
    required this.firstDay,
    required this.lastDay,
    required this.tasks,
    required this.schedule,
    required this.projects,
    required this.onTaskTap,
    required this.onScheduleTap,
  });

  final DateTime firstDay;
  final DateTime lastDay;
  final List<Task> tasks;
  final List<ScheduleOccurrence> schedule;
  final List<Project> projects;
  final ValueChanged<Task> onTaskTap;
  final ValueChanged<ScheduleOccurrence> onScheduleTap;

  static const double _headerHeight = 58;
  static const double _rowHeight = 62;
  static const _weekdays = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
  static const _palette = [
    Color(0xFF548000),
    Color(0xFF14A88B),
    Color(0xFFAC71DE),
    Color(0xFFE88B49),
    Color(0xFFDD617F),
  ];

  String _projectName(int? id) {
    if (id == null) return 'Личное';
    for (final project in projects) {
      if (project.id == id) return project.name;
    }
    return 'Проект #$id';
  }

  Color _color(int? id) => id == null
      ? const Color(0xFF526789)
      : _palette[id.abs() % _palette.length];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final count = dayOffset(firstDay, lastDay) + 1;
    final timed =
        [
          for (final task in tasks)
            if (task.deadline != null &&
                visibleDaySpan(
                      DateTime.tryParse(task.startDate ?? '') ??
                          DateTime.parse(task.deadline!),
                      DateTime.parse(task.deadline!),
                      firstDay,
                      lastDay,
                    ) !=
                    null)
              task,
        ]..sort((a, b) {
          final projectOrder = _projectName(a.projectId)
              .compareTo(_projectName(b.projectId));
          if (projectOrder != 0) return projectOrder;
          final dateOrder = (a.startDate ?? '').compareTo(b.startDate ?? '');
          return dateOrder != 0 ? dateOrder : a.id.compareTo(b.id);
        });
    final events = [...schedule]
      ..sort((a, b) {
        final dateOrder = a.date.compareTo(b.date);
        return dateOrder != 0 ? dateOrder : a.startTime.compareTo(b.startTime);
      });
    final rowCount = timed.length + events.length;
    if (rowCount == 0) {
      return Container(
        height: 195,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.stacked_line_chart_rounded,
              size: 36,
              color: Color(0xFF719124),
            ),
            SizedBox(height: 10),
            Text(
              'На этот период задач и занятий нет',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewport = constraints.maxWidth;
        final dayWidth = math.max(count > 7 ? 54.0 : 98.0, viewport / count);
        final chartWidth = dayWidth * count;
        final today = DateTime.now();
        final todayColumn = dayOffset(firstDay, today);
        final border = scheme.outlineVariant;

        return ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border.all(color: border),
              borderRadius: BorderRadius.circular(16),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: chartWidth,
                child: Column(
                  children: [
                    SizedBox(
                      height: _headerHeight,
                      child: Row(
                        children: [
                          for (var index = 0; index < count; index++)
                            _dayHeader(
                              DateTime(
                                firstDay.year,
                                firstDay.month,
                                firstDay.day + index,
                              ),
                              dayWidth,
                              today,
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: chartWidth,
                      height: rowCount * _rowHeight,
                      child: Stack(
                        children: [
                          for (var index = 0; index < count; index++)
                            Positioned(
                              left: index * dayWidth,
                              top: 0,
                              bottom: 0,
                              width: dayWidth,
                              child: Container(
                                decoration: BoxDecoration(
                                  color:
                                      DateTime(
                                            firstDay.year,
                                            firstDay.month,
                                            firstDay.day + index,
                                          ).weekday >=
                                          6
                                      ? scheme.surfaceContainerLow
                                      : scheme.surface,
                                  border: Border(
                                    left: BorderSide(color: border),
                                  ),
                                ),
                              ),
                            ),
                          for (var index = 0; index < rowCount; index++)
                            Positioned(
                              top: (index + 1) * _rowHeight - 1,
                              left: 0,
                              right: 0,
                              height: 1,
                              child: ColoredBox(color: border),
                            ),
                          if (todayColumn >= 0 && todayColumn < count)
                            Positioned(
                              left: (todayColumn + .5) * dayWidth - 1,
                              top: 0,
                              bottom: 0,
                              width: 2,
                              child: const ColoredBox(color: Color(0xFFE76672)),
                            ),
                          for (var index = 0; index < timed.length; index++)
                            _taskBar(timed[index], index, dayWidth, chartWidth),
                          for (var index = 0; index < events.length; index++)
                            _eventBar(
                              events[index],
                              timed.length + index,
                              dayWidth,
                              chartWidth,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _dayHeader(DateTime date, double width, DateTime today) {
    final current = dayOffset(date, today) == 0;
    return Container(
      width: width,
      height: _headerHeight,
      decoration: BoxDecoration(
        color: current
            ? const Color(0xFFFFF1F1)
            : date.weekday >= 6
            ? const Color(0xFFEDF1F8)
            : const Color(0xFFF0F7E5),
        border: Border(left: BorderSide(color: Color(0xFFE7ECF4))),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            _weekdays[date.weekday - 1],
            style: const TextStyle(fontSize: 12, color: Color(0xFF536253)),
          ),
          const SizedBox(height: 2),
          Text(
            '${date.day.toString().padLeft(2, '0')}.'
            '${date.month.toString().padLeft(2, '0')}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: current
                  ? const Color(0xFFC94957)
                  : const Color(0xFF101710),
            ),
          ),
        ],
      ),
    );
  }

  Widget _taskBar(Task task, int row, double dayWidth, double chartWidth) {
    final end = DateTime.parse(task.deadline!);
    final start = DateTime.tryParse(task.startDate ?? '') ?? end;
    final span = visibleDaySpan(start, end, firstDay, lastDay)!;
    final color = _color(task.projectId);
    // Clip only the boundaries that lie outside the visible dates.
    final sameDay = dayOffset(start, end) == 0;
    final startFraction = !start.isBefore(firstDay) && task.startTime != null
        ? minuteOfDay(task.startTime!) / 1440
        : 0.0;
    final endFraction = task.endTime == null || end.isAfter(lastDay)
        ? 1.0
        : minuteOfDay(task.endTime!) / 1440;
    final time = task.deadlineClock == null
        ? ''
        : task.startTime != null && sameDay
        ? '${scheduleTime(task.startTime!)}–${task.deadlineClock}'
        : 'до ${task.deadlineClock}';
    final caption = time.isEmpty ? task.title : '$time · ${task.title}';
    final startClock = task.startTime == null
        ? ''
        : ' ${scheduleTime(task.startTime!)}';
    final endClock = task.deadlineClock == null ? '' : ' ${task.deadlineClock}';
    return _bar(
      barKey: ValueKey('day-plan-task-${task.id}'),
      row: row,
      left: (span.first + startFraction) * dayWidth,
      width: (span.length - 1 + endFraction - startFraction) * dayWidth,
      chartWidth: chartWidth,
      color: color,
      caption: caption,
      hint:
          '${task.title} · ${task.startDate ?? task.deadline}$startClock → ${task.deadline}$endClock',
      onTap: () => onTaskTap(task),
      done: task.isDone,
    );
  }

  Widget _eventBar(
    ScheduleOccurrence event,
    int row,
    double dayWidth,
    double chartWidth,
  ) {
    final offset = dayOffset(firstDay, DateTime.parse(event.date));
    return _bar(
      barKey: ValueKey(
        'day-plan-lesson-${event.scheduleId}-${event.originalDate ?? event.date}',
      ),
      row: row,
      left: (offset + minuteOfDay(event.startTime) / 1440) * dayWidth,
      width:
          (minuteOfDay(event.endTime) - minuteOfDay(event.startTime)) /
          1440 *
          dayWidth,
      chartWidth: chartWidth,
      color: const Color(0xFFD28A31),
      caption: '${scheduleTime(event.startTime)} ${event.title}',
      hint:
          '${event.title} · ${event.date} · '
          '${scheduleTime(event.startTime)}–${scheduleTime(event.endTime)}',
      onTap: () => onScheduleTap(event),
    );
  }

  Widget _bar({
    required Key barKey,
    required int row,
    required double left,
    required double width,
    required double chartWidth,
    required Color color,
    required String caption,
    required String hint,
    required VoidCallback onTap,
    bool done = false,
  }) {
    // The caption may extend beyond a one-day bar; the coloured line retains
    // its exact duration while the caption stays readable near the chart edge.
    final captionWidth = math.min(
      chartWidth - 8,
      math.min(300.0, math.max(112.0, caption.runes.length * 7.4 + 30)),
    );
    final captionLeft = math.max(
      4.0,
      math.min(left + 4, chartWidth - captionWidth - 4),
    );
    final hitLeft = math.min(left, captionLeft);
    final hitRight = math.max(left + width, captionLeft + captionWidth);
    return Positioned(
      left: hitLeft,
      width: hitRight - hitLeft,
      top: row * _rowHeight,
      height: _rowHeight,
      child: Tooltip(
        message: hint,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              children: [
                Positioned(
                  left: left - hitLeft,
                  top: 37,
                  width: math.max(width, 2.0),
                  height: 13,
                  child: DecoratedBox(
                    key: barKey,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: done ? .47 : .94),
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                ),
                Positioned(
                  left: captionLeft - hitLeft,
                  top: 5,
                  width: captionWidth,
                  height: 29,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .94),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 5,
                          height: 17,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: done
                                  ? const Color(0xFF455468)
                                  : const Color(0xFF101710),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
