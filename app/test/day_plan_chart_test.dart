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
