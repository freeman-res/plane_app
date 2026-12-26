import '../../mobile/android_ui.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../ui/adaptive_shell.dart';
import '../../ui/app_components.dart';
import '../../ui/app_theme.dart';

import '../../core/api_client.dart';
import '../projects/project.dart';
import '../graph/graph_model.dart' show descendantProgress;
import '../graph/graph_page.dart';
import '../graph/graph_positions.dart';
import '../notes/note_editor.dart';
import '../projects/project_dialog.dart';
import '../notes/notes_page.dart';
import '../schedule/schedule_dialog.dart';
import '../schedule/schedule_entry.dart';
import '../schedule/schedule_page.dart';
import 'calendar_month.dart';
import 'deadline_countdown.dart';
import 'deadline_reminders.dart';
import 'task_calendar.dart';
import 'task.dart';
import 'task_create_shortcuts.dart';
import 'task_dialog.dart';
import 'quick_subtasks.dart';
import 'task_files_dialog.dart';
import 'task_checklist_dialog.dart';
import 'weekly_stats_page.dart';
import 'monthly_analytics_page.dart';
import 'task_matrix_board.dart';
import 'task_moscow_board.dart';
import 'task_timeline.dart';
import 'task_templates.dart';
import 'template_dialog.dart';
import '../schedule/occurrence_actions.dart';
import 'timeline_period.dart';

const _muted = Color(0xFF475149);
const _blue = Color(0xFF395D00);
const _line = Color(0xFFDAE0DB);
const _navy = Color(0xFF0A100D);
const _navMuted = Color(0xFFB3BFB5);

enum _TaskView {
  graph,
  board,
  list,
  monthly,
  matrix,
  moscow,
  calendar,
  timeline,
}

