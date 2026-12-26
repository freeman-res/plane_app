import 'package:worknotes/features/tasks/weekly_stats_page.dart';
import 'package:flutter/services.dart';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:worknotes/features/tasks/tasks_page.dart';
import 'package:worknotes/features/tasks/monthly_analytics_page.dart';
import 'package:worknotes/mobile/android_ui.dart';
import 'package:worknotes/ui/app_theme.dart';

void main() {
  testWidgets('Windows: узкое окно сохраняет обычную сводку', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      tester.view.physicalSize = const Size(393, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(
            body: WeeklyStatsPage(tasks: [], projects: []),
          ),
        ),
      );
      expect(find.byType(MobileMetric), findsNothing);
      expect(find.text('Задач нет'), findsNWidgets(7));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('Склонения', () {
    expect([1, 2, 11, 21, 114].map(taskCount), [
      '1 задача',
      '2 задачи',
      '11 задач',
      '21 задача',
      '114 задач',
    ]);
  });
  for (final width in [320.0, 393.0, 430.0]) {
    testWidgets('Android: сводка, доска, меню и план $width', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('worknotes/deadlines'),
          (call) async => true,
        );
        tester.view.physicalSize = Size(width, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetViewInsets);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final today = DateTime.now().toIso8601String().substring(0, 10);
        final client = MockClient((request) async {
          final data = switch (request.url.path) {
            '/tasks' => [
              {
                'id': 1,
                'title': 'Собрать экран карты и проверить масштабирование',
                'description': 'Тест',
                'deadline': today,
                'status': 'todo',
                'is_overdue': true,
                'priority': 'high',
              },
              {
                'id': 2,
                'title': 'Открытая задача',
                'description': '',
                'status': 'in_progress',
              },
            ],
            '/tasks/timeline' => {'start': today, 'end': today, 'days': []},
            _ => [],
          };
          return http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
        });
        Future<void> settle() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }

        await http.runWithClient(() async {
          await tester.pumpWidget(
            MaterialApp(theme: AppTheme.dark, home: const TasksPage()),
          );
          await settle();
          expect(find.text('Сводка недели'), findsOneWidget);
          expect(find.text('Пн'), findsOneWidget);
          expect(find.textContaining('Собрать экран'), findsOneWidget);
          Future<void> tap(String text) async {
            await tester.tap(find.text(text).first);
            await settle();
          }

          await tap('Задачи');
          await tester.tap(find.byTooltip('Новая задача').first);
          await settle();
          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          await settle();
          expect(find.text('Название'), findsOneWidget);
          tester.view.resetViewInsets();
          Navigator.of(tester.element(find.text('Название'))).pop();
          await settle();
          await tap('Собрать экран карты и проверить масштабирование');
          expect(find.text('Перенести срок'), findsOneWidget);
          Navigator.of(tester.element(find.text("Перенести срок").first)).pop();
          await settle();
          await tester.fling(
            find.text('Сделать · 1'),
            const Offset(-220, 0),
            1100,
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text('Открытая задача'), findsOneWidget);
          await tester.tap(find.byTooltip('Фильтры и сортировка'));
          await settle();
          await tap('План');
          expect(find.text('День'), findsOneWidget);
          expect(find.textContaining('Собрать экран'), findsOneWidget);
          await tap('Неделя');
          await tap('Показать список');
          expect(find.text('Занятия и сроки задач'), findsOneWidget);
          await tap('Показать шкалу');
          await tap('День');
          await tap('Заметки');
          expect(find.byTooltip('Новая заметка'), findsOneWidget);
          await tester.tap(find.byTooltip('Новая заметка'));
          await settle();
          expect(find.text('Форматирование'), findsOneWidget);
          await tap('Форматирование');
          await tester.pumpWidget(
            MaterialApp(
              key: const ValueKey('analytics'),
              theme: AppTheme.dark,
              home: Scaffold(
                body: MonthlyAnalyticsPage(
                  tasks: const [],
                  projects: const [],
                  projectId: null,
                  onProjectChanged: (_) {},
                  onOpenTask: (_) {},
                ),
              ),
            ),
          );
          await settle();
          expect(
            tester.getTopLeft(find.text('Создано')).dy,
            tester.getTopLeft(find.text('В плане')).dy,
          );
        }, () => client);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
