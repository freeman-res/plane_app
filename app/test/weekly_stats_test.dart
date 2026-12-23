import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worknotes/features/tasks/task.dart';
import 'package:worknotes/features/tasks/weekly_stats_page.dart';
import 'package:worknotes/ui/app_theme.dart';

void main() {
  testWidgets('today stays readable after selecting another day', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final today = DateTime.now();
    final task = Task(
      id: 1,
      title: 'Проверить отчёт',
      description: '',
      status: 'todo',
      deadline: today.toIso8601String(),
      isOverdue: true,
    );
    for (final theme in [AppTheme.dark, AppTheme.light]) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(theme.brightness),
          theme: theme,
          home: Scaffold(
            body: WeeklyStatsPage(tasks: [task], projects: const []),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final preview = find.text('• Проверить отчёт');
      final todayCard = find.ancestor(of: preview, matching: find.byType(Card));
      final card = tester.widget<Card>(todayCard);
      expect(card.color, isNot(AppTheme.lime));
      expect((card.shape! as RoundedRectangleBorder).side.width, 1.8);
      expect(
        tester.widget<Text>(preview).style!.color,
        theme.brightness == Brightness.dark
            ? const Color(0xFFFF8196)
            : const Color(0xFFB73548),
      );
      expect(find.text('Задач нет'), findsNWidgets(6));
      expect(find.text('Показать задачи →'), findsOneWidget);
      await tester.tap(find.text('Задач нет').first);
      await tester.pumpAndSettle();
      expect(tester.widget<Card>(todayCard).color, card.color);
      expect(find.text('На этот день задач нет'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
