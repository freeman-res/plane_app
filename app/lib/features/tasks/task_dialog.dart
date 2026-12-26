import '../../mobile/android_ui.dart';

import 'package:material_ui/material_ui.dart';

import '../projects/project.dart';
import 'task.dart';
import '../notes/note_file_dialog.dart';
import 'task_files_dialog.dart';

class TaskDraft {
  const TaskDraft(
    this.title,
    this.description,
    this.projectId, {
    required this.status,
    required this.priority,
    required this.urgent,
    required this.moscow,
    required this.startDate,
    this.startTime,
    this.endTime,
    required this.tags,
    this.deadline,
    this.repeat,
    this.file,
  });

  final String title;
  final String description;
  final int? projectId;
  final String status;
  final String priority;
  final bool? urgent;
  final String? moscow;
  final String startDate;
  final String? startTime;
  final String? endTime;
  final List<String> tags;
  final String? deadline;
  final Map<String, Object>? repeat;
  final NotePickedFile? file;
}

class TaskDialog extends StatefulWidget {
  const TaskDialog({
    super.key,
    this.task,
    this.onFiles,
    this.parentTitle,
    this.projects = const [],
    this.selectedProjectId,
    this.selectedStatus = 'todo',
  });

  final Task? task;
  final VoidCallback? onFiles;
  final String? parentTitle;
  final List<Project> projects;
  final int? selectedProjectId;
  final String selectedStatus;

  @override
  State<TaskDialog> createState() => _TaskDialogState();
}

