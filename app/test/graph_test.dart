import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'dart:io';

import 'package:worknotes/features/graph/graph_positions.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worknotes/core/api_client.dart';
import 'package:worknotes/app.dart';
import 'package:worknotes/features/graph/graph_model.dart';
import 'package:worknotes/features/graph/graph_layout.dart';
import 'package:worknotes/ui/app_theme.dart';
import 'package:worknotes/features/graph/graph_page.dart';
import 'package:worknotes/features/tasks/task.dart';

Map<String, dynamic> data(int count) => {
  'first_day': '2026-12-01',
  'day': '2026-12-17',
  'today': '2026-12-17',
  'critical_minutes': 0,
  'critical_path': [],
  'links': [],
  'projects': [
    {'id': 1, 'name': 'Field'},
  ],
  'tasks': [
    for (var i = 1; i <= count; i++)
      {
        'id': i,
        'title': 'Job $i',
        'parent_id': i == 1 ? null : i - 1,
        'status': i == count ? 'done' : 'todo',
        'project_id': i == 1 ? 1 : null,
      },
  ],
  'notes': [
    {'id': 1, 'title': 'Log'},
  ],
  'note_tasks': [
    {'task_id': count, 'note_id': 1},
  ],
};

void main() {
  test('deep task tree progress, collapsing and local graph', () {
    final graph = TaskGraph(data(1501));
    expect(graph.progress['t1'], (1, 1500));
    expect(graph.branch('t2').length, 1500);
    expect(graph.nearby('t1', 2), {'p1', 't1', 't2', 't3'});
    expect(graph.tree(graph.nodes.keys.toSet(), {}).last, ('t1501', 1500));
    expect(graph.tree(graph.nodes.keys.toSet(), {'t2'}).length, 2);
  });

  test('hierarchy uses parent edges before project edges at any depth', () {
    final graph = TaskGraph(data(1501));
    final points = hierarchyLayout(
      graph.nodes.keys.toList(),
      graph.edges,
      Offset.zero,
    );
    expect(points.length, graph.nodes.length);
    expect(points['p1']!.dx, lessThan(points['t1']!.dx));
    expect(points['t1501']!.dx, greaterThan(points['t1500']!.dx));
    expect(points['n1']!.dx, greaterThan(points['t1501']!.dx));
  });
  test('light and dark surface text stays legible', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final s = theme.colorScheme;
      for (final (a, b) in [
        (s.surface, s.onSurface),
        (s.primary, s.onPrimary),
        (s.secondaryContainer, s.onSecondaryContainer),
      ]) {
        final values = [a.computeLuminance(), b.computeLuminance()]..sort();
        expect(
          (values.last + .05) / (values.first + .05),
          greaterThanOrEqualTo(4.5),
        );
      }
    }
  });

  testWidgets('WorkNotes switches the active app theme from the sidebar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const WorkNotesApp());
    await tester.pumpAndSettle();
    for (final choice in {
      'Тёмная': ThemeMode.dark,
      'Светлая': ThemeMode.light,
      'Как в системе': ThemeMode.system,
    }.entries) {
      await tester.tap(find.byTooltip('Тема оформления').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice.key).last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        choice.value,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  Future<void> mount(
    WidgetTester tester,
    List<http.Request> writes, {
    GraphPositions? positions,
    ValueChanged<int>? opened,
  }) async {
    final api = ApiClient(
      client: MockClient((req) async {
        if (req.method == 'GET') {
          expect(req.url.path, '/graph');
          return http.Response(jsonEncode(data(3)), 200);
        }
        writes.add(req);
        return http.Response('{}', 201);
      }),
    );
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GraphPage(
            positions: positions,
            api: api,
            tasks: [
              for (var i = 1; i <= 3; i++)
                Task(id: i, title: 'Job $i', description: '', status: 'todo'),
            ],
            onEdit: (task) async {
              opened?.call(task.id);
            },
            onOpenNote: (_) async {},
            onCreate: (_, _) async {},
            onProject: (_) {},
            onChanged: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Карта: фокус, пробел и Enter работают без мыши', (tester) async {
    final opened = <int>[];
    await mount(tester, [], opened: opened.add);
    final node = find.byKey(const ValueKey('graph-focus-t1'));
    final target = Focus.of(
      tester.element(
        find.descendant(of: node, matching: find.byType(MouseRegion)).first,
      ),
    );
    target.requestFocus();
    await tester.pumpAndSettle();
    expect(target.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(opened, [1]);
  });

  testWidgets('Android: скрытие и возврат инструментов карты', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await mount(tester, []);
      await tester.tap(find.byTooltip('Инструменты карты'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('История по дням'), findsOneWidget);
      await tester.tap(find.byTooltip('Скрыть панели'));
      await tester.pumpAndSettle();
      expect(find.text('Карта связей'), findsNothing);
      await tester.tap(find.byTooltip('Вернуть панели'));
      await tester.pumpAndSettle();
      expect(find.text('Карта связей'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('rotate, zoom, reset and switch layout without API writes', (
    tester,
  ) async {
    final writes = <http.Request>[];
    await mount(tester, writes);
    final node = find.byKey(const ValueKey('node-t2'));
    Offset point() => tester.getCenter(node);
    final before = point();
    for (final action in [
      'Повернуть вправо',
      'Повернуть влево',
      'Приблизить',
      'Отдалить',
      'Сбросить расположение',
    ]) {
      await tester.tap(find.byTooltip(action));
      await tester.pumpAndSettle();
      if (action == 'Повернуть вправо')
        expect((point() - before).distance, greaterThan(1));
    }
    expect((point() - before).distance, lessThan(1));
    await tester.tap(find.text('Схема'));
    await tester.pumpAndSettle();
    expect(
      point().dx,
      greaterThan(tester.getCenter(find.byKey(const ValueKey('node-t1'))).dx),
    );
    await tester.tap(find.text('Граф'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
  });

  testWidgets('map selects, opens local graph and switches to tree on phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await mount(tester, []);
    await tester.tap(find.text('Job 1'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Подзадачи · 1 из 2'), findsOneWidget);
    await tester.ensureVisible(find.text('Окружение'));
    await tester.tap(find.text('Окружение'));
    await tester.pumpAndSettle();
    expect(find.text('Job 3'), findsNothing);
    await tester.tap(find.text('Дерево'));
    await tester.pumpAndSettle();
    expect(find.text('Уровень 2 · 1 из 1'), findsOneWidget);
    expect(find.text('Уровень 3 · Готово'), findsOneWidget);
  });

  testWidgets('reparenting a task sends the child id and the new parent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final writes = <http.Request>[];
    await mount(tester, writes);
    await tester.tap(find.text('Дерево'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Job 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Связать'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.tap(find.descendant(of: dialog, matching: find.text('Job 1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Связано с').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сделать подзадачей у').last);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('Связать')),
    );
    await tester.pumpAndSettle();
    expect(writes.single.method, 'PATCH');
    expect(writes.single.url.path, '/tasks/3');
    expect(jsonDecode(writes.single.body), {'parent_id': 1});
  });

  testWidgets('drag creates a confirmed link between two tasks', (
    tester,
  ) async {
    final writes = <http.Request>[];
    await mount(tester, writes);
    await tester.tap(find.byTooltip('Создание связей перетаскиванием'));
    await tester.pumpAndSettle();
    Offset center(String id) {
      final finder = find.byKey(ValueKey('node-$id'));
      return tester.getCenter(
        find.descendant(of: finder, matching: find.byType(Icon)).first,
      );
    }

    final start = center('t1'), end = center('t3');
    final drag = await tester.startGesture(start);
    await drag.moveTo((start + end) / 2);
    await tester.pump();
    await drag.moveTo(end);
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.text('Новая связь'), findsOneWidget);
    expect(writes, isEmpty);
    await tester.tap(find.text('Связать'));
    await tester.pumpAndSettle();
    expect(writes.single.url.path, '/task-links');
    expect(jsonDecode(writes.single.body), {
      'source': 1,
      'target': 3,
      'kind': 'related',
    });
  });
  testWidgets(
    'project drag moves its tasks together and dropping a task assigns it',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final writes = <http.Request>[];
      await mount(tester, writes);
      Offset center(String id) => tester.getCenter(
        find
            .descendant(
              of: find.byKey(ValueKey('node-$id')),
              matching: find.byType(Icon),
            )
            .first,
      );
      final project = center('p1');
      final task = center('t1');
      final outside = center('t2');
      await tester.dragFrom(project, const Offset(45, 28));
      await tester.pumpAndSettle();
      final delta = center('p1') - project;
      expect(delta.distance, greaterThan(10));
      expect((center('t1') - task - delta).distance, lessThan(1));
      expect(center('t2'), outside);
      expect(writes, isEmpty);

      Future<void> dropOnFolder() async {
        final start = center('t2'), end = center('p1');
        final drag = await tester.startGesture(start);
        await drag.moveTo((start + end) / 2);
        await tester.pump();
        await drag.moveTo(end);
        await tester.pump();
        expect(find.byIcon(Icons.create_new_folder_outlined), findsOneWidget);
        await drag.up();
        await tester.pumpAndSettle();
        expect(find.text('Переместить задачу в проект?'), findsOneWidget);
        expect(writes, isEmpty);
      }

      await dropOnFolder();
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(center('t2'), outside);
      expect(writes, isEmpty);
      await dropOnFolder();
      await tester.tap(find.text('Переместить'));
      await tester.pumpAndSettle();
      expect(writes.single.method, 'PATCH');
      expect(writes.single.url.path, '/tasks/2');
      expect(jsonDecode(writes.single.body), {'project_id': 1});
    },
  );
  testWidgets(
    'manual layout survives reopening and reset restores automatic placement',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('wn-placement-');
      addTearDown(() => dir.deleteSync(recursive: true));
      Future<void> reopen() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await mount(tester, [], positions: GraphPositions(dir));
      }

      Offset project() =>
          tester.getCenter(find.byKey(const ValueKey('node-p1')));
      await reopen();
      final initial = project();
      await tester.dragFrom(project(), const Offset(81, 35));
      await tester.pumpAndSettle();
      final moved = project();
      expect((initial - moved).distance, greaterThan(20));
      await reopen();
      expect((project() - moved).distance, lessThan(1));
      await tester.tap(find.byTooltip('Сбросить расположение'));
      await tester.pumpAndSettle();
      await reopen();
      expect((project() - initial).distance, lessThan(1));
    },
  );
}
