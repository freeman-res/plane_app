import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worknotes/core/api_client.dart';
import 'package:worknotes/features/tasks/deadline_countdown.dart';
import 'package:worknotes/features/tasks/task.dart';
import 'package:worknotes/features/tasks/task_create_shortcuts.dart';

void main() {
  test('counts calendar days, including leap dates and overdue dates', () {
    const task = Task(
      id: 1,
      title: 'Trip',
      description: '',
      status: 'todo',
      deadline: '2028-03-01',
    );
    expect(task.daysUntilDeadline(today: DateTime(2028, 2, 28, 23)), 2);
    expect(task.daysUntilDeadline(today: DateTime(2028, 2, 29, 1)), 1);
    expect(task.daysUntilDeadline(today: DateTime(2028, 3, 1)), 0);
    expect(task.daysUntilDeadline(today: DateTime(2028, 3, 2)), -1);
    expect(deadlineCountdownLabel(1), 'Остался 1 день');
    expect(deadlineCountdownLabel(21), 'Остался 21 день');
    expect(deadlineCountdownLabel(2), 'Осталось 2 дня');
    expect(deadlineCountdownLabel(11), 'Осталось 11 дней');
    expect(deadlineCountdownLabel(0), 'Сегодня');
    expect(deadlineCountdownLabel(-5), 'Просрочено на 5 дней');
    const withoutDate = Task(
      id: 2,
      title: 'Anytime',
      description: '',
      status: 'todo',
    );
    expect(withoutDate.daysUntilDeadline(), isNull);
  });

  testWidgets('Ctrl+N opens new task while the app has focus', (tester) async {
    var count = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: TaskCreateShortcuts(
          onCreate: () => count++,
          child: const Scaffold(body: TextField()),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    expect(count, 0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(count, 1);
  });

  test(
    'template creates tasks with one request in the selected project',
    () async {
      final api = ApiClient(
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/tasks/batch');
          expect(jsonDecode(request.body), {
            'tasks': [
              {'title': 'Documents', 'project_id': 3},
              {'title': 'Tickets', 'project_id': 3},
            ],
          });
          return http.Response.bytes(
            utf8.encode(
              jsonEncode([
                {
                  'id': 1,
                  'title': 'Documents',
                  'description': '',
                  'status': 'todo',
                  'project_id': 3,
                },
                {
                  'id': 2,
                  'title': 'Tickets',
                  'description': '',
                  'status': 'todo',
                  'project_id': 3,
                },
              ]),
            ),
            201,
          );
        }),
      );
      final created = await api.createTaskBatch([
        'Documents',
        'Tickets',
      ], projectId: 3);
      expect(created.map((task) => task.title), ['Documents', 'Tickets']);
      api.close();
    },
  );
}