class _TaskDialogState extends State<TaskDialog> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _tagsController = TextEditingController();
  int? _projectId;
  late String _status;
  late String _priority;
  late String _urgency;
  late String _moscow;
  late DateTime _startDate;
  DateTime? _deadline;
  TimeOfDay? _startTime;
  bool _automaticStart = false;
  TimeOfDay? _endTime;
  String _unit = 'once';
  int _interval = 1;
  int _count = 4;
  DateTime? _until;
  bool _invalidDates = false;
  String? _timeError;

  @override
  void initState() {
    super.initState();
    _titleController.text = widget.task?.title ?? '';
    _descriptionController.text = widget.task?.description ?? '';
    _tagsController.text = widget.task?.tags.join(', ') ?? '';
    _projectId = widget.task == null
        ? widget.selectedProjectId
        : widget.task!.projectId;
    _status = widget.task?.status ?? widget.selectedStatus;
    _priority = widget.task?.priority ?? 'medium';
    _moscow = widget.task?.moscow ?? 'unassigned';
    _urgency = switch (widget.task?.urgent) {
      true => 'urgent',
      false => 'not_urgent',
      null => 'auto',
    };
    _startDate =
        DateTime.tryParse(widget.task?.startDate ?? '') ??
        DateUtils.dateOnly(DateTime.now());
    _deadline = DateTime.tryParse(widget.task?.deadline ?? '');
    _automaticStart = widget.task == null;
    _startTime = _automaticStart
        ? TimeOfDay.now()
        : _parseTime(widget.task?.startTime);
    _endTime = _parseTime(widget.task?.endTime);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  // Check the limit before closing the form so an invalid series keeps its draft.
  bool _validSeries() {
    final first = DateTime.utc(
      _startDate.year,
      _startDate.month,
      _startDate.day,
    );
    final until = _until == null
        ? null
        : DateTime.utc(_until!.year, _until!.month, _until!.day);
    final duration = _deadline == null
        ? Duration.zero
        : DateTime.utc(
            _deadline!.year,
            _deadline!.month,
            _deadline!.day,
          ).difference(first);
    var total = 0;
    for (var index = 0; ; index++) {
      final step = index * _interval;
      final date = switch (_unit) {
        'day' => first.add(Duration(days: step)),
        'week' => first.add(Duration(days: step * 7)),
        'month' => DateTime.utc(first.year, first.month + step, first.day),
        _ => DateTime.utc(first.year + step, first.month, first.day),
      };
      if (until != null && date.isAfter(until)) return total >= 2;
      if (date.year > 9999) return false;
      if ((_unit == 'month' || _unit == 'year') && date.day != first.day)
        continue;
      if (++total > 366 || date.add(duration).year > 9999) return false;
      if (until == null && total == _count) return true;
    }
  }

  NotePickedFile? _file;
  String? _fileError;
  bool _picking = false;

  Future<void> _pick() async {
    setState(() {
      _picking = true;
      _fileError = null;
    });
    try {
      final file = await pickTaskFile();
      if (mounted && file != null) setState(() => _file = file);
    } catch (e) {
      if (mounted) setState(() => _fileError = e.toString());
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    if (_automaticStart) {
      final now = DateTime.now();
      _startDate = DateUtils.dateOnly(now);
      _startTime = TimeOfDay.fromDateTime(now);
    }
    if (_deadline != null && _deadline!.isBefore(_startDate)) {
      setState(() => _invalidDates = true);
      return;
    }
    if (DateUtils.isSameDay(_startDate, _deadline) &&
        _startTime != null &&
        _endTime != null &&
        (_startTime!.hour * 60 + _startTime!.minute >=
            _endTime!.hour * 60 + _endTime!.minute)) {
      setState(
        () => _timeError = 'Конец должен быть позже начала в тот же день',
      );
      return;
    }
    if (_unit != 'once' && !_validSeries()) {
      setState(
        () => _timeError = 'Измените интервал или конец серии. Нужно от 2 до 366 задач в допустимом диапазоне дат.',
      );
      return;
    }
    Navigator.of(context).pop(
      TaskDraft(
        _titleController.text.trim(),
        _descriptionController.text.trim(),
        _projectId,
        status: _status,
        file: _file,
        priority: _priority,
        urgent: switch (_urgency) {
          'urgent' => true,
          'not_urgent' => false,
          _ => null,
        },
        moscow: _moscow == 'unassigned' ? null : _moscow,
        startDate: _isoDate(_startDate),
        startTime: _startTime == null ? null : _isoTime(_startTime!),
        endTime: _endTime == null ? null : _isoTime(_endTime!),
        tags: _parseTags(),
        deadline: _deadline == null ? null : _isoDate(_deadline!),
        repeat: _unit == 'once'
            ? null
            : {
                'repeat_unit': _unit,
                'repeat_interval': _interval,
                if (_until == null)
                  'count': _count
                else
                  'ends_on': _isoDate(_until!),
              },
      ),
    );
  }

  List<String> _parseTags() => _tagsController.text
      .split(',')
      .map((tag) => tag.trim())
      .where((tag) => tag.isNotEmpty)
      .toList();

  String? _validateTags(String? value) {
    final tags = _parseTags();
    if (tags.length > 20) return 'Не больше 20 тегов';
    if (tags.any((tag) => tag.length > 32)) {
      return 'Название тега — не больше 32 символов';
    }
    final unique = tags.map((tag) => tag.toLowerCase()).toSet();
    if (unique.length != tags.length) return 'Уберите повторяющиеся теги';
    return null;
  }

  String _isoDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String _displayDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}.'
      '${date.month.toString().padLeft(2, '0')}.'
      '${date.year}';

  TimeOfDay? _parseTime(String? text) {
    if (text == null || text.length < 5) return null;
    final hour = int.tryParse(text.substring(0, 2));
    final minute = int.tryParse(text.substring(3, 5));
    return hour == null || minute == null
        ? null
        : TimeOfDay(hour: hour, minute: minute);
  }

  String _isoTime(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  Future<void> _chooseTime({required bool start}) async {
    final selected = await showTimePicker(
      context: context,
      helpText: start ? 'Время начала' : 'Время дедлайна',
      initialTime: start
          ? _startTime ?? const TimeOfDay(hour: 9, minute: 0)
          : _endTime ?? const TimeOfDay(hour: 16, minute: 0),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (selected != null && mounted) {
      setState(() {
        if (start) {
          _automaticStart = false;
          _startTime = selected;
        } else {
          _deadline ??= _startDate;
          _endTime = selected;
        }
        _timeError = null;
      });
    }
  }

  Future<void> _chooseStartDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(9999, 12, 31),
    );
    if (selected != null && mounted) {
      setState(() {
        _automaticStart = false;
        _startDate = selected;
        _timeError = null;
        _invalidDates = false;
      });
    }
  }

  Future<void> _chooseDeadline() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _deadline != null && !_deadline!.isBefore(_startDate)
          ? _deadline!
          : _startDate,
      firstDate: _startDate,
      lastDate: DateTime(9999, 12, 31),
    );
    if (selected != null && mounted) {
      setState(() {
        _deadline = selected;
        _timeError = null;
        _invalidDates = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: androidUI ? const EdgeInsets.all(8) : null,
      scrollable: true,
      title: Text(
        widget.parentTitle != null
            ? 'Новая подзадача'
            : widget.task == null
            ? 'Новая задача'
            : 'Редактировать задачу',
      ),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.parentTitle != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text('В задаче «${widget.parentTitle}»'),
                ),
              TextFormField(
                controller: _titleController,
                autofocus: true,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'Название',
                  border: OutlineInputBorder(),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Напиши название задачи'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descriptionController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Описание (необязательно)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              if (widget.onFiles != null)
                OutlinedButton.icon(
                  onPressed: widget.onFiles,
                  icon: const Icon(Icons.attach_file),
                  label: const Text('Файлы задачи'),
                )
              else if (widget.task == null) ...[
                if (_file == null)
                  OutlinedButton.icon(
                    onPressed: _picking ? null : _pick,
                    icon: const Icon(Icons.attach_file),
                    label: const Text('Прикрепить файл'),
                  )
                else
                  Row(
                    children: [
                      Expanded(child: Text(_file!.name)),
                      IconButton(
                        tooltip: 'Убрать файл',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => _file = null),
                      ),
                    ],
                  ),
                Text(
                  _unit != 'once'
                      ? 'Файл прикрепится к первой задаче серии.'
                      : fileHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (_fileError != null)
                  Text(
                    _fileError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _tagsController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Теги',
                  hintText: 'Например: учёба, важно',
                  helperText: 'Разделяйте теги запятой',
                  prefixIcon: Icon(Icons.sell_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: _validateTags,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _projectId ?? 0,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Проект'),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('Без проекта')),
                  for (final project in widget.projects)
                    DropdownMenuItem(
                      value: project.id,
                      child: Text(project.name),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _projectId = value == 0 ? null : value;
                }),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Статус'),
                items: const [
                  DropdownMenuItem(value: 'todo', child: Text('Сделать')),
                  DropdownMenuItem(
                    value: 'in_progress',
                    child: Text('В работе'),
                  ),
                  DropdownMenuItem(value: 'done', child: Text('Готово')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _status = value);
                },
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _priority,
                decoration: const InputDecoration(labelText: 'Приоритет'),
                items: const [
                  DropdownMenuItem(value: 'low', child: Text('Низкий')),
                  DropdownMenuItem(value: 'medium', child: Text('Средний')),
                  DropdownMenuItem(value: 'high', child: Text('Высокий')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _priority = value);
                },
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _moscow,
                decoration: const InputDecoration(
                  labelText: 'Категория MoSCoW',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'unassigned',
                    child: Text('Без категории'),
                  ),
                  DropdownMenuItem(
                    value: 'must',
                    child: Text('Must have — обязательно'),
                  ),
                  DropdownMenuItem(
                    value: 'should',
                    child: Text('Should have — желательно'),
                  ),
                  DropdownMenuItem(
                    value: 'could',
                    child: Text('Could have — при возможности'),
                  ),
                  DropdownMenuItem(
                    value: 'wont',
                    child: Text('Won’t have this time — не в этом этапе'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _moscow = value);
                },
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _urgency,
                decoration: const InputDecoration(
                  labelText: 'Срочность для матрицы',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'auto',
                    child: Text('По дедлайну (за 2 дня)'),
                  ),
                  DropdownMenuItem(value: 'urgent', child: Text('Срочно')),
                  DropdownMenuItem(
                    value: 'not_urgent',
                    child: Text('Не срочно'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _urgency = value);
                },
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Сроки задачи',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _chooseStartDate,
                    icon: const Icon(Icons.play_circle_outline, size: 18),
                    label: Text('Начало: ${_displayDate(_startDate)}'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _chooseTime(start: true),
                    icon: const Icon(Icons.schedule, size: 18),
                    label: Text(
                      _startTime == null
                          ? 'Время начала'
                          : _isoTime(_startTime!),
                    ),
                  ),
                  if (_startTime != null)
                    IconButton(
                      tooltip: 'Убрать время начала',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() {
                        _automaticStart = false;
                        _startTime = null;
                        _timeError = null;
                      }),
                    ),
                ],
              ),
              if (_automaticStart)
                Text(
                  'Начало — в момент создания задачи.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _chooseDeadline,
                      icon: const Icon(Icons.calendar_today_outlined, size: 17),
                      label: Text(
                        _deadline == null
                            ? 'Добавить дедлайн'
                            : 'До ${_displayDate(_deadline!)}',
                      ),
                    ),
                  ),
                  if (_deadline != null)
                    IconButton(
                      tooltip: 'Убрать дедлайн',
                      onPressed: () => setState(() {
                        _deadline = null;
                        _timeError = null;
                        _endTime = null;
                      }),
                      icon: const Icon(Icons.close_rounded),
                    ),
                ],
              ),
              if (_invalidDates)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Дедлайн не может быть раньше даты начала',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.schedule),
                      onPressed: () => _chooseTime(start: false),
                      label: Text(
                        _endTime == null
                            ? 'Указать время дедлайна'
                            : 'До ${_isoTime(_endTime!)}',
                      ),
                    ),
                  ),
                  if (_endTime != null)
                    IconButton(
                      tooltip: 'Убрать время',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() {
                        _endTime = null;
                        _timeError = null;
                      }),
                    ),
                ],
              ),
              if (_endTime == null)
                Text(
                  'Без времени срок действует до конца дня.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (widget.task == null) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _unit,
                  decoration: const InputDecoration(labelText: 'Повторять'),
                  items: const [
                    DropdownMenuItem(value: 'once', child: Text('Один раз')),
                    DropdownMenuItem(
                      value: 'day',
                      child: Text('Каждые N дней'),
                    ),
                    DropdownMenuItem(
                      value: 'week',
                      child: Text('Каждые N недель'),
                    ),
                    DropdownMenuItem(
                      value: 'month',
                      child: Text('Каждые N месяцев'),
                    ),
                    DropdownMenuItem(
                      value: 'year',
                      child: Text('Каждые N лет'),
                    ),
                  ],
                  onChanged: (value) => setState(() {
                    _unit = value ?? 'once';
                    _timeError = null;
                  }),
                ),
                if (_unit != 'once') ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    initialValue: '$_interval',
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Интервал (1–365)',
                    ),
                    onChanged: (value) => _interval = int.tryParse(value) ?? 0,
                    validator: (_) =>
                        _interval < 1 || _interval > 365 ? 'От 1 до 365' : null,
                  ),
                  const SizedBox(height: 12),
                  if (_until == null)
                    TextFormField(
                      initialValue: '$_count',
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Всего задач, включая первую',
                      ),
                      onChanged: (value) => _count = int.tryParse(value) ?? 0,
                      validator: (_) =>
                          _count < 2 || _count > 366 ? 'От 2 до 366' : null,
                    ),
                  TextButton.icon(
                    icon: const Icon(Icons.date_range_outlined),
                    label: Text(
                      _until == null
                          ? 'Завершить по дате'
                          : 'До ${_displayDate(_until!)} включительно',
                    ),
                    onPressed: () async {
                      if (_startDate == DateTime(9999, 12, 31)) {
                        setState(
                          () =>
                              _timeError = 'Выберите более раннюю дату начала',
                        );
                        return;
                      }
                      final first = DateTime(
                        _startDate.year,
                        _startDate.month,
                        _startDate.day + 1,
                      );
                      final date = await showDatePicker(
                        context: context,
                        firstDate: first,
                        initialDate: _until != null && !_until!.isBefore(first)
                            ? _until
                            : first,
                        lastDate: DateTime(9999, 12, 31),
                      );
                      if (mounted && date != null)
                        setState(() {
                          _until = date;
                          _timeError = null;
                        });
                    },
                  ),
                  if (_until != null)
                    TextButton(
                      onPressed: () => setState(() => _until = null),
                      child: const Text('Задать количество вместо даты'),
                    ),
                  Text(
                    'От 2 до 366 задач. Повтор по дате начала. '
                    'Без дедлайна срок совпадёт с началом. '
                    'Все следующие задачи получат статус «Сделать».',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ] else if (widget.task!.seriesId != null)
                const Text('Изменения затронут только эту задачу серии.'),
              if (widget.task?.completedAt case final completed?)
                Text('Завершена ${_displayDate(completed)}'),
              if (_timeError != null)
                Text(_timeError!, style: const TextStyle(color: Colors.red)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _picking ? null : _submit,
          child: Text(widget.task == null ? 'Создать' : 'Сохранить'),
        ),
      ],
    );
  }
}
