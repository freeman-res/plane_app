import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../features/tasks/task_attachment.dart';

import 'package:http/http.dart' as http;

import '../features/tasks/task.dart';
import '../features/tasks/task_templates.dart';
import '../features/tasks/checklist_item.dart';
import '../features/tasks/calendar_month.dart';
import '../features/tasks/timeline_period.dart';
import '../features/projects/project.dart';
import '../features/notes/note.dart';
import '../features/schedule/schedule_entry.dart';
import '../features/schedule/calendar_import_models.dart';

// Для Windows адрес по умолчанию указывает на FastAPI на этом же компьютере.
// Для Android адрес можно переопределить через --dart-define=API_BASE_URL=...
const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://127.0.0.1:8000',
);

class ApiException implements Exception {
  const ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({http.Client? client, String baseUrl = apiBaseUrl})
    : _client = client ?? http.Client(),
      _baseUrl = Uri.parse(baseUrl);

  final http.Client _client;
  final Uri _baseUrl;
  static const _timeout = Duration(seconds: 10);

  Uri _taskFiles(int taskId, [int? fileId]) =>
      _uri('/tasks/$taskId/attachments${fileId == null ? '' : '/$fileId'}');

  Future<List<TaskAttachment>> getTaskFiles(int taskId) async {
    final response = await _send(_client.get(_taskFiles(taskId)));
    final rows = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return rows.map((row) => TaskAttachment.fromJson(row)).toList();
  }

  Future<TaskAttachment> uploadTaskFile(int taskId, String name, Uint8List bytes) async {
    final uri = _taskFiles(taskId).replace(queryParameters: {'filename': name});
    final response = await _send(_client.post(uri,
        headers: {'Content-Type': 'application/octet-stream'}, body: bytes),
        timeout: const Duration(minutes: 2));
    return TaskAttachment.fromJson(jsonDecode(utf8.decode(response.bodyBytes)));
  }

  Future<Uint8List> downloadTaskFile(int taskId, int fileId) async =>
      (await _send(_client.get(_taskFiles(taskId, fileId)),
          timeout: const Duration(minutes: 2))).bodyBytes;

  Future<void> deleteTaskFile(int taskId, int fileId) async {
    await _send(_client.delete(_taskFiles(taskId, fileId)));
  }

