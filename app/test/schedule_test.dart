import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:worknotes/core/api_client.dart';
import 'package:worknotes/features/schedule/schedule_entry.dart';
import 'package:worknotes/features/tasks/calendar_month.dart';

http.Response _utf8Response(String body, int statusCode) => http.Response(
  body,
  statusCode,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  final entry = <String, dynamic>{
    'id': 5,
    'title': 'Матан',
    'description': 'Аудитория 101',
    'project_id': null,
    'first_date': '2026-11-02',
    'ends_on': null,
    'start_time': '10:00:00',
    'end_time': '11:00:00',
    'repeat_every_weeks': 2,
    'excluded_dates': ['2026-11-16'],
  };

  test('calendar parses optional schedule alongside tasks', () {
    final oldResponse = CalendarMonth.fromJson({
      'year': 2026,
      'month': 11,
      'days': [
        {'date': '2026-11-02', 'tasks': <dynamic>[]},
      ],
    });
    expect(oldResponse.days.single.schedule, isEmpty);
    final withSchedule = CalendarMonth.fromJson({
      'year': 2026,
      'month': 11,
      'days': [
        {
          'date': '2026-11-02',
          'tasks': <dynamic>[],
          'schedule': [
            {
              'schedule_id': 5,
              'title': 'Матан',
              'description': '',
              'project_id': null,
              'date': '2026-11-02',
              'start_time': '10:00:00',
              'end_time': '11:00:00',
            },
          ],
        },
      ],
    });
    expect(withSchedule.days.single.schedule.single.title, 'Матан');
    expect(
      scheduleTime(withSchedule.days.single.schedule.single.startTime),
      '10:00',
    );
  });

  test(
    'schedule client sends recurrence and an exception for one date',
    () async {
      final paths = <String>[];
      final client = ApiClient(
        client: MockClient((request) async {
          paths.add('${request.method} ${request.url}');
          if (request.url.path == '/tasks/calendar') {
            expect(request.url.queryParameters['include_schedule'], 'true');
            expect(request.url.queryParameters['project_id'], '3');
            return _utf8Response(
              jsonEncode({'year': 2026, 'month': 11, 'days': []}),
              200,
            );
          }
          if (request.url.path == '/schedule' && request.method == 'POST') {
            final json = jsonDecode(request.body) as Map<String, dynamic>;
            expect(json['repeat_every_weeks'], 2);
            expect(json['first_date'], '2026-11-02');
            expect(json['ends_on'], isNull);
            return _utf8Response(jsonEncode(entry), 201);
          }
          if (request.method == 'DELETE' && request.url.path == '/schedule/5') {
            return http.Response('', 204);
          }
          return _utf8Response(jsonEncode(entry), 200);
        }),
      );

      await client.getCalendar(
        year: 2026,
        month: 11,
        projectId: 3,
        includeSchedule: true,
      );
      final created = await client.createSchedule(
        const ScheduleDraft(
          title: 'Матан',
          description: '',
          projectId: null,
          firstDate: '2026-11-02',
          endsOn: null,
          startTime: '10:00',
          endTime: '11:00',
          repeatEveryWeeks: 2,
        ),
      );
      expect(created.excludedDates, ['2026-11-16']);
      await client.skipScheduleDate(5, '2026-11-23');
      await client.restoreScheduleDate(5, '2026-11-23');
      await client.deleteSchedule(5);
      expect(
        paths
            .where((path) => path.contains('/schedule/5/exceptions/2026-11-23'))
            .length,
        2,
      );
      client.close();
    },
  );

  test('custom interval and separate ICS downloads use the requested scope', () async {
    final paths = <String>[];
    final client = ApiClient(client: MockClient((request) async {
      paths.add(request.url.toString());
      if (request.url.path == '/calendar/export') {
        return http.Response('BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n', 200);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['repeat_unit'], 'day');
      expect(body['repeat_interval'], 21);
      return _utf8Response(jsonEncode({
        ...entry,
        'repeat_unit': 'day',
        'repeat_interval': 21,
      }), 201);
    }));
    final saved = await client.createSchedule(const ScheduleDraft(
      title: 'Матан', description: '', projectId: null,
      firstDate: '2026-11-02', endsOn: null,
      startTime: '10:00', endTime: '11:00', repeatEveryWeeks: 0,
      repeatUnit: 'day', repeatInterval: 21,
    ));
    expect(saved.repeatInterval, 21);
    for (final kind in ['all', 'tasks', 'schedule']) {
      final bytes = await client.exportCalendar(kind: kind, projectId: 3);
      expect(utf8.decode(bytes), contains('BEGIN:VCALENDAR'));
      expect(paths.last, contains('kind=$kind'));
      expect(paths.last, contains('project_id=3'));
    }
    client.close();
  });

  test('calendar import previews bytes and commits only selected events', () async {
    final requests = <http.Request>[];
    final client = ApiClient(client: MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/preview')) {
        expect(request.headers['content-type'], contains('text/calendar'));
        expect(request.body, contains('BEGIN:VCALENDAR'));
        return _utf8Response(jsonEncode({'items': [
          {
            'uid': 'external-1', 'title': 'Матан', 'first_date': '2026-11-02',
            'last_date': '2026-11-02', 'start_time': '10:00',
            'repeat_unit': 'day', 'repeat_interval': 21,
            'issue': null, 'duplicate': false,
          },
        ]}), 200);
      }
      final data = jsonDecode(request.body) as Map<String, dynamic>;
      expect(data['items'], [
        {'uid': 'external-1', 'kind': 'schedule'},
      ]);
      return _utf8Response(jsonEncode({'tasks': 0, 'schedule': 1, 'skipped': 0}), 200);
    }));
    const source = 'BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n';
    final items = await client.previewCalendarImport(utf8.encode(source));
    expect(items.single.repeatInterval, 21);
    expect(items.single.canImport, true);
    final result = await client.importCalendar(source, {'external-1': 'schedule'});
    expect(result['schedule'], 1);
    expect(requests.map((request) => request.url.path), [
      '/calendar/import/preview', '/calendar/import',
    ]);
    client.close();
  });

  test('invalid ICS message is shown instead of a generic HTTP status', () async {
    final client = ApiClient(client: MockClient((request) async =>
        _utf8Response(jsonEncode({'detail': 'Это не календарь ICS'}), 422)));
    await expectLater(
      client.previewCalendarImport(utf8.encode('bad data')),
      throwsA(predicate((error) => error.toString().contains('Это не календарь ICS'))),
    );
    client.close();
  });
}
