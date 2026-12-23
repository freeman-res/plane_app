import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worknotes/core/api_client.dart';
import 'package:worknotes/features/schedule/occurrence_actions.dart';
import 'package:worknotes/features/schedule/schedule_entry.dart';
import 'package:worknotes/features/tasks/task_create_shortcuts.dart';
import 'package:worknotes/features/tasks/task_dialog.dart';
import 'package:worknotes/features/tasks/template_dialog.dart';
import 'package:worknotes/features/tasks/task_templates.dart';
import 'package:worknotes/features/tasks/monthly_analytics_page.dart';
import 'package:worknotes/features/tasks/task.dart';

void main() {
  testWidgets('shortcuts distinguish new task, template and project', (
    tester,
  ) async {
    final actions = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: TaskCreateShortcuts(
          onCreate: () => actions.add('task'),
          onProject: () => actions.add('project'),
          onTemplates: () => actions.add('templates'),
          child: const Scaffold(body: TextField(autofocus: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(actions, ['templates', 'project']);
  });

  testWidgets('create a series every 21 days in the task form', (tester) async {
    TaskDraft? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<TaskDraft>(
                  context: context,
                  builder: (_) => const TaskDialog(),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Review');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Один раз').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Один раз').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Каждые N дней').last);
    await tester.pumpAndSettle();
    final interval = find.byType(TextFormField).at(3);
    await tester.ensureVisible(interval);
    await tester.enterText(interval, '21');
    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    expect(result?.repeat, {
      'repeat_unit': 'day',
      'repeat_interval': 21,
      'count': 4,
    });
  });

  testWidgets('save a reusable template and select it', (tester) async {
    TaskTemplate? chosen;
    final api = ApiClient(
      client: MockClient((req) async {
        expect(req.url.path, '/task-templates');
        if (req.method == 'GET') return http.Response('[]', 200);
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['titles'], ['One', 'Two']);
        return http.Response(jsonEncode({...body, 'id': 42}), 201);
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                chosen = await showDialog<TaskTemplate>(
                  context: context,
                  builder: (_) => TemplateDialog(api: api),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Новый набор'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Plan');
    await tester.enterText(find.byType(TextFormField).last, 'One\n\nTwo');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plan'));
    await tester.pumpAndSettle();
    expect(chosen?.id, 42);
  });

  testWidgets('editing a moved lesson keeps the original series date', (
    tester,
  ) async {
    String? path;
    final api = ApiClient(
      client: MockClient((req) async {
        path = req.url.path;
        expect(req.method, 'PUT');
        expect(jsonDecode(req.body)['date'], '2028-02-01');
        expect(jsonDecode(req.body)['title'], 'Seminar');
        return http.Response('', 204);
      }),
    );
    addTearDown(api.close);
    const lesson = ScheduleOccurrence(
      scheduleId: 7,
      title: 'Math',
      description: '',
      date: '2028-02-01',
      originalDate: '2028-01-31',
      startTime: '10:00',
      endTime: '11:00',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showOccurrenceActions(
                context,
                lesson,
                api,
                (action) => action(),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Изменить только'));
    await tester.pumpAndSettle();
    expect(find.text('Повторять'), findsNothing);
    await tester.enterText(find.byType(TextFormField).first, 'Seminar');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(path, '/schedule/7/occurrences/2028-01-31');
  });

  testWidgets('month counts actual completions independently of deadlines', (
    tester,
  ) async {
    final now = DateTime.now();
    final due = DateTime(now.year, now.month, 3).toIso8601String();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MonthlyAnalyticsPage(
            tasks: [
              Task(
                id: 1,
                title: 'No deadline',
                description: '',
                status: 'done',
                completedAt: now,
              ),
              Task(
                id: 2,
                title: 'Early',
                description: '',
                status: 'done',
                deadline: due,
                completedAt: DateTime(now.year, now.month - 1, 1),
              ),
              Task(
                id: 3,
                title: 'Legacy',
                description: '',
                status: 'done',
                deadline: due,
              ),
            ],
            projects: const [],
            projectId: null,
            onProjectChanged: (_) {},
            onOpenTask: (_) {},
          ),
        ),
      ),
    );
    final card = find.ancestor(
      of: find.text('Готово'),
      matching: find.byType(Card),
    );
    expect(find.descendant(of: card, matching: find.text('1')), findsOneWidget);
  });
}
