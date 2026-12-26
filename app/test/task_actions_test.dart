import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:worknotes/core/api_client.dart';
import 'package:worknotes/features/projects/project.dart';
import 'package:worknotes/features/tasks/task_dialog.dart';
import 'package:worknotes/features/schedule/schedule_page.dart';
import 'package:worknotes/features/tasks/quick_subtasks.dart';
import 'package:worknotes/features/tasks/task.dart';
import 'package:worknotes/features/tasks/task_calendar.dart';
import 'package:worknotes/features/tasks/task_files_dialog.dart';
import 'package:worknotes/features/tasks/tasks_page.dart';
import 'package:worknotes/ui/app_theme.dart';

const root = Task(
  id: 1,
  title: 'Доклад',
  description: '',
  status: 'todo',
  projectId: 3,
);
final today = DateTime.now().toIso8601String().substring(0, 10);
http.Response json(Object value, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(value)), status);

void size(WidgetTester tester, TargetPlatform platform) {
  debugDefaultTargetPlatformOverride = platform;
  tester.view.physicalSize = platform == TargetPlatform.windows
      ? const Size(1440, 1000)
      : const Size(320, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    debugDefaultTargetPlatformOverride = null;
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  test('Вложенность 3000 уровней и защита от циклов', () {
    final children = {
      for (var i = 1; i < 3001; i++)
        i: [Task(id: i + 1, title: 'Шаг', description: '', status: 'todo')],
      3001: [root],
    };
    expect(subtaskRows(root.id, children).length, 3000);
  });

  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    testWidgets('$platform: удаление из сводки требует подтверждения', (
      tester,
    ) async {
      size(tester, platform);
      var deleted = false;
      final client = MockClient((req) async {
        if (req.method == 'DELETE') {
          expect(req.url.path, '/tasks/1');
          deleted = true;
          return http.Response('', 204);
        }
        if (req.url.path == '/tasks' && !deleted) {
          return json([
            {
              'id': 1,
              'title': 'Доклад',
              'description': '',
              'deadline': today,
              'status': 'todo',
            },
          ]);
        }
        return json([]);
      });
      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.dark, home: const TasksPage()),
        );
        await tester.pumpAndSettle();
        final delete = find.byTooltip('В корзину · Доклад').first;
        await tester.ensureVisible(delete);
        await tester.tap(delete);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Отмена'));
        await tester.pumpAndSettle();
        expect(deleted, isFalse);
        await tester.tap(delete);
        await tester.pumpAndSettle();
        await tester.tap(find.text('В корзину'));
        await tester.pumpAndSettle();
        expect(deleted, isTrue);
        expect(find.byTooltip('В корзину · Доклад'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }, () => client);
    });
  }

  testWidgets('Проект: раскрытие и закрытие подзадачи без перехода на граф', (
    tester,
  ) async {
    size(tester, TargetPlatform.windows);
    var done = false;
    final client = MockClient((req) async {
      final child = {
        'id': 2,
        'title': 'Проверить',
        'description': '',
        'status': done ? 'done' : 'todo',
        'parent_id': 1,
        'project_id': 3,
      };
      if (req.method == 'PATCH') {
        expect(req.url.path, '/tasks/2');
        expect(jsonDecode(req.body)['status'], 'done');
        done = true;
        return json({...child, 'status': 'done'});
      }
      if (req.url.path == '/projects')
        return json([
          {'id': 3, 'name': 'Курсовой проект'},
        ]);
      if (req.url.path == '/tasks')
        return json([
          {
            'id': 1,
            'project_id': 3,
            'title': 'Доклад',
            'description': '',
            'status': 'todo',
          },
          child,
        ]);
      return json([]);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.dark, home: const TasksPage()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Курсовой проект').first);
      await tester.pumpAndSettle();
      final chip = find.text('Подзадачи · 0/1').first;
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
      final box = find.byKey(const ValueKey('subtask-1-2'));
      await tester.ensureVisible(box);
      await tester.tap(box);
      await tester.pumpAndSettle();
      expect(done, isTrue);
      expect(find.text('Подзадачи · 1/1'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, () => client);
  });

  testWidgets('Файлы на Android: выбор, загрузка, сохранение, удаление', (
    tester,
  ) async {
    size(tester, TargetPlatform.android);
    const channel = MethodChannel('worknotes/notes_files');
    final bytes = Uint8List.fromList([0, 1, 128, 255]);
    const filename = 'Отчёт 1 + 2.xlsx';
    var saved = false;
    var changes = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'pick') {
        expect(call.arguments['task'], isTrue);
        return {'name': filename, 'bytes': bytes};
      }
      expect(call.arguments['bytes'], bytes);
      saved = true;
      return null;
    });
    final api = ApiClient(
      client: MockClient((req) async {
        if (req.method == 'POST') {
          expect(req.url.path, '/tasks/1/attachments');
          expect(req.url.queryParameters['filename'], filename);
          expect(req.bodyBytes, bytes);
          return json({'id': 4, 'filename': filename, 'size': 4}, 201);
        }
        if (req.url.path.endsWith('/4')) {
          if (req.method == 'DELETE') return http.Response('', 204);
          return http.Response.bytes(bytes, 200);
        }
        return json([]);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: TaskFilesDialog(
            api: api,
            task: root,
            onChange: () => changes++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Прикрепить файл'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Сохранить $filename'));
    await tester.pumpAndSettle();
    expect(saved, isTrue);
    await tester.tap(find.byTooltip('Удалить $filename'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(changes, 2);
    expect(find.text('Пока нет вложений'), findsOneWidget);
  });

  testWidgets('Android: сохранение новой задачи с документом в проекте', (
    tester,
  ) async {
    size(tester, TargetPlatform.android);
    const channel = MethodChannel('worknotes/notes_files');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        'name': 'План.md',
        'bytes': Uint8List.fromList([65]),
      },
    );
    TaskDraft? draft;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              child: const Text('Добавить'),
              onPressed: () async {
                draft = await showDialog<TaskDraft>(
                  context: context,
                  builder: (_) => const TaskDialog(
                    projects: [Project(id: 3, name: 'Проект')],
                    selectedProjectId: 3,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Добавить'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Доклад');
    await tester.ensureVisible(find.text('Прикрепить файл'));
    await tester.tap(find.text('Прикрепить файл'));
    await tester.pumpAndSettle();
    expect(find.text('План.md'), findsOneWidget);
    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    expect(draft?.startDate, today);
    expect(draft?.startTime, isNotNull);
    expect(draft?.file?.name, 'План.md');
    expect(draft?.projectId, 3);
  });

  testWidgets('Время дедлайна выбирается отдельно от начала', (tester) async {
    size(tester, TargetPlatform.windows);
    TaskDraft? draft;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              child: const Text('Изменить'),
              onPressed: () async {
                draft = await showDialog<TaskDraft>(
                  context: context,
                  builder: (_) => const TaskDialog(
                    task: Task(
                      id: 41,
                      title: 'Доклад',
                      description: '',
                      status: 'todo',
                      startDate: '2027-01-31',
                      startTime: '19:45',
                      deadline: '2027-02-01',
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Изменить'));
    await tester.pumpAndSettle();
    final button = find.text('Указать время дедлайна');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Время дедлайна'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('До 16:00'), findsOneWidget);
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(draft?.startTime, '19:45');
    expect(draft?.deadline, '2027-02-01');
    expect(draft?.endTime, '16:00');
  });

  testWidgets('Календарь на телефоне: список и возврат в сетку', (
    tester,
  ) async {
    size(tester, TargetPlatform.android);
    int? day;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: TaskCalendar(
              month: DateTime(2027, 2),
              tasksByDay: const {
                1: [root],
              },
              scheduleByDay: const {},
              showSchedule: false,
              selectedDay: null,
              mobile: true,
              loading: false,
              error: null,
              onMonthChanged: (_) {},
              onDaySelected: (value) => day = value,
              onRetry: () {},
              taskBuilder: (task) => Text(task.title),
              onCancelOccurrence: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Список'));
    await tester.pumpAndSettle();
    expect(find.text('Доклад'), findsOneWidget);
    await tester.tap(find.text('Пн, 1.02'));
    await tester.pumpAndSettle();
    expect(day, 1);
    expect(find.text('Пн'), findsOneWidget);
  });

  for (final theme in [AppTheme.dark, AppTheme.light]) {
    testWidgets('Контраст «Без срока» ${theme.brightness}', (tester) async {
      size(tester, TargetPlatform.windows);
      final api = ApiClient(
        client: MockClient(
          (req) async => req.url.path == '/tasks/timeline'
              ? json({'start': today, 'end': today, 'days': []})
              : json([]),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SchedulePage(
              api: api,
              projects: const [],
              onChanged: () {},
              onShowCalendar: () {},
              tasks: const [root],
              onTaskTap: (_) {},
              onCreateTask: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final text = tester.widget<Text>(find.text('Без срока'));
      final fg = text.style!.color!.computeLuminance();
      final bg = theme.scaffoldBackgroundColor.computeLuminance();
      expect(
        fg > bg ? (fg + .05) / (bg + .05) : (bg + .05) / (fg + .05),
        greaterThanOrEqualTo(4.5),
      );
    });
  }
}
