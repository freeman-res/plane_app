import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:worknotes/core/api_client.dart';
import 'package:worknotes/features/schedule/schedule_entry.dart';
import 'package:worknotes/features/tasks/calendar_month.dart';
import 'package:worknotes/features/tasks/task.dart';
import 'package:worknotes/features/tasks/task_timeline.dart';
import 'package:worknotes/features/tasks/timeline_layout.dart';

void main() {
  test('overlaps use columns and adjacent intervals reuse width', () {
    final slots = layoutTimeline(const [
      TimelineInterval(600, 780),
      TimelineInterval(630, 690),
      TimelineInterval(780, 840),
      TimelineInterval(690, 720),
    ]);
    final byIndex = {for (final slot in slots) slot.index: slot};
    expect(byIndex[0]!.columns, 2);
    expect(byIndex[1]!.column, 1);
    expect(byIndex[3]!.column, 1);
    expect(byIndex[2]!.columns, 1);
    expect(minuteOfDay('10:30:00'), 630);
    expect(minuteOfDay('10:30:30'), closeTo(630.5, .0001));
    expect(
      () => layoutTimeline(const [TimelineInterval(700, 600)]),
      throwsArgumentError,
    );
  });

  testWidgets('event height is its actual duration and overlaps share a day', (
    tester,
  ) async {
    final selected = <String>[];
    final date = DateTime(2027, 2, 1);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TaskTimeline(
              start: date,
              end: date,
              week: false,
              loading: false,
              error: null,
              days: const [
                CalendarDay(
                  date: '2027-02-01',
                  tasks: [
                    Task(
                      id: 1,
                      title: 'Long task',
                      description: '',
                      status: 'todo',
                      deadline: '2027-02-01',
                      startTime: '10:00',
                      endTime: '13:00',
                    ),
                    Task(
                      id: 3,
                      title: 'Короткая',
                      description: '',
                      status: 'todo',
                      deadline: '2027-02-01',
                      startTime: '09:00',
                      endTime: '09:15',
                    ),
                    Task(
                      id: 2,
                      title: 'All day',
                      description: '',
                      status: 'todo',
                      deadline: '2027-02-01',
                    ),
                  ],
                  schedule: [
                    ScheduleOccurrence(
                      scheduleId: 2,
                      title: 'Class',
                      description: '',
                      date: '2027-02-01',
                      startTime: '10:30',
                      endTime: '11:30',
                    ),
                  ],
                ),
              ],
              onNavigate: (_) {},
              onToday: () {},
              onDateSelected: (_) {},
              onWeekChanged: (_) {},
              onRetry: () {},
              onTaskTap: (task) => selected.add(task.title),
              onScheduleTap: (event) => selected.add(event.title),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final task = tester.getSize(find.byKey(const ValueKey('timeline-task-1')));
    final classEvent = tester.getSize(
      find.byKey(const ValueKey('timeline-schedule-2-2027-02-01')),
    );
    expect(task.height, closeTo(3 * 64, .1));
    expect(classEvent.height, closeTo(64, .1));
    expect(task.width, closeTo(classEvent.width, .1));
    expect(find.text('All day'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('timeline-task-1')));
    expect(selected, ['Long task']);
    final short = find.byKey(const ValueKey('timeline-task-3'));
    expect(tester.getSize(short).height, closeTo(16, .01));
    await tester.tapAt(tester.getCenter(short) + const Offset(0, 18));
    await tester.pumpAndSettle();
    expect(selected.last, 'Короткая');
  });

  test('loads a week across a month boundary from the API', () async {
    final api = ApiClient(
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/tasks/timeline');
        expect(request.url.queryParameters, {
          'start': '2027-01-28',
          'end': '2027-02-03',
          'project_id': '3',
          'include_schedule': 'true',
        });
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'start': '2027-01-28',
              'end': '2027-02-03',
              'days': [
                {
                  'date': '2027-02-01',
                  'tasks': [
                    {
                      'id': 9,
                      'title': 'Prepare',
                      'description': '',
                      'status': 'todo',
                      'start_time': '10:00:00',
                      'end_time': '11:00:00',
                    },
                  ],
                  'schedule': [],
                },
              ],
            }),
          ),
          200,
        );
      }),
    );
    final result = await api.getTimeline(
      start: '2027-01-28',
      end: '2027-02-03',
      projectId: 3,
      includeSchedule: true,
    );
    expect(result.days.single.tasks.single.startTime, '10:00:00');
    api.close();
  });
}