class TasksPage extends StatefulWidget {
  const TasksPage({super.key});

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  final _api = ApiClient();
  final _graphPositions = GraphPositions.local();
  final _shellKey = GlobalKey<ScaffoldState>();
  final _search = TextEditingController();
  List<Task> _tasks = [];
  final _expandedTasks = <int>{};
  final _children = <int, List<Task>>{};
  Map<int, (int, int)> _progress = {};
  List<Task> _trashTasks = [];
  List<Task>? _filteredTasks;
  List<Project> _projects = [];
  int? _selectedProjectId;
  bool _notesMode = false;
  bool _scheduleMode = false;
  bool _analyticsExpanded = false;
  bool _trashMode = false;
  bool _statsMode = true;
  bool _showSchedule = false;
  int? _notesTaskId;
  int? _graphFocus;
  _TaskView _view = _TaskView.board;
  String? _sortBy;
  bool _descending = false;
  String? _statusFilter;
  String? _priorityFilter;
  String? _tagFilter;
  bool _overdueOnly = false;
  int _lane = 0;
  bool _filtersExpanded = false;
  int _taskRequest = 0;
  Timer? _deadlineRefresh;
  DateTime _displayMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _miniMonth = DateTime(DateTime.now().year, DateTime.now().month);
  int? _selectedDay = DateTime.now().day;
  CalendarMonth? _calendar;
  bool _calendarLoading = false;
  String? _calendarError;
  int _calendarRequest = 0;
  DateTime _timelineDate = DateUtils.dateOnly(DateTime.now());
  bool _timelineWeek = true;
  TimelinePeriod? _timeline;
  bool _timelineLoading = false;
  String? _timelineError;
  int _timelineRequest = 0;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearchChanged);
    _scheduleDeadlineRefresh();
    _loadTasks();
  }

  void _scheduleDeadlineRefresh() {
    _deadlineRefresh?.cancel();
    final now = DateTime.now();
    final nextDay = DateTime(
      now.year,
      now.month,
      now.day + 1,
    ).add(const Duration(seconds: 2));
    var next = nextDay;
    for (final task in _tasks) {
      final due = task.timedDeadline;
      if (due != null && !task.isDone && !task.isOverdue && due.isAfter(now) && due.isBefore(next)) {
        next = due.add(const Duration(seconds: 1));
      }
    }
    _deadlineRefresh = Timer(next.difference(now), () {
      if (!mounted) return;
      _refresh();
      _scheduleDeadlineRefresh();
    });
  }

  void _onSearchChanged() => setState(() {});

  bool get _hasFilters =>
      _statusFilter != null ||
      _priorityFilter != null ||
      _tagFilter != null ||
      _overdueOnly;

  @override
  void dispose() {
    _search.removeListener(_onSearchChanged);
    _search.dispose();
    _deadlineRefresh?.cancel();
    _api.close();
    super.dispose();
  }

  Future<void> _loadTasks() async {
    final request = ++_taskRequest;
    final projectId = _selectedProjectId;
    final status = _statusFilter;
    final priority = _priorityFilter;
    final tag = _tagFilter;
    final overdue = _overdueOnly;
    final sortBy = _sortBy;
    final descending = _descending;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final projects = await _api.getProjects();
      final tasks = await _api.getTasks(sortBy: sortBy, descending: descending);
      final trashTasks = await _api.getTrashTasks();
      List<Task>? filtered;
      if (status != null || priority != null || tag != null || overdue) {
        final selectedProject = projectId != null && projectId > 0
            ? projectId
            : null;
        filtered =
            overdue &&
                status == null &&
                priority == null &&
                tag == null &&
                sortBy == null
            ? await _api.getOverdueTasks(projectId: selectedProject)
            : await _api.getTasks(
                projectId: selectedProject,
                sortBy: sortBy,
                descending: descending,
                status: status,
                priority: priority,
                tag: tag,
                overdue: overdue ? true : null,
              );
      }
      if (mounted && request == _taskRequest) {
        setState(() {
          _projects = projects;
          _tasks = tasks;
          _scheduleDeadlineRefresh();
          _children.clear();
          for (final task in tasks) {
            if (task.parentId case final id?) {
              (_children[id] ??= []).add(task);
            }
          }
          _expandedTasks.removeWhere((id) => !_children.containsKey(id));
          _progress = descendantProgress(
            {for (final task in tasks) task.id: task.isDone},
            {
              for (final task in tasks)
                if (task.parentId != null) task.id: task.parentId!,
            },
          );
          _trashTasks = trashTasks;
          _filteredTasks = filtered;
        });
        try {
          await DeadlineReminders.sync(tasks);
        } catch (_) {
          // A denied notification permission does not prevent task loading.
        }
      }
    } catch (error) {
      if (mounted && request == _taskRequest) {
        setState(() => _error = error.toString());
      }
    } finally {
      if (mounted && request == _taskRequest) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadCalendar() async {
    final request = ++_calendarRequest;
    final month = _displayMonth;
    final projectId = _selectedProjectId;
    final showSchedule = _showSchedule;
    setState(() {
      _calendarLoading = true;
      _calendarError = null;
    });
    try {
      final calendar = await _api.getCalendar(
        year: month.year,
        month: month.month,
        projectId: projectId != null && projectId > 0 ? projectId : null,
        includeSchedule: showSchedule,
      );
      if (mounted &&
          request == _calendarRequest &&
          _displayMonth.year == month.year &&
          _displayMonth.month == month.month &&
          _selectedProjectId == projectId &&
          _showSchedule == showSchedule) {
        setState(() => _calendar = calendar);
      }
    } catch (error) {
      if (mounted && request == _calendarRequest) {
        setState(() => _calendarError = error.toString());
      }
    } finally {
      if (mounted && request == _calendarRequest) {
        setState(() => _calendarLoading = false);
      }
    }
  }

  DateTime get _timelineStart => _timelineWeek
      ? DateTime(
          _timelineDate.year,
          _timelineDate.month,
          _timelineDate.day - _timelineDate.weekday + 1,
        )
      : _timelineDate;

  DateTime get _timelineEnd => _timelineWeek
      ? DateTime(
          _timelineStart.year,
          _timelineStart.month,
          _timelineStart.day + 6,
        )
      : _timelineStart;

  String _isoDay(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  Future<void> _loadTimeline() async {
    final request = ++_timelineRequest;
    final start = _timelineStart;
    final end = _timelineEnd;
    final projectId = _selectedProjectId;
    final schedule = _showSchedule;
    setState(() {
      _timelineLoading = true;
      _timelineError = null;
      _timeline = null;
    });
    try {
      final result = await _api.getTimeline(
        start: _isoDay(start),
        end: _isoDay(end),
        projectId: projectId != null && projectId > 0 ? projectId : null,
        includeSchedule: schedule,
      );
      if (mounted &&
          request == _timelineRequest &&
          _timelineStart == start &&
          _timelineEnd == end &&
          _selectedProjectId == projectId &&
          _showSchedule == schedule) {
        setState(() => _timeline = result);
      }
    } catch (error) {
      if (mounted && request == _timelineRequest) {
        setState(() => _timelineError = error.toString());
      }
    } finally {
      if (mounted && request == _timelineRequest) {
        setState(() => _timelineLoading = false);
      }
    }
  }

  void _navigateTimeline(int direction) {
    final step = _timelineWeek ? 7 : 1;
    setState(
      () => _timelineDate = DateTime(
        _timelineDate.year,
        _timelineDate.month,
        _timelineDate.day + direction * step,
      ),
    );
    _loadTimeline();
  }

  void _switchTimelineMode(bool week) {
    setState(() => _timelineWeek = week);
    _loadTimeline();
  }

  List<CalendarDay> get _timelineDays {
    final query = _search.text.trim().toLowerCase();
    return [
      for (final day in _timeline?.days ?? const <CalendarDay>[])
        CalendarDay(
          date: day.date,
          tasks: day.tasks
              .where(
                (task) =>
                    (_selectedProjectId != -1 || task.projectId == null) &&
                    (_statusFilter == null || task.status == _statusFilter) &&
                    (_priorityFilter == null ||
                        task.priority == _priorityFilter) &&
                    (_tagFilter == null ||
                        task.tags.any(
                          (tag) =>
                              tag.toLowerCase() == _tagFilter!.toLowerCase(),
                        )) &&
                    (!_overdueOnly || task.isOverdue) &&
                    (query.isEmpty ||
                        task.title.toLowerCase().contains(query) ||
                        task.description.toLowerCase().contains(query) ||
                        task.tags.any(
                          (tag) => tag.toLowerCase().contains(query),
                        )),
              )
              .toList(),
          schedule: _showSchedule
              ? day.schedule
                    .where(
                      (event) =>
                          _selectedProjectId != -1 || event.projectId == null,
                    )
                    .toList()
              : const [],
        ),
    ];
  }

  void _changeMonth(DateTime month) {
    final today = DateTime.now();
    setState(() {
      _displayMonth = DateTime(month.year, month.month);
      _selectedDay = month.year == today.year && month.month == today.month
          ? today.day
          : null;
      _calendar = null;
    });
    _loadCalendar();
  }

  void _changeSort(String? sortBy) {
    setState(() => _sortBy = sortBy);
    _loadTasks();
  }

  void _changeFilters({
    String? status,
    String? priority,
    String? tag,
    bool? overdue,
    bool changeStatus = false,
    bool changePriority = false,
    bool changeTag = false,
  }) {
    setState(() {
      if (changeStatus) _statusFilter = status;
      if (changePriority) _priorityFilter = priority;
      if (changeTag) _tagFilter = tag;
      if (overdue != null) _overdueOnly = overdue;
    });
    _loadTasks();
  }

  void _changeView(_TaskView view) {
    setState(() {
      _view = view;
      if (view == _TaskView.timeline && _selectedDay != null) {
        _timelineDate = DateTime(
          _displayMonth.year,
          _displayMonth.month,
          _selectedDay!,
        );
      }
    });
    if (view == _TaskView.calendar) _loadCalendar();
    if (view == _TaskView.timeline) _loadTimeline();
  }

  Future<void> _moveTaskInMatrix(Task task, String quadrant) async {
    await _perform(() async {
      await _api.moveTaskInMatrix(
        task,
        important:
            quadrant == 'urgent_important' ||
            quadrant == 'not_urgent_important',
        urgent: quadrant.startsWith('urgent_'),
      );
    });
  }

  Future<void> _setMoscow(Task task, String category) async {
    await _perform(() async {
      await _api.setMoscow(task.id, category == 'unassigned' ? null : category);
    });
  }

  Future<void> _refresh() async {
    await _loadTasks();
    if (mounted && _view == _TaskView.calendar) await _loadCalendar();
    if (mounted && _view == _TaskView.timeline) await _loadTimeline();
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
      if (mounted) {
        await _loadTasks();
        if (mounted && _view == _TaskView.calendar) await _loadCalendar();
        if (mounted && _view == _TaskView.timeline) await _loadTimeline();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _createTask({
    String status = 'todo',
    Task? parent,
    int? graphProjectId,
  }) async {
    final defaultProject = _sectionKey == 'graph'
        ? graphProjectId
        : _selectedProjectId;
    final draft = await showDialog<TaskDraft>(
      context: context,
      builder: (context) => TaskDialog(
        projects: _projects,
        parentTitle: parent?.title,
        selectedProjectId: parent != null
            ? parent.projectId
            : (defaultProject ?? 0) > 0
            ? defaultProject
            : null,
        selectedStatus: status,
      ),
    );
    if (draft == null || !mounted) return;
    await _perform(() async {
      final created = await _api.createTask(
        draft.title,
        draft.description,
        projectId: draft.projectId,
        startDate: draft.startDate,
        status: draft.status,
        deadline: draft.deadline,
        startTime: draft.startTime,
        endTime: draft.endTime,
        priority: draft.priority,
        urgent: draft.urgent,
        moscow: draft.moscow,
        tags: draft.tags,
        repeat: draft.repeat,
        parentId: parent?.id,
      );
      if (draft.file case final file?) {
        try {
          await _api.uploadTaskFile(created.id, file.name, file.bytes);
        } catch (error) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Задача создана, но файл не прикреплён. $error'),
            action: SnackBarAction(label: 'Файлы', onPressed: () => _openFiles(created)),
          ));
        }
      }
    });
  }

  Future<void> _openTemplates() async {
    if (_saving) return;
    final selected = await showDialog<TaskTemplate>(
      context: context,
      builder: (_) => TemplateDialog(api: _api),
    );
    if (mounted && selected != null) await _createFromTemplate(selected);
  }

  Future<void> _createFromTemplate(TaskTemplate template) async {
    if (_saving) return;
    final projectId = _selectedProjectId != null && _selectedProjectId! > 0
        ? _selectedProjectId
        : null;
    final project = _projects.where((item) => item.id == projectId);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(template.name),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                project.isEmpty
                    ? 'Добавить задачи без проекта?'
                    : 'Добавить задачи в проект «${project.first.name}»?',
              ),
              const SizedBox(height: 12),
              for (final title in template.titles) Text('• $title'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Добавить задачи'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _perform(() async {
      await _api.createTaskBatch(template.titles, projectId: projectId);
    });
  }

  Future<void> _editTask(Task task) async {
    final draft = await showDialog<TaskDraft>(
      context: context,
      builder: (context) => TaskDialog(task: task, projects: _projects, onFiles: () => _openFiles(task)),
    );
    if (draft == null || !mounted) return;
    await _perform(() async {
      await _api.editTask(
        task.id,
        draft.title,
        draft.description,
        projectId: draft.projectId,
        startDate: draft.startDate,
        status: draft.status,
        deadline: draft.deadline,
        updateDeadline: true,
        startTime: draft.startTime,
        endTime: draft.endTime,
        updateTime: true,
        priority: draft.priority,
        urgent: draft.urgent,
        updateUrgent: true,
        moscow: draft.moscow,
        updateMoscow: true,
        tags: draft.tags,
      );
    });
  }

  Future<void> _createProject() async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => const ProjectDialog(),
    );
    if (name == null || !mounted) return;
    int? createdId;
    await _perform(() async {
      createdId = (await _api.createProject(name)).id;
    });
    if (mounted && _projects.any((project) => project.id == createdId)) {
      setState(() => _selectedProjectId = createdId);
    }
  }

  Future<void> _deleteProject(Project project) async {
    final taskCount = _tasks
        .where((task) => task.projectId == project.id)
        .length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить проект?'),
        content: Text(
          'Проект «${project.name}» будет удалён. '
          'Задачи ($taskCount) останутся в списке «Без проекта».',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _perform(() async {
      await _api.deleteProject(project.id);
      if (mounted && _selectedProjectId == project.id) {
        setState(() => _selectedProjectId = null);
      }
    });
  }

  Future<void> _deleteTask(Task task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Переместить в корзину?'),
        content: Text('«${task.title}» можно будет восстановить из корзины.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('В корзину'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _perform(() => _api.deleteTask(task.id));
  }

  Future<void> _setStatus(Task task, String status) async {
    if (task.status == status) return;
    if (status == 'done') AppFeedback.selection();
    await _perform(() => _api.updateStatus(task.id, status));
  }

  Future<void> _reschedule(Task task) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final start = DateTime.tryParse(task.startDate ?? '') ?? today;
    final earliest = start.isAfter(today) ? start : today;
    final selected = await showDatePicker(
      context: context,
      initialDate: earliest,
      firstDate: earliest,
      lastDate: DateTime(2100),
    );
    if (selected == null || !mounted) return;
    final date =
        '${selected.year.toString().padLeft(4, '0')}-'
        '${selected.month.toString().padLeft(2, '0')}-'
        '${selected.day.toString().padLeft(2, '0')}';
    await _perform(() => _api.updateDeadline(task.id, date));
  }

  void _openMonthlyAnalytics(int? projectId, bool drawer) {
    setState(() {
      _selectedProjectId = projectId;
      _statsMode = false;
      _notesMode = false;
      _scheduleMode = false;
      _trashMode = false;
      _view = _TaskView.monthly;
      _analyticsExpanded = true;
    });
    if (drawer) Navigator.of(context).pop();
  }

  void _openGraph(bool drawer, [int? focus]) {
    _graphFocus = focus;
    _openPlanningView(_TaskView.graph, drawer);
  }

  Future<void> _graphNote(int id) async {
    final note = await _api.getNote(id);
    if (!mounted) return;
    await Navigator.push<bool>(
      context,
      AppPageRoute(
        builder: (_) => NoteEditor(
          api: _api,
          projects: _projects,
          tasks: _tasks,
          note: note,
          onTasksChanged: _loadTasks,
        ),
      ),
    );
  }

  void _openPlanningView(_TaskView view, bool drawer) {
    setState(() {
      _statsMode = false;
      _notesMode = false;
      _scheduleMode = false;
      _trashMode = false;
      _view = view;
      if (view != _TaskView.graph) _analyticsExpanded = true;
    });
    if (drawer) Navigator.of(context).pop();
  }

  void _openTrash(bool drawer) {
    setState(() {
      _trashMode = true;
      _notesMode = false;
      _scheduleMode = false;
      _statsMode = false;
    });
    _loadTasks();
    if (drawer) Navigator.of(context).pop();
  }

  void _openStats(bool drawer) {
    setState(() {
      _statsMode = true;
      _trashMode = false;
      _notesMode = false;
      _scheduleMode = false;
    });
    if (drawer) Navigator.of(context).pop();
  }

  Future<void> _openFiles(Task task) async {
    await showDialog<void>(
      context: context,
      builder: (_) => TaskFilesDialog(
        api: _api, task: task,
        onChange: () {
          if (mounted) _loadTasks();
        },
      ),
    );
  }

  void _openChecklist(Task task) {
    showDialog<void>(
      context: context,
      builder: (context) => TaskChecklistDialog(api: _api, task: task),
    );
  }

  void _openCalendarDay(int day, bool drawer) {
    setState(() {
      _statsMode = false;
      _notesMode = false;
      _scheduleMode = false;
      _trashMode = false;
      _view = _TaskView.calendar;
      _displayMonth = _miniMonth;
      _selectedDay = day;
      _calendar = null;
    });
    _loadCalendar();
    if (drawer) Navigator.of(context).pop();
  }

  void _selectProject(int? id, bool drawer) {
    setState(() {
      _statsMode = false;
      _notesMode = false;
      _scheduleMode = false;
      _trashMode = false;
      _selectedProjectId = id;
      _view = _TaskView.board;
      _overdueOnly = false;
      if (_view == _TaskView.matrix || _view == _TaskView.moscow) {
        _view = _TaskView.board;
      }
      if (_view == _TaskView.calendar) _calendar = null;
      if (_view == _TaskView.timeline) _timeline = null;
    });
    if (_hasFilters) _loadTasks();
    if (_view == _TaskView.calendar) _loadCalendar();
    if (_view == _TaskView.timeline) _loadTimeline();
    if (drawer) Navigator.of(context).pop();
  }

  void _openNotes(bool drawer) {
    setState(() {
      _statsMode = false;
      _notesMode = true;
      _scheduleMode = false;
      _trashMode = false;
      _notesTaskId = null;
    });
    if (drawer) Navigator.of(context).pop();
  }

  void _openTaskNotes(Task task) {
    setState(() {
      _statsMode = false;
      _notesMode = true;
      _scheduleMode = false;
      _trashMode = false;
      _notesTaskId = task.id;
    });
  }

  int get _navigationIndex {
    if (_statsMode) return 0;
    if (_scheduleMode) return 1;
    if (_notesMode) return 3;
    if (_trashMode ||
        _view == _TaskView.graph ||
        _view == _TaskView.matrix ||
        _view == _TaskView.moscow ||
        _view == _TaskView.monthly)
      return 4;
    return 2;
  }

  String get _sectionKey {
    if (_statsMode) return 'stats';
    if (_trashMode) return 'trash';
    if (_notesMode) return 'notes';
    if (_scheduleMode) return 'plan';
    return switch (_view) {
      _TaskView.graph => 'graph',
      _TaskView.calendar => 'calendar',
      _TaskView.timeline => 'timeline',
      _TaskView.monthly => 'monthly',
      _TaskView.matrix => 'matrix',
      _TaskView.moscow => 'moscow',
      _ => 'tasks',
    };
  }

  void _selectDestination(int index) {
    AppFeedback.selection();
    if (index != 4) _statsMode = false;
    switch (index) {
      case 0:
        _openStats(false);
      case 1:
        _openSchedule(false);
      case 2:
        _selectProject(null, false);
      case 3:
        _openNotes(false);
      case 4:
        _openMoreSheet();
    }
  }

  void _openMoreSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.sm),
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .65,
            child: ListView(
              children: [
                ListTile(
                  leading: const Icon(Icons.hub_outlined),
                  title: const Text('Карта связей'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openGraph(false);
                  },
                ),
                ExpansionTile(
                  leading: const Icon(Icons.grid_4x4_outlined),
                  title: const Text('Аналитика'),
                  children: [
                    ListTile(
                      leading: const Icon(Icons.insights_outlined),
                      title: const Text('Аналитика за месяц'),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _openMonthlyAnalytics(null, false);
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.grid_4x4_outlined),
                      title: const Text('Матрица Эйзенхауэра'),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _openPlanningView(_TaskView.matrix, false);
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.category_outlined),
                      title: const Text('MoSCoW'),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _openPlanningView(_TaskView.moscow, false);
                      },
                    ),
                  ],
                ),
                if (DeadlineReminders.supported)
                  FutureBuilder<bool>(
                    future: DeadlineReminders.isEnabled(),
                    builder: (context, snapshot) {
                      final active = snapshot.data ?? false;
                      return ListTile(
                        leading: Icon(
                          active
                              ? Icons.notifications_off_outlined
                              : Icons.notifications_active_outlined,
                        ),
                        title: Text(
                          active
                              ? 'Выключить напоминания'
                              : 'Включить напоминания',
                        ),
                        subtitle: const Text(
                          'Накануне и в день срока, в 09:00',
                        ),
                        onTap: !snapshot.hasData
                            ? null
                            : () async {
                                Navigator.pop(sheetContext);
                                try {
                                  if (active) {
                                    await DeadlineReminders.disable();
                                  } else {
                                    final allowed =
                                        await DeadlineReminders.enable();
                                    if (allowed)
                                      await DeadlineReminders.sync(_tasks);
                                    if (!allowed && this.context.mounted) {
                                      ScaffoldMessenger.of(this.context)
                                          .showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Разрешите уведомления в настройках Android',
                                              ),
                                            ),
                                          );
                                    }
                                  }
                                } catch (error) {
                                  if (this.context.mounted)
                                    ScaffoldMessenger.of(
                                      this.context,
                                    ).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Не удалось изменить настройку: $error',
                                        ),
                                      ),
                                    );
                                }
                              },
                      );
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: const Text('Проекты'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _shellKey.currentState?.openDrawer();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded),
                  title: const Text('Корзина'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openTrash(false);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openSchedule(bool drawer) {
    setState(() {
      _statsMode = false;
      _notesMode = false;
      _scheduleMode = true;
      _trashMode = false;
    });
    if (drawer) Navigator.of(context).pop();
  }

  void _openScheduleCalendar() {
    setState(() {
      _statsMode = false;
      _scheduleMode = false;
      _trashMode = false;
      _view = _TaskView.calendar;
      _showSchedule = true;
    });
    _loadCalendar();
  }

  void _toggleSchedule(bool enabled) {
    setState(() {
      _showSchedule = enabled;
      _calendar = null;
      _timeline = null;
    });
    if (_view == _TaskView.timeline) {
      _loadTimeline();
    } else {
      _loadCalendar();
    }
  }

  Future<void> _createSchedule() async {
    final initialDate = _view == _TaskView.timeline
        ? _timelineDate
        : _selectedDay == null
        ? DateTime(_displayMonth.year, _displayMonth.month, 1)
        : DateTime(_displayMonth.year, _displayMonth.month, _selectedDay!);
    final draft = await showDialog<ScheduleDraft>(
      context: context,
      builder: (context) => ScheduleDialog(
        projects: _projects,
        projectId: _selectedProjectId != null && _selectedProjectId! > 0
            ? _selectedProjectId
            : null,
        initialDate: initialDate,
      ),
    );
    if (draft == null || !mounted) return;
    await _perform(() async {
      await _api.createSchedule(draft);
    });
  }

  Future<void> _occurrenceActions(ScheduleOccurrence event) =>
      showOccurrenceActions(context, event, _api, _perform);

  List<Task> get _visibleTasks {
    final query = _search.text.trim().toLowerCase();
    return (_hasFilters ? _filteredTasks ?? const <Task>[] : _tasks).where((
      task,
    ) {
      final matchesProject =
          _selectedProjectId == null ||
          (_selectedProjectId == -1
              ? task.projectId == null
              : task.projectId == _selectedProjectId);
      return matchesProject &&
          (query.isEmpty ||
              task.title.toLowerCase().contains(query) ||
              task.description.toLowerCase().contains(query) ||
              task.tags.any((tag) => tag.toLowerCase().contains(query)));
    }).toList();
  }

  Map<int, List<Task>> get _calendarTasksByDay {
    final result = <int, List<Task>>{};
    final query = _search.text.trim().toLowerCase();
    for (final day in _calendar?.days ?? const <CalendarDay>[]) {
      final date = DateTime.tryParse(day.date);
      if (date == null) continue;
      result[date.day] = day.tasks.where((task) {
        return (_selectedProjectId != -1 || task.projectId == null) &&
            (_statusFilter == null || task.status == _statusFilter) &&
            (_priorityFilter == null || task.priority == _priorityFilter) &&
            (_tagFilter == null ||
                task.tags.any(
                  (tag) => tag.toLowerCase() == _tagFilter!.toLowerCase(),
                )) &&
            (!_overdueOnly || task.isOverdue) &&
            (query.isEmpty ||
                task.title.toLowerCase().contains(query) ||
                task.description.toLowerCase().contains(query) ||
                task.tags.any((tag) => tag.toLowerCase().contains(query)));
      }).toList();
    }
    return result;
  }

  Map<int, List<ScheduleOccurrence>> get _calendarScheduleByDay {
    final result = <int, List<ScheduleOccurrence>>{};
    if (!_showSchedule) return result;
    for (final day in _calendar?.days ?? const <CalendarDay>[]) {
      final date = DateTime.tryParse(day.date);
      if (date == null) continue;
      result[date.day] = day.schedule
          .where((item) => _selectedProjectId != -1 || item.projectId == null)
          .toList();
    }
    return result;
  }

  List<String> get _availableTags {
    final names = <String, String>{};
    for (final task in _tasks) {
      for (final tag in task.tags) {
        names.putIfAbsent(tag.toLowerCase(), () => tag);
      }
    }
    if (_tagFilter != null) {
      names.putIfAbsent(_tagFilter!.toLowerCase(), () => _tagFilter!);
    }
    return names.values.toList()..sort(
      (left, right) => left.toLowerCase().compareTo(right.toLowerCase()),
    );
  }

  void _clearFilters() {
    setState(() {
      _statusFilter = null;
      _priorityFilter = null;
      _tagFilter = null;
      _overdueOnly = false;
    });
    _loadTasks();
  }

  String get _pageTitle {
    if (_view == _TaskView.matrix) return 'Матрица Эйзенхауэра';
    if (_view == _TaskView.moscow) return 'Матрица MoSCoW';
    if (_overdueOnly && _selectedProjectId == null) return 'Просроченные';
    if (_selectedProjectId == null) return 'Все задачи';
    if (_selectedProjectId == -1) return 'Задачи без проекта';
    for (final project in _projects) {
      if (project.id == _selectedProjectId) return project.name;
    }
    return 'Все задачи';
  }

  Widget _sidebarMonth(bool drawer) {
    const months = [
      'Январь',
      'Февраль',
      'Март',
      'Апрель',
      'Май',
      'Июнь',
      'Июль',
      'Август',
      'Сентябрь',
      'Октябрь',
      'Ноябрь',
      'Декабрь',
    ];
    final month = _miniMonth;
    final offset = DateTime(month.year, month.month, 1).weekday - 1;
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final rows = ((offset + days) / 7).ceil();
    final today = DateTime.now();
    final counts = <int, int>{};
    for (final task in _tasks) {
      final deadline = DateTime.tryParse(task.deadline ?? '');
      if (!task.isDone &&
          deadline != null &&
          deadline.year == month.year &&
          deadline.month == month.month) {
        counts.update(deadline.day, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    return Container(
      margin: const EdgeInsets.only(top: 20, bottom: 20),
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF171F19),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFF343E36)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${months[month.month - 1]} ${month.year}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              for (final step in [-1, 1])
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => setState(
                    () => _miniMonth = DateTime(month.year, month.month + step),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      step == -1
                          ? Icons.chevron_left_rounded
                          : Icons.chevron_right_rounded,
                      size: 19,
                      color: _navMuted,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final label in ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'])
                Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: const TextStyle(color: _navMuted, fontSize: 10),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: rows * 27,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisExtent: 27,
              ),
              itemCount: rows * 7,
              itemBuilder: (context, index) {
                final day = index - offset + 1;
                if (day < 1 || day > days) return const SizedBox.shrink();
                final isToday =
                    today.year == month.year &&
                    today.month == month.month &&
                    today.day == day;
                final count = counts[day] ?? 0;
                return Tooltip(
                  message: count == 0
                      ? 'Открыть $day число'
                      : 'Задач со сроком: $count',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _openCalendarDay(day, drawer),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (isToday)
                          Container(
                            width: 25,
                            height: 25,
                            decoration: const BoxDecoration(
                              color: AppTheme.lime,
                              shape: BoxShape.circle,
                            ),
                          ),
                        Text(
                          '$day',
                          style: TextStyle(
                            color: isToday ? AppTheme.ink : Colors.white,
                            fontWeight: isToday || count > 0
                                ? FontWeight.w700
                                : FontWeight.w400,
                            fontSize: 12,
                          ),
                        ),
                        if (count > 0)
                          Positioned(
                            bottom: 0,
                            child: Container(
                              width: 4,
                              height: 4,
                              decoration: const BoxDecoration(
                                color: Color(0xFFFFBC70),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _sidebar(bool drawer) {
    return SizedBox(
      width: 252,
      child: Material(
        color: _navy,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 22, 15, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'WorkNotes',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            letterSpacing: -1.3,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    const ColoredBox(
                      color: AppTheme.lime,
                      child: SizedBox.square(dimension: 10),
                    ),
                    const SizedBox(width: 8),
                    if (ThemePreference.of(context) case final preference?)
                      PopupMenuButton<ThemeMode>(
                        tooltip: 'Тема оформления',
                        initialValue: preference.value,
                        icon: Icon(switch (preference.value) {
                          ThemeMode.system => Icons.brightness_auto_outlined,
                          ThemeMode.light => Icons.light_mode_outlined,
                          ThemeMode.dark => Icons.dark_mode_outlined,
                        }, color: Colors.white),
                        onSelected: (mode) => preference.value = mode,
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: ThemeMode.system,
                            child: Text('Как в системе'),
                          ),
                          PopupMenuItem(
                            value: ThemeMode.light,
                            child: Text('Светлая'),
                          ),
                          PopupMenuItem(
                            value: ThemeMode.dark,
                            child: Text('Тёмная'),
                          ),
                        ],
                      ),
                  ],
                ),
                _sidebarMonth(drawer),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'РАБОЧЕЕ ПРОСТРАНСТВО',
                          style: TextStyle(
                            color: _navMuted,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.15,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _navigationRow(
                          'Сводка недели',
                          Icons.dashboard_outlined,
                          _statsMode,
                          null,
                          () => _openStats(drawer),
                        ),
                        _navigationRow(
                          'План по дням',
                          Icons.calendar_view_week_rounded,
                          _scheduleMode,
                          null,
                          () => _openSchedule(drawer),
                        ),
                        _navigationRow(
                          'Все задачи',
                          Icons.grid_view_rounded,
                          !_notesMode &&
                              !_scheduleMode &&
                              !_trashMode &&
                              !_statsMode &&
                              (_view == _TaskView.board ||
                                  _view == _TaskView.list) &&
                              _selectedProjectId == null &&
                              !_overdueOnly,
                          _tasks.length,
                          () => _selectProject(null, drawer),
                        ),
                        _navigationRow(
                          'Карта связей',
                          Icons.hub_outlined,
                          _sectionKey == 'graph',
                          null,
                          () => _openGraph(drawer),
                        ),
                        _navigationRow(
                          'Заметки',
                          Icons.sticky_note_2_outlined,
                          _notesMode,
                          null,
                          () => _openNotes(drawer),
                        ),
                        ExpansionTile(
                          initiallyExpanded: _analyticsExpanded,
                          onExpansionChanged: (expanded) =>
                              setState(() => _analyticsExpanded = expanded),
                          tilePadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                          ),
                          iconColor: const Color(0xFFB4FA16),
                          collapsedIconColor: _navMuted,
                          leading: const Icon(
                            Icons.grid_4x4_outlined,
                            color: _navMuted,
                          ),
                          title: const Text(
                            'Аналитика',
                            style: TextStyle(color: Colors.white),
                          ),
                          children: [
                            _navigationRow(
                              'Аналитика за месяц',
                              Icons.insights_outlined,
                              !_scheduleMode &&
                                  !_notesMode &&
                                  !_trashMode &&
                                  !_statsMode &&
                                  _view == _TaskView.monthly,
                              null,
                              () => _openMonthlyAnalytics(null, drawer),
                            ),
                            _navigationRow(
                              'Матрица Эйзенхауэра',
                              Icons.grid_4x4_outlined,
                              !_scheduleMode &&
                                  !_notesMode &&
                                  !_trashMode &&
                                  !_statsMode &&
                                  _view == _TaskView.matrix,
                              null,
                              () => _openPlanningView(_TaskView.matrix, drawer),
                            ),
                            _navigationRow(
                              'MoSCoW',
                              Icons.category_outlined,
                              !_scheduleMode &&
                                  !_notesMode &&
                                  !_trashMode &&
                                  !_statsMode &&
                                  _view == _TaskView.moscow,
                              null,
                              () => _openPlanningView(_TaskView.moscow, drawer),
                            ),
                          ],
                        ),
                        const SizedBox(height: 28),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'ПРОЕКТЫ',
                                style: TextStyle(
                                  color: _navMuted,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.15,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Новый проект · Ctrl+Shift+P',
                              onPressed: _saving ? null : _createProject,
                              icon: const Icon(
                                Icons.add_rounded,
                                color: Color(0xFFB4FA16),
                              ),
                            ),
                          ],
                        ),
                        _projects.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.only(top: 14),
                                child: Text(
                                  'Здесь появятся ваши проекты',
                                  style: TextStyle(
                                    color: _navMuted,
                                    fontSize: 13,
                                  ),
                                ),
                              )
                            : Column(
                                children: [
                                  for (final project in _projects)
                                    _navigationRow(
                                      project.name,
                                      Icons.folder_outlined,
                                      !_notesMode &&
                                          !_scheduleMode &&
                                          !_trashMode &&
                                          !_statsMode &&
                                          (_view == _TaskView.board ||
                                              _view == _TaskView.list) &&
                                          _view != _TaskView.matrix &&
                                          _view != _TaskView.moscow &&
                                          _selectedProjectId == project.id,
                                      _tasks
                                          .where(
                                            (task) =>
                                                task.projectId == project.id,
                                          )
                                          .length,
                                      () => _selectProject(project.id, drawer),
                                      accent: _projectAccent(project.id),
                                      trailing: PopupMenuButton<String>(
                                        tooltip: 'Действия с проектом',
                                        icon: const Icon(
                                          Icons.more_vert_rounded,
                                          size: 18,
                                          color: _navMuted,
                                        ),
                                        onSelected: (value) {
                                          if (value == 'delete')
                                            _deleteProject(project);
                                        },
                                        itemBuilder: (_) => const [
                                          PopupMenuItem(
                                            value: 'delete',
                                            child: Text('Удалить проект'),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                      ],
                    ),
                  ),
                ),
                const Divider(color: Color(0xFF37433A)),
                _navigationRow(
                  'Корзина',
                  Icons.delete_outline_rounded,
                  _trashMode,
                  _trashTasks.length,
                  () => _openTrash(drawer),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text(
                    'Место для ваших идей и дел',
                    style: TextStyle(color: _navMuted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _projectAccent(int id) => const [
    Color(0xFF6EA9FF),
    Color(0xFFFFBC70),
    Color(0xFF73D4B7),
    Color(0xFFD09DF3),
    Color(0xFFFF8FA4),
  ][id.abs() % 5];

  Widget _navigationRow(
    String title,
    IconData icon,
    bool selected,
    int? count,
    VoidCallback onTap, {
    Widget? trailing,
    Color? accent,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Material(
        color: selected ? AppTheme.lime : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            height: 43,
            child: Row(
              children: [
                const SizedBox(width: 10),
                Icon(
                  icon,
                  size: 19,
                  color: selected ? AppTheme.ink : (accent ?? _navMuted),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? AppTheme.ink : const Color(0xFFF2F6F1),
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (count != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? const Color(0xFF243021)
                          : const Color(0xFF252F27),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '$count',
                      style: const TextStyle(
                        color: Color(0xFFEFF6EF),
                        fontSize: 11,
                      ),
                    ),
                  ),
                if (trailing != null) trailing,
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _priorityColor(String priority) => switch (priority) {
    'high' => const Color(0xFFDA5262),
    'low' => const Color(0xFF358E83),
    _ => const Color(0xFFB77925),
  };

  String _priorityLabel(String priority) => switch (priority) {
    'high' => 'Высокий',
    'low' => 'Низкий',
    _ => 'Средний',
  };

  String _statusLabel(String status) => switch (status) {
    'in_progress' => 'В работе',
    'done' => 'Готово',
    _ => 'Сделать',
  };

  Widget _tag(IconData icon, String label, Color foreground, Color background) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: foreground),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 160),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showSeries(Task task) async {
    final members =
        _tasks.where((item) => item.seriesId == task.seriesId).toList()
          ..sort((a, b) => (a.startDate ?? '').compareTo(b.startDate ?? ''));
    if (!mounted) return;
    final selected = await showDialog<Task>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Серия задач'),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              Text(
                'Экземпляров: ${members.length}. Статусы меняются отдельно.',
              ),
              for (final item in members)
                ListTile(
                  leading: Icon(
                    item.isDone
                        ? Icons.check_circle_outline
                        : Icons.event_outlined,
                  ),
                  title: Text(item.title),
                  subtitle: Text(
                    '${item.startDate ?? 'Без даты'} · ${item.isDone ? 'Выполнено' : 'Не завершено'}',
                  ),
                  onTap: () => Navigator.pop(context, item),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
    if (selected != null && mounted) await _editTask(selected);
  }

  Widget _taskCard(Task task) {
    final (done, total) = _progress[task.id] ?? (0, 0);
    final isChild = _progress.containsKey(task.parentId);
    final expanded = _expandedTasks.contains(task.id);
    void toggleBranch() => setState(() {
      if (expanded) {
        _expandedTasks.remove(task.id);
      } else {
        _expandedTasks.add(task.id);
      }
    });
    Widget branch() => QuickSubtasks(
      root: task,
      children: _children,
      projectNames: {for (final p in _projects) p.id: p.name},
      onToggle: _saving ? null : (child) => _setStatus(child, child.isDone ? 'todo' : 'done'),
    );
    Widget filesChip() => ActionChip(
      avatar: const Icon(Icons.attach_file, size: 16),
      label: Text(task.attachmentCount > 0 ? 'Файлы · ${task.attachmentCount}' : 'Файлы'),
      onPressed: () => _openFiles(task),
    );
    final scheme = Theme.of(context).colorScheme;
    final project = _projects.where((item) => item.id == task.projectId);
    final started = DateTime.tryParse(task.startDate ?? '');
    final due = DateTime.tryParse(task.deadline ?? '');
    final daysLeft = task.isDone ? null : task.daysUntilDeadline();
    final overdue = task.isOverdue;
    final dueLabel = due == null
        ? null
        : '${due.day.toString().padLeft(2, '0')}.'
              '${due.month.toString().padLeft(2, '0')}.'
              '${due.year}'
              "${task.deadlineClock != null ? ' · ${task.deadlineClock}' : ''}";
    if (androidUI) {
      Future<void> actions() async {
        final action = await showModalBottomSheet<String>(
          context: context,
          useSafeArea: true,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (ctx) {
            final labels = {
              'edit': 'Редактировать',
              'todo': 'Сделать',
              'in_progress': 'В работе',
              'done': 'Готово',
              if (task.isOverdue) 'reschedule': 'Перенести срок',
              'child': 'Добавить подзадачу',
              'graph': 'Показать связи',
              'files': 'Файлы задачи',
              'checklist': 'Чек-лист',
              'notes': 'Заметки задачи',
              if (task.seriesId != null) 'series': 'Серия',
              'delete': 'Удалить',
            };
            return SafeArea(
              child: FractionallySizedBox(
                heightFactor: .78,
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  children: [
                    ListTile(
                      title: Text(
                        task.title,
                        style: Theme.of(ctx).textTheme.titleLarge,
                      ),
                      subtitle: Text(
                        [
                          if (task.description.isNotEmpty) task.description,
                          if (started != null) 'Начало: ${task.startDate}',
                          _priorityLabel(task.priority),
                          ...task.tags,
                        ].join(' · '),
                      ),
                    ),
                    for (final entry in labels.entries)
                      ListTile(
                        title: Text(entry.value),
                        trailing: entry.key == task.status
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => Navigator.pop(ctx, entry.key),
                      ),
                  ],
                ),
              ),
            );
          },
        );
        if (!mounted || action == null || _saving) return;
        switch (action) {
          case 'edit':
            _editTask(task);
          case 'reschedule':
            _reschedule(task);
          case 'child':
            _createTask(parent: task);
          case 'graph':
            _openGraph(false, task.id);
          case 'files':
            _openFiles(task);
          case 'checklist':
            _openChecklist(task);
          case 'notes':
            _openTaskNotes(task);
          case 'series':
            _showSeries(task);
          case 'delete':
            _deleteTask(task);
          default:
            if (task.status != action) _setStatus(task, action);
        }
      }

      final meta = [
        if (project.isNotEmpty) project.first.name,
        if (isChild) 'Подзадача',
        if (_view != _TaskView.board) _statusLabel(task.status),
      ];
      final body = Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _saving ? null : actions,
          child: Row(
            children: [
              Container(
                width: 4,
                height: 38,
                color: _priorityColor(task.priority),
              ),
              Checkbox(
                value: task.isDone,
                onChanged: _saving
                    ? null
                    : (_) => _setStatus(task, task.isDone ? 'todo' : 'done'),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          decoration: task.isDone
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (dueLabel != null)
                        Text(
                          overdue ? 'Просрочено · $dueLabel' : dueLabel,
                          style: TextStyle(
                            fontSize: 12,
                            color: overdue
                                ? scheme.error
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      if (total > 0)
                        TextButton.icon(
                          onPressed: toggleBranch,
                          icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
                          label: Text('Подзадачи $done/$total'),
                        ),
                      if (task.attachmentCount > 0) filesChip(),
                      if (meta.isNotEmpty)
                        Text(
                          meta.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Действия с задачей',
                onPressed: _saving ? null : actions,
                icon: const Icon(Icons.more_horiz),
              ),
            ],
          ),
        ),
      );
      final tile = expanded ? Column(children: [body, branch()]) : body;
      if (_view != _TaskView.list) return tile;
      return Dismissible(
        key: ValueKey(task.id),
        direction: _saving
            ? DismissDirection.none
            : DismissDirection.horizontal,
        background: const Align(
          alignment: Alignment.centerLeft,
          child: Icon(Icons.edit),
        ),
        secondaryBackground: const Align(
          alignment: Alignment.centerRight,
          child: Icon(Icons.more_horiz),
        ),
        confirmDismiss: (direction) async {
          if (direction == DismissDirection.startToEnd) {
            _editTask(task);
          } else {
            actions();
          }
          return false;
        },
        child: tile,
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 12, 7, 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(11),
        boxShadow: const [
          BoxShadow(
            color: Color(0x09263C63),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 4,
            height: 34,
            margin: const EdgeInsets.only(top: 8, right: 4),
            decoration: BoxDecoration(
              color: task.isDone
                  ? const Color(0xFF52B99A)
                  : _priorityColor(task.priority),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          Checkbox(
            value: task.isDone,
            onChanged: _saving
                ? null
                : (_) => _setStatus(task, task.isDone ? 'todo' : 'done'),
          ),
          Expanded(
            child: InkWell(
              onTap: _saving ? null : () => _editTask(task),
              child: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      style: TextStyle(
                        color: task.isDone
                            ? scheme.onSurfaceVariant
                            : scheme.onSurface,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        decoration: task.isDone
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    if (expanded) branch(),
                    if (task.description.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        task.description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 6,
                      runSpacing: 7,
                      children: [
                        if (task.attachmentCount > 0) filesChip(),
                        if (isChild || total > 0)
                          ActionChip(
                            avatar: const Icon(
                              Icons.account_tree_outlined,
                              size: 16,
                            ),
                            label: Text(
                              total == 0
                                  ? 'Подзадача'
                                  : 'Подзадачи · $done/$total',
                            ),
                            onPressed: total > 0 ? toggleBranch : () => _openGraph(false, task.id),
                          ),
                        if (task.seriesId != null)
                          ActionChip(
                            avatar: const Icon(Icons.repeat, size: 16),
                            label: const Text('Серия'),
                            onPressed: () => _showSeries(task),
                          ),
                        if (task.isOverdue)
                          _tag(
                            Icons.warning_amber_rounded,
                            'Просрочено',
                            const Color(0xFFAB2339),
                            const Color(0xFFFFECEF),
                          ),
                        if (started != null)
                          _tag(
                            Icons.play_arrow_rounded,
                            'С ${started.day.toString().padLeft(2, '0')}.'
                            '${started.month.toString().padLeft(2, '0')}.'
                            '${started.year}'
                            "${task.startTime != null ? ' · ${task.startTime!.substring(0, 5)}' : ''}",
                            _muted,
                            const Color(0xFFF2F5F2),
                          ),
                        _tag(
                          Icons.flag_outlined,
                          _priorityLabel(task.priority),
                          _priorityColor(task.priority),
                          _priorityColor(task.priority).withValues(alpha: 0.10),
                        ),
                        if (dueLabel != null)
                          _tag(
                            Icons.calendar_today_outlined,
                            overdue ? 'Просрочено · $dueLabel' : dueLabel,
                            overdue ? const Color(0xFFAB2339) : _muted,
                            overdue
                                ? const Color(0xFFFFECEF)
                                : const Color(0xFFF2F5F2),
                          ),
                        if (daysLeft != null)
                          _tag(
                            Icons.hourglass_bottom_outlined,
                            deadlineCountdownLabel(daysLeft),
                            daysLeft < 0 ? const Color(0xFFAB2339) : _blue,
                            daysLeft < 0
                                ? const Color(0xFFFFECEF)
                                : const Color(0xFFEFF8DC),
                          ),
                        if (project.isNotEmpty)
                          _tag(
                            Icons.folder_outlined,
                            project.first.name,
                            _blue,
                            const Color(0xFFEFF8DC),
                          ),
                        for (final tag in task.tags)
                          _tag(
                            Icons.sell_outlined,
                            tag,
                            const Color(0xFF6558A6),
                            const Color(0xFFF2EFFF),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    PopupMenuButton<String>(
                      tooltip: 'Изменить статус',
                      enabled: !_saving,
                      onSelected: (value) => _setStatus(task, value),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'todo', child: Text('Сделать')),
                        PopupMenuItem(
                          value: 'in_progress',
                          child: Text('В работе'),
                        ),
                        PopupMenuItem(value: 'done', child: Text('Готово')),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _statusLabel(task.status),
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Icon(
                              Icons.arrow_drop_down,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (task.isOverdue) ...[
                      const SizedBox(height: 9),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          TextButton.icon(
                            onPressed: _saving ? null : () => _reschedule(task),
                            icon: const Icon(Icons.event_repeat, size: 16),
                            label: const Text('Перенести срок'),
                          ),
                          TextButton.icon(
                            onPressed: _saving ? null : () => _deleteTask(task),
                            icon: const Icon(Icons.delete_outline, size: 16),
                            label: const Text('Удалить'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Действия с задачей',
            icon: Icon(Icons.more_horiz_rounded, color: scheme.onSurfaceVariant),
            onSelected: (value) {
              if (value == 'child') _createTask(parent: task);
              if (value == 'graph') _openGraph(false, task.id);
              if (value == 'edit') _editTask(task);
              if (value == 'files') _openFiles(task);
              if (value == 'checklist') _openChecklist(task);
              if (value == 'notes') _openTaskNotes(task);
              if (value == 'delete') _deleteTask(task);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Редактировать')),
              PopupMenuItem(value: 'child', child: Text('Добавить подзадачу')),
              PopupMenuItem(value: 'graph', child: Text('Показать связи')),
              PopupMenuItem(value: 'files', child: Text('Файлы задачи')),
              PopupMenuItem(value: 'checklist', child: Text('Чек-лист')),
              PopupMenuItem(value: 'notes', child: Text('Заметки задачи')),
              PopupMenuItem(value: 'delete', child: Text('Удалить')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _boardColumn(
    String title,
    String status,
    List<Task> tasks,
    Color accent,
    double width,
  ) {
    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(11, 5, 4, 5),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Row(
                children: [
                  CircleAvatar(radius: 5, backgroundColor: accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '${tasks.length}',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Добавить задачу в «$title»',
                    onPressed: _saving
                        ? null
                        : () => _createTask(status: status),
                    icon: Icon(Icons.add_rounded, color: accent, size: 20),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (tasks.isEmpty)
              SizedBox(
                height: 180,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.inbox_outlined,
                      size: 28,
                      color: accent.withValues(alpha: 0.65),
                    ),
                    const SizedBox(height: 9),
                    Text(
                      'Здесь пока пусто',
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                    ),
                  ],
                ),
              ),
            for (final task in tasks) _taskCard(task),
          ],
        ),
      ),
    );
  }

  Widget _viewSelector() => SegmentedButton<_TaskView>(
    showSelectedIcon: false,
    style: ButtonStyle(
      visualDensity: VisualDensity.compact,
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 11, vertical: 12),
      ),
      side: const WidgetStatePropertyAll(BorderSide(color: _line)),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppTheme.lime
            : Theme.of(context).colorScheme.surface,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppTheme.ink
            : Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    ),
    segments: const [
      ButtonSegment(
        value: _TaskView.board,
        icon: Icon(Icons.view_kanban_outlined),
        label: Text('Доска'),
      ),
      ButtonSegment(
        value: _TaskView.list,
        icon: Icon(Icons.view_list_rounded),
        label: Text('Список'),
      ),
      ButtonSegment(
        value: _TaskView.calendar,
        icon: Icon(Icons.calendar_month_outlined),
        label: Text('Календарь'),
      ),
      ButtonSegment(
        value: _TaskView.timeline,
        icon: Icon(Icons.view_week_outlined),
        label: Text('Таймлайн'),
      ),
    ],
    selected: {_view},
    onSelectionChanged: (value) => _changeView(value.first),
  );

  Widget _content(double width, bool mobile) {
    final scheme = Theme.of(context).colorScheme;
    final tasks = _visibleTasks;
    final done = tasks.where((task) => task.isDone).toList();
    final pending = tasks.where((task) => task.status == 'todo').toList();
    final inProgress = tasks
        .where((task) => task.status == 'in_progress')
        .toList();
    final padding = androidUI
        ? 12.0
        : mobile
        ? 18.0
        : 32.0;
    final available = width - 2 * padding;
    final toolbarWidth = available - 32;
    final columnWidth = mobile
        ? 300.0
        : ((available - 32) / 3).clamp(290.0, 480.0);

    return Column(
      children: [
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              padding,
              androidUI ? 4 : 26,
              padding,
              androidUI ? 96 : 32,
            ),
            children: [
              if (androidUI) ...[
                MobileHeader(
                  _pageTitle,
                  menu: mobile
                      ? () => _shellKey.currentState?.openDrawer()
                      : null,
                  actions: [
                    if (_view == _TaskView.board)
                      IconButton(
                        tooltip: 'Новая задача',
                        onPressed: _saving
                            ? null
                            : () => _createTask(
                                status: const [
                                  'todo',
                                  'in_progress',
                                  'done',
                                ][_lane],
                              ),
                        icon: const Icon(Icons.add_circle),
                      ),
                    IconButton(
                      tooltip: 'Обновить',
                      onPressed: _loading || _saving ? null : _refresh,
                      icon: const Icon(Icons.refresh),
                    ),
                    IconButton(
                      tooltip: 'Фильтры и сортировка',
                      onPressed: () =>
                          setState(() => _filtersExpanded = !_filtersExpanded),
                      icon: Icon(
                        _filtersExpanded ? Icons.close : Icons.tune,
                        color: _hasFilters ? scheme.primary : null,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _search,
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Поиск задач',
                          prefixIcon: Icon(Icons.search),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    PopupMenuButton<_TaskView>(
                      tooltip: 'Вид задач',
                      onSelected: _changeView,
                      itemBuilder: (_) => [
                        for (final v in {
                          _TaskView.board: 'Доска',
                          _TaskView.list: 'Список',
                          _TaskView.calendar: 'Календарь',
                          _TaskView.timeline: 'Таймлайн',
                        }.entries)
                          CheckedPopupMenuItem(
                            value: v.key,
                            checked: v.key == _view,
                            child: Text(v.value),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Row(
                          children: [
                            Text(switch (_view) {
                              _TaskView.board => 'Доска',
                              _TaskView.list => 'Список',
                              _TaskView.calendar => 'Календарь',
                              _TaskView.timeline => 'Таймлайн',
                              _ => 'Вид',
                            }),
                            const Icon(Icons.expand_more),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (_selectedProjectId != null && _selectedProjectId! > 0)
                  TextButton(
                    onPressed: () =>
                        _openMonthlyAnalytics(_selectedProjectId, false),
                    child: const Text('Аналитика проекта'),
                  ),
                if (_filtersExpanded || _selectedProjectId == -1)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilterChip(
                      label: const Text('Без проекта'),
                      selected: _selectedProjectId == -1,
                      onSelected: (v) => _selectProject(v ? -1 : null, false),
                    ),
                  ),
              ] else ...[
                if (mobile)
                  Builder(
                    builder: (context) => Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        tooltip: 'Открыть проекты',
                        onPressed: () => Scaffold.of(context).openDrawer(),
                        icon: const Icon(Icons.menu_rounded),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  _pageTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: mobile ? 24 : 28,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${tasks.length} задач · ${done.length} выполнено',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                if (_selectedProjectId != null &&
                    _selectedProjectId! > 0 &&
                    (_view == _TaskView.board || _view == _TaskView.list))
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonalIcon(
                        onPressed: () =>
                            _openMonthlyAnalytics(_selectedProjectId, false),
                        icon: const Icon(Icons.insights_outlined),
                        label: const Text('Аналитика проекта за месяц'),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                if (!_notesMode &&
                    !_scheduleMode &&
                    !_trashMode &&
                    !_statsMode &&
                    _view != _TaskView.matrix &&
                    _view != _TaskView.moscow)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilterChip(
                      avatar: Icon(
                        Icons.inbox_outlined,
                        size: 20,
                        color: _selectedProjectId == -1 ? Colors.white : _blue,
                      ),
                      label: Text(
                        _selectedProjectId == -1
                            ? 'Только задачи без проекта'
                            : 'Показать задачи без проекта',
                      ),
                      selected: _selectedProjectId == -1,
                      showCheckmark: true,
                      checkmarkColor: Colors.white,
                      backgroundColor: const Color(0xFFE9F5D6),
                      selectedColor: _blue,
                      side: const BorderSide(color: _blue, width: 1.5),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _selectedProjectId == -1 ? Colors.white : _blue,
                      ),
                      onSelected: (selected) =>
                          _selectProject(selected ? -1 : null, false),
                    ),
                  ),
                const SizedBox(height: 24),
              ],
              if (!androidUI ||
                  _filtersExpanded ||
                  _view == _TaskView.calendar ||
                  _view == _TaskView.timeline)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border.all(color: scheme.outlineVariant),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (!androidUI) ...[
                            SizedBox(
                              width: mobile ? toolbarWidth : 300,
                              child: TextField(
                                controller: _search,
                                decoration: const InputDecoration(
                                  hintText: 'Поиск задач',
                                  prefixIcon: Icon(Icons.search_rounded),
                                ),
                              ),
                            ),
                            if (mobile)
                              OutlinedButton.icon(
                                onPressed: () => setState(
                                  () => _filtersExpanded = !_filtersExpanded,
                                ),
                                icon: Icon(
                                  _filtersExpanded
                                      ? Icons.expand_less_rounded
                                      : Icons.tune_rounded,
                                ),
                                label: Text(
                                  _filtersExpanded
                                      ? 'Скрыть фильтры'
                                      : 'Фильтры и сортировка',
                                ),
                              ),
                            if (_view == _TaskView.matrix ||
                                _view == _TaskView.moscow)
                              OutlinedButton.icon(
                                onPressed: () => _changeView(_TaskView.board),
                                icon: const Icon(Icons.arrow_back_rounded),
                                label: const Text('К задачам'),
                              )
                            else
                              SizedBox(
                                width: mobile
                                    ? toolbarWidth
                                    : (toolbarWidth < 620
                                          ? toolbarWidth
                                          : 620.0),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: _viewSelector(),
                                ),
                              ),
                          ],
                          if ((!mobile || _filtersExpanded) &&
                              _view != _TaskView.calendar &&
                              _view != _TaskView.timeline)
                            SizedBox(
                              width: 195,
                              child: DropdownButtonFormField<String>(
                                key: ValueKey(_sortBy),
                                initialValue: _sortBy ?? 'none',
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Сортировка',
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'none',
                                    child: Text('По умолчанию'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'priority',
                                    child: Text('По приоритету'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'deadline',
                                    child: Text('По дедлайну'),
                                  ),
                                ],
                                onChanged: _loading
                                    ? null
                                    : (value) => _changeSort(
                                        value == 'none' ? null : value,
                                      ),
                              ),
                            ),
                          if ((!mobile || _filtersExpanded) &&
                              _view != _TaskView.calendar &&
                              _view != _TaskView.timeline)
                            IconButton(
                              tooltip: _descending
                                  ? 'Обратный порядок'
                                  : 'Основной порядок',
                              onPressed: _sortBy == null || _loading
                                  ? null
                                  : () {
                                      setState(
                                        () => _descending = !_descending,
                                      );
                                      _loadTasks();
                                    },
                              icon: Icon(
                                _descending
                                    ? Icons.arrow_upward_rounded
                                    : Icons.arrow_downward_rounded,
                              ),
                            ),
                          if (MediaQuery.sizeOf(context).width >= 600 &&
                              (!androidUI || _view != _TaskView.board))
                            Tooltip(
                              message: 'Новая задача · Ctrl+N',
                              child: FilledButton.icon(
                                onPressed: _saving ? null : _createTask,
                                icon: const Icon(Icons.add_rounded),
                                label: const Text('Новая задача'),
                              ),
                            ),
                          if (!mobile || _filtersExpanded)
                            Tooltip(
                              message: 'Набор задач · Ctrl+Shift+N',
                              child: TextButton.icon(
                                onPressed: _saving ? null : _openTemplates,
                                icon: const Icon(Icons.playlist_add_outlined),
                                label: const Text('Набор задач'),
                              ),
                            ),
                          if (_view == _TaskView.calendar ||
                              _view == _TaskView.timeline) ...[
                            OutlinedButton.icon(
                              onPressed: _saving ? null : _createSchedule,
                              icon: const Icon(Icons.event_note_outlined),
                              label: const Text('Добавить занятие'),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text('Показывать расписание'),
                                const SizedBox(width: 5),
                                Switch(
                                  value: _showSchedule,
                                  onChanged:
                                      _calendarLoading || _timelineLoading
                                      ? null
                                      : _toggleSchedule,
                                ),
                              ],
                            ),
                          ],
                          if (!androidUI)
                            IconButton(
                              tooltip: 'Обновить',
                              onPressed: _loading || _saving ? null : _refresh,
                              icon: const Icon(Icons.refresh_rounded),
                            ),
                        ],
                      ),
                      if (!mobile || _filtersExpanded)
                        const SizedBox(height: 14),
                      if (!mobile || _filtersExpanded)
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SizedBox(
                              width: 158,
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('status-\$_statusFilter'),
                                initialValue: _statusFilter ?? 'all',
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Статус',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'all',
                                    child: Text('Все'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'todo',
                                    child: Text('Сделать'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'in_progress',
                                    child: Text('В работе'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'done',
                                    child: Text('Готово'),
                                  ),
                                ],
                                onChanged: _loading
                                    ? null
                                    : (value) => _changeFilters(
                                        status: value == 'all' ? null : value,
                                        changeStatus: true,
                                      ),
                              ),
                            ),
                            SizedBox(
                              width: 158,
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('priority-\$_priorityFilter'),
                                initialValue: _priorityFilter ?? 'all',
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Приоритет',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'all',
                                    child: Text('Все'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'high',
                                    child: Text('Высокий'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'medium',
                                    child: Text('Средний'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'low',
                                    child: Text('Низкий'),
                                  ),
                                ],
                                onChanged: _loading
                                    ? null
                                    : (value) => _changeFilters(
                                        priority: value == 'all' ? null : value,
                                        changePriority: true,
                                      ),
                              ),
                            ),
                            SizedBox(
                              width: 190,
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('tag-\$_tagFilter'),
                                initialValue: _tagFilter ?? '',
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Тег',
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: '',
                                    child: Text('Все теги'),
                                  ),
                                  for (final tag in _availableTags)
                                    DropdownMenuItem(
                                      value: tag,
                                      child: Text(tag),
                                    ),
                                ],
                                onChanged: _loading
                                    ? null
                                    : (value) => _changeFilters(
                                        tag: value == '' ? null : value,
                                        changeTag: true,
                                      ),
                              ),
                            ),
                            FilterChip(
                              label: const Text('Просроченные'),
                              avatar: const Icon(
                                Icons.warning_amber_rounded,
                                size: 18,
                              ),
                              selected: _overdueOnly,
                              onSelected: _loading
                                  ? null
                                  : (value) => _changeFilters(overdue: value),
                            ),
                            if (_hasFilters)
                              TextButton(
                                onPressed: _loading ? null : _clearFilters,
                                child: const Text('Сбросить фильтры'),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              SizedBox(height: androidUI ? 10 : 24),
              if (_error != null)
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      children: [
                        Text(_error!),
                        TextButton(
                          onPressed: _refresh,
                          child: const Text('Повторить'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_view == _TaskView.list && !_loading && tasks.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border.all(color: scheme.outlineVariant),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: AppEmptyState(
                    icon: _search.text.isNotEmpty
                        ? Icons.search_off_rounded
                        : Icons.task_alt_rounded,
                    title: _search.text.isNotEmpty
                        ? 'По запросу ничего не найдено'
                        : 'Здесь пока нет задач',
                    description: _search.text.isNotEmpty
                        ? 'Попробуйте изменить запрос или сбросить фильтры.'
                        : 'Добавьте первую задачу и начните планировать работу.',
                    actionLabel: _search.text.isEmpty ? 'Новая задача' : null,
                    onAction: _search.text.isEmpty && !_saving
                        ? _createTask
                        : null,
                  ),
                )
              else if (androidUI && _view == _TaskView.board)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragEnd: (d) {
                    final speed = d.primaryVelocity ?? 0;
                    if (speed.abs() > 120)
                      setState(
                        () =>
                            _lane = (_lane + (speed < 0 ? 1 : -1)).clamp(0, 2),
                      );
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          for (var i = 0; i < 3; i++)
                            Expanded(
                              child: InkWell(
                                onTap: () => setState(() => _lane = i),
                                child: Container(
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(
                                        width: 2,
                                        color: _lane == i
                                            ? scheme.primary
                                            : scheme.outlineVariant,
                                      ),
                                    ),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                  child: Text(
                                    '${const ["Сделать", "В работе", "Готово"][i]} · ${[pending, inProgress, done][i].length}',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: _lane == i
                                          ? scheme.primary
                                          : scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if ([pending, inProgress, done][_lane].isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(32),
                          child: Text(
                            'Здесь пока пусто',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      for (final task in [pending, inProgress, done][_lane])
                        _taskCard(task),
                    ],
                  ),
                )
              else if (_view == _TaskView.board)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _boardColumn(
                        'Сделать',
                        'todo',
                        pending,
                        const Color(0xFF5E83F5),
                        columnWidth,
                      ),
                      const SizedBox(width: 16),
                      _boardColumn(
                        'В работе',
                        'in_progress',
                        inProgress,
                        const Color(0xFFEAAC56),
                        columnWidth,
                      ),
                      const SizedBox(width: 16),
                      _boardColumn(
                        'Готово',
                        'done',
                        done,
                        const Color(0xFF38B990),
                        columnWidth,
                      ),
                    ],
                  ),
                )
              else if (_view == _TaskView.matrix)
                TaskMatrixBoard(
                  tasks: tasks,
                  taskBuilder: _taskCard,
                  onMove: _moveTaskInMatrix,
                )
              else if (_view == _TaskView.moscow)
                TaskMoscowBoard(
                  tasks: tasks,
                  taskBuilder: _taskCard,
                  onMove: _setMoscow,
                )
              else if (_view == _TaskView.calendar)
                TaskCalendar(
                  month: _displayMonth,
                  tasksByDay: _calendarTasksByDay,
                  scheduleByDay: _calendarScheduleByDay,
                  showSchedule: _showSchedule,
                  selectedDay: _selectedDay,
                  mobile: mobile,
                  loading: _calendarLoading,
                  error: _calendarError,
                  onMonthChanged: _changeMonth,
                  onDaySelected: (day) => setState(() => _selectedDay = day),
                  onRetry: _loadCalendar,
                  taskBuilder: _taskCard,
                  onCancelOccurrence: _occurrenceActions,
                )
              else if (_view == _TaskView.timeline)
                TaskTimeline(
                  start: _timelineStart,
                  end: _timelineEnd,
                  days: _timelineDays,
                  week: _timelineWeek,
                  loading: _timelineLoading,
                  error: _timelineError,
                  onNavigate: _navigateTimeline,
                  onToday: () {
                    setState(
                      () => _timelineDate = DateUtils.dateOnly(DateTime.now()),
                    );
                    _loadTimeline();
                  },
                  onDateSelected: (day) {
                    setState(() => _timelineDate = DateUtils.dateOnly(day));
                    _loadTimeline();
                  },
                  onWeekChanged: _switchTimelineMode,
                  onRetry: _loadTimeline,
                  onTaskTap: _editTask,
                  onScheduleTap: _occurrenceActions,
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    children: [for (final task in tasks) _taskCard(task)],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _deletePermanently(Task task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить навсегда?'),
        content: Text('«${task.title}» уже нельзя будет восстановить.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить навсегда'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _perform(() => _api.deleteTaskPermanently(task.id));
    }
  }

  Widget _trashContent(bool mobile) {
    final width = MediaQuery.sizeOf(context).width;
    return ListView(
      padding: EdgeInsets.symmetric(horizontal: mobile ? 18 : 32, vertical: 24),
      children: [
        if (mobile)
          Align(
            alignment: Alignment.centerLeft,
            child: Builder(
              builder: (context) => IconButton(
                tooltip: 'Открыть меню',
                onPressed: () => Scaffold.of(context).openDrawer(),
                icon: const Icon(Icons.menu_rounded),
              ),
            ),
          ),
        Text(
          'РАБОЧЕЕ ПРОСТРАНСТВО  /  КОРЗИНА',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Корзина',
          style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          '${_trashTasks.length} удалённых задач',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 24),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_error!, style: const TextStyle(color: Colors.red)),
          ),
        if (!_loading && _trashTasks.isEmpty)
          Container(
            height: 205,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.delete_outline_rounded, size: 38),
                SizedBox(height: 12),
                Text(
                  'Корзина пуста',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        for (final task in _trashTasks)
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width < 800 ? width : 850),
            child: Card(
              margin: const EdgeInsets.only(bottom: 12),
              color: Theme.of(context).colorScheme.surface,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Статус: ${switch (task.status) {
                        'done' => 'Готово',
                        'in_progress' => 'В работе',
                        _ => 'Сделать',
                      }}${task.deletedAt == null ? '' : '  ·  Удалено ${task.deletedAt!.substring(0, 10)}'}',
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _saving
                              ? null
                              : () => _perform(() => _api.restoreTask(task.id)),
                          icon: const Icon(Icons.restore_rounded, size: 18),
                          label: const Text('Восстановить'),
                        ),
                        TextButton.icon(
                          onPressed: _saving
                              ? null
                              : () => _deletePermanently(task),
                          icon: const Icon(
                            Icons.delete_forever_outlined,
                            size: 18,
                          ),
                          label: const Text('Удалить навсегда'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return TaskCreateShortcuts(
      onTemplates: _openTemplates,
      onProject: () {
        if (!_saving) _createProject();
      },
      onCreate: () {
        if (!_saving) _createTask();
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 1024;
          final contentWidth = compact
              ? constraints.maxWidth < 600
                    ? constraints.maxWidth
                    : constraints.maxWidth - 81
              : constraints.maxWidth - 252;
          return AppAdaptiveShell(
            scaffoldKey: _shellKey,
            sectionKey: _sectionKey,
            selectedIndex: _navigationIndex,
            onSelect: _selectDestination,
            sidebar: _sidebar(false),
            drawer: _sidebar(true),

            floatingActionButton:
                (androidUI &&
                        (_scheduleMode ||
                            _view == _TaskView.monthly ||
                            _view == _TaskView.board)) ||
                    _notesMode ||
                    _trashMode ||
                    _statsMode ||
                    _sectionKey == 'graph'
                ? null
                : FloatingActionButton(
                    tooltip: 'Новая задача',
                    onPressed: _saving ? null : _createTask,
                    child: const Icon(Icons.add_rounded),
                  ),
            body: _statsMode
                ? WeeklyStatsPage(
                    tasks: _tasks,
                    projects: _projects,
                    onCreateTask: () => _createTask(),
                    onDeleteTask: _saving ? null : _deleteTask,
                    onOpenTask: _editTask,
                    onMenu: compact
                        ? () => _shellKey.currentState?.openDrawer()
                        : null,
                  )
                : _trashMode
                ? _trashContent(compact)
                : _scheduleMode
                ? SchedulePage(
                    api: _api,
                    projects: _projects,
                    tasks: _tasks,
                    onlyWithoutProject: _selectedProjectId == -1,
                    onTaskTap: _editTask,
                    onCreateTask: () => _createTask(),
                    onChanged: () {
                      if (_showSchedule) _loadCalendar();
                    },
                    onShowCalendar: _openScheduleCalendar,
                    showMenu: compact,
                    selectedProjectId:
                        _selectedProjectId != null && _selectedProjectId! > 0
                        ? _selectedProjectId
                        : null,
                  )
                : _notesMode
                ? NotesPage(
                    api: _api,
                    projects: _projects,
                    tasks: _tasks,
                    onTasksChanged: _loadTasks,
                    showMenu: compact,
                    taskId: _notesTaskId,
                    onClearTask: () => setState(() => _notesTaskId = null),
                    onReturnToTask: () => setState(() {
                      _notesMode = false;
                      _notesTaskId = null;
                    }),
                  )
                : _view == _TaskView.graph
                ? GraphPage(
                    positions: _graphPositions,
                    api: _api,
                    tasks: _tasks,
                    initialTask: _graphFocus,
                    onMenu: compact
                        ? () => _shellKey.currentState?.openDrawer()
                        : null,
                    onEdit: _editTask,
                    onOpenNote: _graphNote,
                    onProject: (id) => _selectProject(id, false),
                    onCreate: (task, project) =>
                        _createTask(parent: task, graphProjectId: project),
                    onChanged: _loadTasks,
                  )
                : _view == _TaskView.monthly
                ? MonthlyAnalyticsPage(
                    tasks: _tasks,
                    projects: _projects,
                    projectId: _selectedProjectId,
                    onProjectChanged: (id) =>
                        setState(() => _selectedProjectId = id),
                    onOpenTask: _editTask,
                    onMenu: compact
                        ? () => _shellKey.currentState?.openDrawer()
                        : null,
                  )
                : _content(contentWidth, compact),
          );
        },
      ),
    );
  }
}