  Future<List<ChecklistItem>> getChecklist(int taskId) async {
    final response = await _send(_client.get(_uri('/tasks/$taskId/checklist')));
    final data = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
    return data
        .map((item) => ChecklistItem.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<ChecklistItem> addChecklistItem(int taskId, String text) async {
    final response = await _send(_client.post(
      _uri('/tasks/$taskId/checklist'),
      headers: {'Content-Type': 'application/json; charset=utf-8'},
      body: jsonEncode({'text': text}),
    ));
    return ChecklistItem.fromJson(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  Future<ChecklistItem> updateChecklistItem(
    int taskId,
    int itemId, {
    String? text,
    bool? isDone,
  }) async {
    final response = await _send(_client.patch(
      _uri('/tasks/$taskId/checklist/$itemId'),
      headers: {'Content-Type': 'application/json; charset=utf-8'},
      body: jsonEncode({if (text != null) 'text': text, if (isDone != null) 'is_done': isDone}),
    ));
    return ChecklistItem.fromJson(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  Future<void> deleteChecklistItem(int taskId, int itemId) async {
    await _send(_client.delete(_uri('/tasks/$taskId/checklist/$itemId')));
  }

  Uri _uri(String path) => _baseUrl.resolve(path);

  Future<http.Response> _send(Future<http.Response> request, {Duration timeout = _timeout}) async {
    late final http.Response response;
    try {
      response = await request.timeout(timeout);
    } on TimeoutException {
      throw const ApiException(
        'Нет связи с сервером. Проверь, что FastAPI запущен на порту 8000.',
      );
    } on http.ClientException {
      throw const ApiException(
        'Нет связи с сервером. Проверь, что FastAPI запущен на порту 8000.',
      );
    }
    if (response.statusCode >= 400) {
      try {
        final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final detail = body['detail'];
        if (detail is String && detail.isNotEmpty) throw ApiException(detail);
      } on FormatException {
        // Keep the status code if the response has no JSON error details.
      } on TypeError {
        // The server did not return an object with a readable detail.
      }
      throw ApiException('Ошибка сервера: ${response.statusCode}');
    }
    return response;
  }

  Future<Map<String, dynamic>> getGraph({String? day, int? project}) async {
    final url = _uri('/graph').replace(queryParameters: {
      if (day != null) 'day': day,
      if (project != null) 'project_id': project.toString(),
    });
    final response = await _send(_client.get(url));
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<void> setParent(int child, int? parent) async {
    await _send(_client.patch(_uri('/tasks/$child'),
      headers: {'Content-Type':'application/json; charset=utf-8'},
      body: jsonEncode({'parent_id':parent})));
  }

  Future<void> connectTasks(int source, int target, String kind) async {
    await _send(_client.post(_uri('/task-links'),
      headers: {'Content-Type':'application/json; charset=utf-8'},
      body: jsonEncode({'source':source,'target':target,'kind':kind})));
  }

  Future<void> disconnectTasks(int id) async {
    await _send(_client.delete(_uri('/task-links/$id')));
  }

  Future<List<Task>> getTasks({
    int? projectId,
    String? sortBy,
    bool descending = false,
    String? status,
    String? priority,
    String? tag,
    bool? overdue,
  }) async {
    final uri = _uri('/tasks');
    final query = <String, String>{
      if (projectId != null) 'project_id': '$projectId',
      if (sortBy != null) ...{'sort_by': sortBy, 'descending': '$descending'},
      if (status != null) 'status': status,
      if (priority != null) 'priority': priority,
      if (tag != null) 'tag': tag,
      if (overdue != null) 'overdue': '$overdue',
    };
    final response = await _send(
      _client.get(query.isEmpty ? uri : uri.replace(queryParameters: query)),
    );
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
      return data
          .map((item) => Task.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      throw const ApiException('Сервер вернул неверный список задач.');
    }
  }

  Future<List<Task>> getOverdueTasks({int? projectId}) async {
    final uri = _uri('/tasks/overdue');
    final response = await _send(
      _client.get(
        projectId == null
            ? uri
            : uri.replace(queryParameters: {'project_id': '$projectId'}),
      ),
    );
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
      return data
          .map((item) => Task.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      throw const ApiException(
        'Сервер вернул неверный список просроченных задач.',
      );
    }
  }

  Future<CalendarMonth> getCalendar({
    required int year,
    required int month,
    int? projectId,
    bool includeSchedule = false,
  }) async {
    final response = await _send(
      _client.get(
        _uri('/tasks/calendar').replace(
          queryParameters: {
            'year': '$year',
            'month': '$month',
            if (projectId != null) 'project_id': '$projectId',
            if (includeSchedule) 'include_schedule': 'true',
          },
        ),
      ),
    );
    try {
      return CalendarMonth.fromJson(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      );
    } catch (_) {
      throw const ApiException('Сервер вернул неверные данные календаря.');
    }
  }

  Future<TimelinePeriod> getTimeline({
    required String start,
    required String end,
    int? projectId,
    bool includeSchedule = false,
  }) async {
    final response = await _send(
      _client.get(
        _uri('/tasks/timeline').replace(
          queryParameters: {
            'start': start,
            'end': end,
            if (projectId != null) 'project_id': '$projectId',
            if (includeSchedule) 'include_schedule': 'true',
          },
        ),
      ),
    );
    try {
      return TimelinePeriod.fromJson(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      );
    } catch (_) {
      throw const ApiException('Сервер вернул неверный таймлайн.');
    }
  }

  Future<List<ScheduleEntry>> getSchedule({int? projectId}) async {
    final uri = _uri('/schedule');
    final response = await _send(
      _client.get(
        projectId == null
            ? uri
            : uri.replace(queryParameters: {'project_id': '$projectId'}),
      ),
    );
    try {
      return (jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>)
          .map((item) => ScheduleEntry.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      throw const ApiException('Сервер вернул неверный список расписания.');
    }
  }

  Future<List<int>> exportCalendar({
    String kind = 'all',
    int? projectId,
    bool withoutProject = false,
  }) async {
    final response = await _send(_client.get(
      _uri('/calendar/export').replace(queryParameters: {
        'kind': kind,
        if (projectId != null) 'project_id': '$projectId',
        if (withoutProject) 'without_project': 'true',
      }),
    ));
    return response.bodyBytes;
  }

  Future<List<CalendarImportItem>> previewCalendarImport(List<int> bytes) async {
    final response = await _send(_client.post(
      _uri('/calendar/import/preview'),
      headers: {'Content-Type': 'text/calendar; charset=utf-8'},
      body: bytes,
    ));
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      return (data['items'] as List<dynamic>)
          .map((item) => CalendarImportItem.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      throw const ApiException('Сервер вернул неверный предварительный просмотр ICS.');
    }
  }

  Future<Map<String, int>> importCalendar(
    String source,
    Map<String, String> selections,
  ) async {
    final response = await _send(_client.post(
      _uri('/calendar/import'),
      headers: {'Content-Type': 'application/json; charset=utf-8'},
      body: jsonEncode({
        'source': source,
        'items': [
          for (final entry in selections.entries)
            {'uid': entry.key, 'kind': entry.value},
        ],
      }),
    ));
    try {
      return (jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>)
          .map((key, value) => MapEntry(key, value as int));
    } catch (_) {
      throw const ApiException('Сервер вернул неверный результат импорта.');
    }
  }

  Future<ScheduleEntry> createSchedule(ScheduleDraft draft) async {
    final response = await _send(
      _client.post(
        _uri('/schedule'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode(draft.toJson()),
      ),
    );
    return _scheduleFromResponse(response);
  }

  Future<ScheduleEntry> updateSchedule(int id, ScheduleDraft draft) async {
    final response = await _send(
      _client.patch(
        _uri('/schedule/$id'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode(draft.toJson()),
      ),
    );
    return _scheduleFromResponse(response);
  }

  Future<void> editOccurrence(ScheduleOccurrence event, ScheduleDraft? draft) async {
    final path = _uri('/schedule/${event.scheduleId}/occurrences/${event.originalDate ?? event.date}');
    if (draft == null) {
      await _send(_client.delete(path));
      return;
    }
    await _send(_client.put(path,
      headers: {'Content-Type': 'application/json; charset=utf-8'},
      body: jsonEncode({
        'title': draft.title, 'description': draft.description,
        'date': draft.firstDate, 'start_time': draft.startTime, 'end_time': draft.endTime,
      }),
    ));
  }

  Future<void> deleteSchedule(int id) async {
    await _send(_client.delete(_uri('/schedule/$id')));
  }

  Future<ScheduleEntry> skipScheduleDate(int id, String date) async =>
      _scheduleFromResponse(
        await _send(_client.put(_uri('/schedule/$id/exceptions/$date'))),
      );

  Future<ScheduleEntry> restoreScheduleDate(int id, String date) async =>
      _scheduleFromResponse(
        await _send(_client.delete(_uri('/schedule/$id/exceptions/$date'))),
      );

  ScheduleEntry _scheduleFromResponse(http.Response response) {
    try {
      return ScheduleEntry.fromJson(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      );
    } catch (_) {
      throw const ApiException('Сервер вернул неверную запись расписания.');
    }
  }

  Future<Task> createTask(
    String title,
    String description, {
    int? projectId,
    String? status,
    String? startDate,
    String? deadline,
    String? startTime,
    String? endTime,
    String? priority,
    bool? urgent,
    String? moscow,
    List<String>? tags,
    Map<String, Object>? repeat,
    int? parentId,
  }) async {
    final response = await _send(
      _client.post(
        _uri(repeat == null ? '/tasks' : '/tasks/series'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({
          'title': title,
          'description': description,
          'project_id': projectId,
          if (status != null) 'status': status,
          if (startDate != null) 'start_date': startDate,
          if (deadline != null) 'deadline': deadline,
          // An explicit null preserves the user's choice to clear the clock.
          if (startTime != null || startDate != null) 'start_time': startTime,
          if (endTime != null) 'end_time': endTime,
          if (priority != null) 'priority': priority,
          if (urgent != null) 'urgent': urgent,
          if (moscow != null) 'moscow': moscow,
          if (tags != null) 'tags': tags,
          if (parentId != null) 'parent_id': parentId,
          ...?repeat,
        }),
      ),
    );
    if (repeat != null) {
      final items = jsonDecode(utf8.decode(response.bodyBytes)) as List;
      return Task.fromJson(items.first as Map<String, dynamic>);
    }
    return _taskFromResponse(response);
  }

  Future<List<TaskTemplate>> getTemplates() async {
    final response = await _send(_client.get(_uri('/task-templates')));
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .map((item) => TaskTemplate.fromJson(item as Map<String, dynamic>)).toList();
  }

  Future<TaskTemplate> saveTemplate(TaskTemplate value) async {
    final body = jsonEncode({'name': value.name, 'titles': value.titles});
    const headers = {'Content-Type': 'application/json; charset=utf-8'};
    final response = await _send(value.id == null
        ? _client.post(_uri('/task-templates'), headers: headers, body: body)
        : _client.put(_uri('/task-templates/${value.id}'), headers: headers, body: body));
    return TaskTemplate.fromJson(jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>);
  }

  Future<void> deleteTemplate(int id) async {
    await _send(_client.delete(_uri('/task-templates/$id')));
  }

  Future<List<Task>> createTaskBatch(
    List<String> titles, {
    int? projectId,
  }) async {
    final response = await _send(
      _client.post(
        _uri('/tasks/batch'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({
          'tasks': [
            for (final title in titles)
              {'title': title, 'project_id': projectId},
          ],
        }),
      ),
    );
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
      return data
          .map((item) => Task.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      throw const ApiException('Сервер вернул неверный список задач.');
    }
  }

  Future<Task> updateStatus(int id, String status) async {
    final response = await _send(
      _client.patch(
        _uri('/tasks/$id'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({'status': status}),
      ),
    );
    return _taskFromResponse(response);
  }

  Future<void> moveTaskToProject(int taskId, int projectId) async {
    await _send(
      _client.patch(
        _uri('/tasks/$taskId'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({'project_id': projectId}),
      ),
    );
  }

  Future<Task> editTask(
    int id,
    String title,
    String description, {
    int? projectId,
    String? status,
    String? startDate,
    String? deadline,
    bool updateDeadline = false,
    String? startTime,
    String? endTime,
    bool updateTime = false,
    String? priority,
    bool? urgent,
    bool updateUrgent = false,
    String? moscow,
    bool updateMoscow = false,
    List<String>? tags,
  }) async {
    final response = await _send(
      _client.patch(
        _uri('/tasks/$id'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({
          'title': title,
          'description': description,
          'project_id': projectId,
          if (status != null) 'status': status,
          if (startDate != null) 'start_date': startDate,
          if (updateDeadline) 'deadline': deadline,
          if (updateTime) 'start_time': startTime,
          if (updateTime) 'end_time': endTime,
          if (priority != null) 'priority': priority,
          if (updateUrgent) 'urgent': urgent,
          if (updateMoscow) 'moscow': moscow,
          if (tags != null) 'tags': tags,
        }),
      ),
    );
    return _taskFromResponse(response);
  }

  Future<void> deleteTask(int id) async {
    await _send(_client.delete(_uri('/tasks/$id')));
  }

  Future<List<Task>> getTrashTasks() async {
    final response = await _send(_client.get(_uri('/tasks/trash')));
    try {
      return (jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>)
          .map((item) => Task.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      throw const ApiException('Сервер вернул неверный список корзины.');
    }
  }

  Future<void> restoreTask(int id) async {
    await _send(_client.post(_uri('/tasks/$id/restore')));
  }

  Future<void> deleteTaskPermanently(int id) async {
    await _send(_client.delete(_uri('/tasks/$id/permanent')));
  }

  Future<Task> setMoscow(int id, String? category) async {
    final response = await _send(
      _client.patch(
        _uri('/tasks/$id'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({'moscow': category}),
      ),
    );
    return _taskFromResponse(response);
  }

  Future<Task> moveTaskInMatrix(
    Task task, {
    required bool important,
    required bool urgent,
  }) async {
    final priority = important
        ? 'high'
        : task.priority == 'high'
        ? 'medium'
        : task.priority;
    final response = await _send(
      _client.patch(
        _uri('/tasks/${task.id}'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({'priority': priority, 'urgent': urgent}),
      ),
    );
    return _taskFromResponse(response);
  }

  Future<Task> updateDeadline(int id, String deadline) async {
    final response = await _send(
      _client.patch(
        _uri('/tasks/$id'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({'deadline': deadline}),
      ),
    );
    return _taskFromResponse(response);
  }

  Future<List<Project>> getProjects() async {
    final response = await _send(_client.get(_uri('/projects')));
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
      return data
          .map((item) => Project.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      throw const ApiException('Сервер вернул неверный список проектов.');
    }
  }

  Future<Project> createProject(String name) async {
    final response = await _send(
      _client.post(
        _uri('/projects'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({'name': name}),
      ),
    );
    try {
      return Project.fromJson(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      );
    } catch (_) {
      throw const ApiException('Сервер вернул неверные данные проекта.');
    }
  }

  Future<void> deleteProject(int id) async {
    await _send(_client.delete(_uri('/projects/$id')));
  }

  Future<List<Note>> getNotes({int? taskId}) async {
    final uri = _uri('/notes');
    final response = await _send(
      _client.get(
        taskId == null
            ? uri
            : uri.replace(queryParameters: {'task_id': '$taskId'}),
      ),
    );
    try {
      return (jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>)
          .map((item) => Note.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      throw const ApiException('Сервер вернул неверный список заметок.');
    }
  }

  Future<Note> getNote(int id) async =>
      _noteFromResponse(await _send(_client.get(_uri('/notes/$id'))));

  Future<Note> createNote(String title, List<NoteBlock> content) async =>
      _noteFromResponse(
        await _send(
          _client.post(
            _uri('/notes'),
            headers: {'Content-Type': 'application/json; charset=utf-8'},
            body: jsonEncode({
              'title': title,
              'content': content.map((block) => block.toJson()).toList(),
            }),
          ),
        ),
      );

  Future<Note> updateNote(
    int id,
    String title,
    List<NoteBlock> content,
  ) async => _noteFromResponse(
    await _send(
      _client.patch(
        _uri('/notes/$id'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({
          'title': title,
          'content': content.map((block) => block.toJson()).toList(),
        }),
      ),
    ),
  );

  Future<void> deleteNote(int id) async {
    await _send(_client.delete(_uri('/notes/$id')));
  }

  Future<Note> linkNoteTask(int noteId, int taskId) async => _noteFromResponse(
    await _send(_client.put(_uri('/notes/$noteId/tasks/$taskId'))),
  );

  Future<Note> unlinkNoteTask(int noteId, int taskId) async =>
      _noteFromResponse(
        await _send(_client.delete(_uri('/notes/$noteId/tasks/$taskId'))),
      );

  Future<Task> createTaskFromNote(
    int noteId, {
    int? projectId,
    String status = 'todo',
    String? startDate,
    String? deadline,
    String priority = 'medium',
  }) async {
    final response = await _send(
      _client.post(
        _uri('/notes/$noteId/create-task'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({
          'project_id': projectId,
          'status': status,
          if (startDate != null) 'start_date': startDate,
          'deadline': deadline,
          'priority': priority,
        }),
      ),
    );
    return _taskFromResponse(response);
  }

  Future<NoteAttachment> uploadNoteAttachment(
    int noteId,
    String filename,
    String mediaType,
    List<int> bytes,
  ) async {
    final uri = _uri('/notes/$noteId/attachments')
        .replace(queryParameters: {'filename': filename});
    final response = await _send(
      _client.post(uri, headers: {'Content-Type': mediaType}, body: bytes),
    );
    return NoteAttachment.fromJson(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  Uri attachmentUri(int noteId, int attachmentId) =>
      _uri('/notes/$noteId/attachments/$attachmentId');

  Future<List<int>> downloadNoteAttachment(
    int noteId,
    int attachmentId,
  ) async =>
      (await _send(_client.get(attachmentUri(noteId, attachmentId)))).bodyBytes;

  Future<void> deleteNoteAttachment(int noteId, int attachmentId) async {
    await _send(_client.delete(attachmentUri(noteId, attachmentId)));
  }

  Note _noteFromResponse(http.Response response) {
    try {
      return Note.fromJson(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      );
    } catch (_) {
      throw const ApiException('Сервер вернул неверную заметку.');
    }
  }

  Task _taskFromResponse(http.Response response) {
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      return Task.fromJson(data as Map<String, dynamic>);
    } catch (_) {
      throw const ApiException('Сервер вернул неверные данные задачи.');
    }
  }

  void close() => _client.close();
}
