import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worknotes/features/schedule/day_plan_chart.dart';
import 'package:worknotes/features/tasks/task.dart';

void main() {
  test(
    'periods are inclusive and clipped at both ends of the visible week',
    () {
      final first = DateTime(2026, 11, 23);
      final last = DateTime(2026, 11, 29);
      final spanning = visibleDaySpan(
        DateTime(2026, 11, 21),
        DateTime(2026, 12, 2),
        first,
        last,
      )!;
      expect(spanning.first, 0);
      expect(spanning.length, 7);
      final dentist = visibleDaySpan(
        DateTime(2026, 11, 25),
        DateTime(2026, 11, 25),
        first,
        last,
      )!;
      expect(dentist.first, 2);
      expect(dentist.length, 1);
      expect(
        visibleDaySpan(
          DateTime(2026, 11, 1),
          DateTime(2026, 11, 22),
          first,
          last,
        ),
        isNull,
      );
    },
  );

  testWidgets('Дедлайн в 12 и 16 часов, начало в 18 часов предыдущего дня', (
    tester,
  ) async {
    final clicked = <int>[];
    Task item(
      int id,
      String? end, {
      String? start,
      String day = '2027-02-01',
      String to = '2027-02-01',
    }) => Task(
      id: id,
      title: 'Работа $id',
      description: '',
      status: 'todo',
      startDate: day,
      deadline: to,
      startTime: start,
      endTime: end,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DayPlanChart(
            firstDay: DateTime(2027, 1, 31),
            lastDay: DateTime(2027, 2, 1),
            tasks: [
              item(1, null),
              item(2, '12:00'),
              item(3, '16:00:00'),
              item(4, '16:00', start: '18:00', day: '2027-01-31'),
              item(
                5,
                '16:00',
                start: '18:00',
                day: '2027-01-30',
                to: '2027-02-02',
              ),
              item(6, '16:00', start: '15:45'),
            ],
            schedule: const [],
            projects: const [],
            onTaskTap: (t) => clicked.add(t.id),
            onScheduleTap: (_) {},
          ),
        ),
      ),
    );
    Rect bar(int id) =>
        tester.getRect(find.byKey(ValueKey('day-plan-task-$id')));
    final width = bar(1).width;
    expect(bar(2).width, closeTo(width / 2, .01));
    expect(bar(3).width, closeTo(width * 2 / 3, .01));
    expect(bar(4).left, closeTo(bar(1).left - width / 4, .01));
    expect(bar(4).right, closeTo(bar(3).right, .01));
    expect(bar(5).width, closeTo(width * 2, .01));
    expect(bar(6).width, closeTo(width / 96, .01));
    await tester.tapAt(bar(6).center + const Offset(0, 12));
    expect(clicked, [6]);
  });

  testWidgets('two tasks on the same day use separate horizontal lanes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DayPlanChart(
            firstDay: DateTime(2026, 11, 23),
            lastDay: DateTime(2026, 11, 29),
            projects: const [],
            schedule: const [],
            tasks: const [
              Task(
                id: 1,
                title: 'Зубной',
                description: '',
                status: 'todo',
                startDate: '2026-11-25',
                deadline: '2026-11-25',
              ),
              Task(
                id: 2,
                title: 'Проект',
                description: '',
                status: 'todo',
                startDate: '2026-11-24',
                deadline: '2026-11-27',
              ),
            ],
            onTaskTap: (_) {},
            onScheduleTap: (_) {},
          ),
        ),
      ),
    );
    final dentist = find.byKey(const ValueKey('day-plan-task-1'));
    final project = find.byKey(const ValueKey('day-plan-task-2'));
    expect(dentist, findsOneWidget);
    expect(project, findsOneWidget);
    expect(find.text('Зубной'), findsOneWidget);
    expect(find.text('Проект'), findsOneWidget);
    expect(tester.getTopLeft(dentist).dy, isNot(tester.getTopLeft(project).dy));
    expect(
      tester.getSize(project).width,
      greaterThan(tester.getSize(dentist).width * 3),
    );
  });
}
