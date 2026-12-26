import '../../mobile/android_ui.dart';

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../projects/project.dart';
import '../tasks/task.dart';
import 'note.dart';
import 'note_file_dialog.dart';
import 'note_task_dialog.dart';
import 'note_text_controller.dart';
import '../../ui/app_theme.dart';

const _accent = Color(0xFF4269EF);

const _fonts = <(String, String)>[
  ('times', 'Times New Roman'),
  ('arial', 'Arial'),
  ('calibri', 'Calibri'),
  ('cambria', 'Cambria'),
  ('georgia', 'Georgia'),
  ('verdana', 'Verdana'),
  ('tahoma', 'Tahoma'),
  ('trebuchet', 'Trebuchet MS'),
  ('garamond', 'Garamond'),
  ('palatino', 'Palatino Linotype'),
  ('book_antiqua', 'Book Antiqua'),
  ('century_gothic', 'Century Gothic'),
  ('franklin_gothic', 'Franklin Gothic Medium'),
  ('candara', 'Candara'),
  ('corbel', 'Corbel'),
  ('constantia', 'Constantia'),
  ('consolas', 'Consolas'),
  ('courier', 'Courier New'),
  ('segoe', 'Segoe UI'),
  ('impact', 'Impact'),
];

const _fontColors = <(String, String)>[
  ('#192B45', 'Тёмный'),
  ('#000000', 'Чёрный'),
  ('#4269EF', 'Синий'),
  ('#7C4BD2', 'Фиолетовый'),
  ('#DB5366', 'Розовый'),
  ('#299178', 'Бирюзовый'),
  ('#B77925', 'Коричневый'),
  ('#087E8B', 'Морской'),
  ('#6B7280', 'Серый'),
  ('#D1495B', 'Красный'),
  ('#2A9D8F', 'Зелёный'),
  ('#E9C46A', 'Золотой'),
  ('#FFFFFF', 'Белый'),
  ('#00B0F0', 'Голубой'),
  ('#00B050', 'Ярко-зелёный'),
  ('#FFC000', 'Жёлтый'),
  ('#FF0000', 'Алый'),
  ('#7030A0', 'Лиловый'),
];

const _highlightColors = <(String, String)>[
  ('#FFFF00', 'Жёлтый'),
  ('#00FF00', 'Зелёный'),
  ('#00FFFF', 'Бирюзовый'),
  ('#FF00FF', 'Розовый'),
  ('#0000FF', 'Синий'),
  ('#FF0000', 'Красный'),
  ('#000080', 'Тёмно-синий'),
  ('#008080', 'Морской'),
  ('#008000', 'Тёмно-зелёный'),
  ('#800080', 'Лиловый'),
  ('#800000', 'Бордовый'),
  ('#808000', 'Оливковый'),
  ('#808080', 'Серый'),
  ('#C0C0C0', 'Серебристый'),
  ('#FFFFFF', 'Белый'),
  ('#000000', 'Чёрный'),
];

class NoteEditor extends StatefulWidget {
  const NoteEditor({
    super.key,
    required this.api,
    required this.projects,
    required this.tasks,
    this.note,
    this.initialTaskId,
    required this.onTasksChanged,
  });
  final ApiClient api;
  final List<Project> projects;
  final List<Task> tasks;
  final Note? note;
  final int? initialTaskId;
  final VoidCallback onTasksChanged;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _EditableBlock {
  _EditableBlock(NoteBlock block)
    : type = block.type,
      alignment = block.alignment,
      lineSpacing = block.lineSpacing,
      spaceBefore = block.spaceBefore,
      spaceAfter = block.spaceAfter,
      indentLeft = block.indentLeft,
      indentRight = block.indentRight,
      firstLineIndent = block.firstLineIndent,
      bullet = block.bullet,
      numbered = block.numbered,
      controller = NoteTextController(block.spans);
  String type;
  String alignment;
  final NoteTextController controller;
  double lineSpacing = 1.0, spaceBefore = 0, spaceAfter = 0;
  double indentLeft = 0, indentRight = 0, firstLineIndent = 0;
  bool bullet = false, numbered = false;
  NoteBlock get value => NoteBlock(
    type: type,
    alignment: alignment,
    spans: controller.spans,
    lineSpacing: lineSpacing,
    spaceBefore: spaceBefore,
    spaceAfter: spaceAfter,
    indentLeft: indentLeft,
    indentRight: indentRight,
    firstLineIndent: firstLineIndent,
    bullet: bullet,
    numbered: numbered,
  );
  void dispose() => controller.dispose();
}

class _NoteEditorState extends State<NoteEditor> {
  final _title = TextEditingController();
  final _blocks = <_EditableBlock>[];
  Note? _note;
  int _active = 0;
  bool _busy = false;
  bool _dirty = false;
  String? _error;
  final Map<int, String> _createdTaskTitles = {};

  @override
  void initState() {
    super.initState();
    _note = widget.note;
    _title.text = widget.note?.title ?? '';
    for (final block in widget.note?.content ?? const <NoteBlock>[]) {
      _append(block);
    }
    if (_blocks.isEmpty) _append(const NoteBlock());
  }

  void _append(NoteBlock block) {
    final item = _EditableBlock(block)
      ..lineSpacing = block.lineSpacing
      ..spaceBefore = block.spaceBefore
      ..spaceAfter = block.spaceAfter
      ..indentLeft = block.indentLeft
      ..indentRight = block.indentRight
      ..firstLineIndent = block.firstLineIndent
      ..bullet = block.bullet
      ..numbered = block.numbered;
    _blocks.add(item);
  }

  @override
  void dispose() {
    _title.dispose();
    for (final block in _blocks) {
      block.dispose();
    }
    super.dispose();
  }

  Future<T?> _run<T>(Future<T> Function() action) async {
    if (_busy) return null;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      return await action();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Note?> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Введите название заметки');
      return null;
    }
    if (title.length > 200) {
      setState(() => _error = 'Название не длиннее 200 символов');
      return null;
    }
    final content = _blocks.map((block) => block.value).toList();
    if (content.length > 500 ||
        content.any(
          (block) =>
              block.spans.length > 100 ||
              block.spans.any((span) => span.text.length > 10000),
        ) ||
        content.fold<int>(
              0,
              (sum, block) =>
                  sum +
                  block.spans.fold<int>(
                    0,
                    (length, span) => length + span.text.length,
                  ),
            ) >
            100000) {
      setState(() => _error = 'Заметка слишком длинная для сохранения');
      return null;
    }
    return _run(() async {
      var saved = _note == null
          ? await widget.api.createNote(title, content)
          : await widget.api.updateNote(_note!.id, title, content);
      if (widget.initialTaskId != null &&
          !saved.taskIds.contains(widget.initialTaskId)) {
        saved = await widget.api.linkNoteTask(saved.id, widget.initialTaskId!);
      }
      if (mounted)
        setState(() {
          _note = saved;
          _dirty = false;
        });
      return saved;
    });
  }

  Future<Note?> _ensureSaved() async {
    if (_note != null && !_dirty) return _note;
    return _save();
  }

  void _format(NoteSpan Function(NoteSpan) update) {
    setState(() {
      _blocks[_active].controller.format(update);
      _dirty = true;
    });
  }

  Future<void> _attach() async {
    final note = await _ensureSaved();
    if (note == null || !mounted) return;
    try {
      final file = await NoteFileDialog.pick();
      if (file == null || !mounted) return;
      final extension = file.name.split('.').last.toLowerCase();
      final mediaType = switch (extension) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'gif' => 'image/gif',
        'webp' => 'image/webp',
        'mp3' => 'audio/mpeg',
        'wav' => 'audio/wav',
        'ogg' => 'audio/ogg',
        'm4a' || 'mp4' => 'audio/mp4',
        'webm' => 'audio/webm',
        _ => null,
      };
      if (mediaType == null) return;
      final limit = mediaType.startsWith('image/')
          ? 10 * 1024 * 1024
          : 25 * 1024 * 1024;
      if (file.bytes.length > limit) {
        setState(() => _error = 'Файл больше разрешённого размера');
        return;
      }
      if (!mounted) return;
      await _run(() async {
        await widget.api.uploadNoteAttachment(
          note.id,
          file.name,
          mediaType,
          file.bytes,
        );
        final updated = await widget.api.getNote(note.id);
        if (mounted) setState(() => _note = updated);
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _removeAttachment(NoteAttachment item) async {
    final note = _note;
    if (note == null) return;
    await _run(() async {
      await widget.api.deleteNoteAttachment(note.id, item.id);
      final updated = await widget.api.getNote(note.id);
      if (mounted) setState(() => _note = updated);
    });
  }

  Future<void> _download(NoteAttachment item) async {
    final note = _note;
    if (note == null) return;
    try {
      await _run(() async {
        final bytes = await widget.api.downloadNoteAttachment(note.id, item.id);
        await NoteFileDialog.save(item.filename, Uint8List.fromList(bytes));
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _linkTask() async {
    final note = await _ensureSaved();
    if (note == null || !mounted) return;
    final available = widget.tasks
        .where((task) => !note.taskIds.contains(task.id))
        .toList();
    if (available.isEmpty) {
      setState(() => _error = 'Нет задач для привязки');
      return;
    }
    final id = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Связать с задачей'),
        children: [
          for (final task in available)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, task.id),
              child: Text(
                task.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
    if (id == null || !mounted) return;
    await _run(() async {
      final updated = await widget.api.linkNoteTask(note.id, id);
      if (mounted) setState(() => _note = updated);
    });
  }

  Future<void> _createTask() async {
    final note = await _ensureSaved();
    if (note == null || !mounted) return;
    final options = await showDialog<NoteTaskOptions>(
      context: context,
      builder: (context) => NoteTaskDialog(projects: widget.projects),
    );
    if (options == null || !mounted) return;
    await _run(() async {
      final task = await widget.api.createTaskFromNote(
        note.id,
        projectId: options.projectId,
        status: options.status,
        priority: options.priority,
        startDate: options.startDate,
        deadline: options.deadline,
      );
      final updated = await widget.api.getNote(note.id);
      if (mounted) {
        setState(() {
          _note = updated;
          _createdTaskTitles[task.id] = task.title;
        });
      }
      widget.onTasksChanged();
    });
  }

  Future<void> _close() async {
    if (_dirty) {
      final answer = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Сохранить изменения?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'cancel'),
              child: const Text('Остаться'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'discard'),
              child: const Text('Не сохранять'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'save'),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      );
      if (answer == 'save') {
        if (await _save() == null || !mounted) return;
      } else if (answer != 'discard') {
        return;
      } else {
        setState(() => _dirty = false);
      }
    }
    if (mounted) Navigator.pop(context, true);
  }

  Widget _toolbar() {
    final block = _blocks[_active];
    final style = block.controller.currentStyle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownButton<String>(
              isExpanded: androidUI,
              value: switch (style.fontFamily) {
                'sans' => 'segoe',
                'serif' => 'times',
                'mono' => 'consolas',
                _ => style.fontFamily,
              },
              items: [
                for (final font in _fonts)
                  DropdownMenuItem(
                    value: font.$1,
                    child: Text(
                      font.$2,
                      maxLines: androidUI ? 1 : null,
                      overflow: androidUI ? TextOverflow.ellipsis : null,
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) _format((s) => s.copyWith(fontFamily: v));
              },
            ),
            DropdownButton<int>(
              value:
                  [
                    8,
                    9,
                    10,
                    11,
                    12,
                    14,
                    16,
                    18,
                    20,
                    22,
                    24,
                    26,
                    28,
                    36,
                    48,
                    72,
                  ].contains(style.fontSize)
                  ? style.fontSize
                  : 14,
              items: [
                for (final n in [
                  8,
                  9,
                  10,
                  11,
                  12,
                  14,
                  16,
                  18,
                  20,
                  22,
                  24,
                  26,
                  28,
                  36,
                  48,
                  72,
                ])
                  DropdownMenuItem(value: n, child: Text('$n')),
              ],
              onChanged: (v) {
                if (v != null) _format((s) => s.copyWith(fontSize: v));
              },
            ),
            IconButton(
              tooltip: 'Увеличить размер',
              onPressed: () => _format(
                (s) => s.copyWith(fontSize: (s.fontSize + 2).clamp(8, 72)),
              ),
              icon: const Icon(Icons.add),
            ),
            IconButton(
              tooltip: 'Уменьшить размер',
              onPressed: () => _format(
                (s) => s.copyWith(fontSize: (s.fontSize - 2).clamp(8, 72)),
              ),
              icon: const Icon(Icons.remove),
            ),
            IconButton(
              tooltip: 'Регистр',
              onPressed: () => _format((s) => s.copyWith(allCaps: !s.allCaps)),
              icon: const Icon(Icons.text_fields),
            ),
            IconButton(
              tooltip: 'Очистить форматирование',
              onPressed: () => _format((s) => NoteSpan(text: s.text)),
              icon: const Icon(Icons.format_clear),
            ),
            IconButton(
              tooltip: 'Жирный',
              isSelected: style.bold,
              onPressed: () => _format((s) => s.copyWith(bold: !s.bold)),
              icon: const Icon(Icons.format_bold),
            ),
            IconButton(
              tooltip: 'Курсив',
              isSelected: style.italic,
              onPressed: () => _format((s) => s.copyWith(italic: !s.italic)),
              icon: const Icon(Icons.format_italic),
            ),
            IconButton(
              tooltip: 'Подчёркнутый',
              isSelected: style.underline,
              onPressed: () =>
                  _format((s) => s.copyWith(underline: !s.underline)),
              icon: const Icon(Icons.format_underlined),
            ),
            IconButton(
              tooltip: 'Зачёркнутый',
              isSelected: style.strike,
              onPressed: () => _format((s) => s.copyWith(strike: !s.strike)),
              icon: const Icon(Icons.strikethrough_s),
            ),
            IconButton(
              tooltip: 'Надстрочный',
              isSelected: style.superscript,
              onPressed: () => _format(
                (s) =>
                    s.copyWith(superscript: !s.superscript, subscript: false),
              ),
              icon: const Icon(Icons.superscript),
            ),
            IconButton(
              tooltip: 'Подстрочный',
              isSelected: style.subscript,
              onPressed: () => _format(
                (s) => s.copyWith(subscript: !s.subscript, superscript: false),
              ),
              icon: const Icon(Icons.subscript),
            ),
            PopupMenuButton<String>(
              tooltip: 'Цвет шрифта',
              icon: const Icon(Icons.format_color_text),
              itemBuilder: (menuContext) => [
                const PopupMenuItem(value: '', child: Text('Авто')),
                PopupMenuItem(
                  enabled: false,
                  padding: const EdgeInsets.all(8),
                  child: _colorGrid(menuContext, _fontColors),
                ),
              ],
              onSelected: (value) => _format(
                (span) => value.isEmpty
                    ? span.copyWith(clearColor: true)
                    : span.copyWith(color: value),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Цвет выделения',
              icon: const Icon(Icons.highlight),
              itemBuilder: (menuContext) => [
                const PopupMenuItem(value: '', child: Text('Нет цвета')),
                PopupMenuItem(
                  enabled: false,
                  padding: const EdgeInsets.all(8),
                  child: _colorGrid(menuContext, _highlightColors),
                ),
              ],
              onSelected: (value) => _format(
                (span) => value.isEmpty
                    ? span.copyWith(clearHighlight: true)
                    : span.copyWith(highlight: value),
              ),
            ),
            IconButton(
              tooltip: 'Маркированный список',
              isSelected: block.bullet,
              onPressed: () => setState(() {
                block.bullet = !block.bullet;
                block.numbered = false;
                _dirty = true;
              }),
              icon: const Icon(Icons.format_list_bulleted),
            ),
            IconButton(
              tooltip: 'Нумерованный список',
              isSelected: block.numbered,
              onPressed: () => setState(() {
                block.numbered = !block.numbered;
                block.bullet = false;
                _dirty = true;
              }),
              icon: const Icon(Icons.format_list_numbered),
            ),
            IconButton(
              tooltip: 'По левому краю',
              isSelected: block.alignment == 'left',
              onPressed: () => _setParagraph(block, alignment: 'left'),
              icon: const Icon(Icons.format_align_left),
            ),
            IconButton(
              tooltip: 'По центру',
              isSelected: block.alignment == 'center',
              onPressed: () => _setParagraph(block, alignment: 'center'),
              icon: const Icon(Icons.format_align_center),
            ),
            IconButton(
              tooltip: 'По правому краю',
              isSelected: block.alignment == 'right',
              onPressed: () => _setParagraph(block, alignment: 'right'),
              icon: const Icon(Icons.format_align_right),
            ),
            IconButton(
              tooltip: 'По ширине',
              isSelected: block.alignment == 'justify',
              onPressed: () => _setParagraph(block, alignment: 'justify'),
              icon: const Icon(Icons.format_align_justify),
            ),
            PopupMenuButton<double>(
              tooltip: 'Межстрочный интервал',
              icon: const Icon(Icons.format_line_spacing),
              itemBuilder: (_) => [
                for (final n in [1.0, 1.15, 1.5, 2.0, 2.5, 3.0])
                  PopupMenuItem(
                    value: n,
                    child: Text('${n.toStringAsFixed(n == 1 ? 1 : 2)}'),
                  ),
              ],
              onSelected: (v) => _setParagraph(block, lineSpacing: v),
            ),
            PopupMenuButton<String>(
              tooltip: 'Интервалы до и после абзаца',
              icon: const Icon(Icons.height),
              itemBuilder: (_) => const [
                PopupMenuItem(value: '0', child: Text('Без интервала')),
                PopupMenuItem(
                  value: '8',
                  child: Text('Добавить интервал после'),
                ),
                PopupMenuItem(
                  value: '16',
                  child: Text('Большой интервал после'),
                ),
              ],
              onSelected: (v) =>
                  _setParagraph(block, spaceAfter: double.parse(v)),
            ),
            PopupMenuButton<String>(
              tooltip: 'Отступы и списки',
              icon: const Icon(Icons.format_indent_increase),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'left+',
                  child: Text('Увеличить отступ слева'),
                ),
                PopupMenuItem(
                  value: 'left-',
                  child: Text('Уменьшить отступ слева'),
                ),
                PopupMenuItem(value: 'first', child: Text('Красная строка')),
                PopupMenuItem(value: 'none', child: Text('Сбросить отступы')),
              ],
              onSelected: (v) => setState(() {
                if (v == 'left+')
                  block.indentLeft = (block.indentLeft + 24).clamp(0, 120);
                if (v == 'left-')
                  block.indentLeft = (block.indentLeft - 24).clamp(0, 120);
                if (v == 'first') block.firstLineIndent = 24;
                if (v == 'none') {
                  block.indentLeft = 0;
                  block.indentRight = 0;
                  block.firstLineIndent = 0;
                }
                _dirty = true;
              }),
            ),
          ],
        ),
      ],
    );
  }

  void _setParagraph(
    _EditableBlock block, {
    String? alignment,
    double? lineSpacing,
    double? spaceAfter,
  }) {
    setState(() {
      if (alignment != null) block.alignment = alignment;
      if (lineSpacing != null) block.lineSpacing = lineSpacing;
      if (spaceAfter != null) block.spaceAfter = spaceAfter;
      _dirty = true;
    });
  }

  Widget _colorGrid(BuildContext menuContext, List<(String, String)> colors) {
    return SizedBox(
      width: 300,
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final (hex, name) in colors)
            SizedBox(
              width: 71,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => Navigator.pop(menuContext, hex),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Column(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: Color(
                            int.parse(hex.substring(1), radix: 16) | 0xFF000000,
                          ),
                          border: Border.all(color: const Color(0xFF8A96A9)),
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _blockEditor(int index) {
    final block = _blocks[index];
    return Padding(
      key: ObjectKey(block),
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PopupMenuButton<String>(
            tooltip: 'Тип блока',
            icon: Icon(switch (block.type) {
              'heading' => Icons.title,
              'bullet' => Icons.format_list_bulleted,
              'numbered' => Icons.format_list_numbered,
              _ => Icons.notes,
            }, color: Theme.of(context).colorScheme.onSurfaceVariant),
            onSelected: (value) => setState(() {
              block.type = value;
              _active = index;
              _dirty = true;
            }),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'paragraph', child: Text('Абзац')),
              PopupMenuItem(value: 'heading', child: Text('Заголовок')),
              PopupMenuItem(value: 'bullet', child: Text('Маркер')),
              PopupMenuItem(value: 'numbered', child: Text('Нумерация')),
            ],
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                block.indentLeft + block.firstLineIndent,
                block.spaceBefore,
                block.indentRight,
                block.spaceAfter,
              ),
              child: TextField(
                controller: block.controller,
                keyboardType: TextInputType.multiline,
                maxLines: null,
                onTap: () => setState(() => _active = index),
                onChanged: (_) => setState(() {
                  _active = index;
                  _dirty = true;
                }),
                textAlign: switch (block.alignment) {
                  'justify' => TextAlign.justify,
                  'center' => TextAlign.center,
                  'right' => TextAlign.right,
                  _ => TextAlign.left,
                },
                style: TextStyle(
                  color: const Color(0xFF192B45),
                  fontSize: block.type == 'heading' ? 20 : 14,
                  height: block.lineSpacing,
                  letterSpacing: 0,
                ),
                decoration: InputDecoration(
                  hintText: index == 0 ? 'Текст абзаца:' : 'Следующий абзац:',
                  prefixText: block.bullet
                      ? '•  '
                      : block.numbered
                      ? '${index + 1}.  '
                      : null,
                  filled: true,
                  fillColor: index == _active
                      ? const Color(0xFFF7F9FF)
                      : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFFD7E0EA)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFFD7E0EA)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(
                      color: Color(0xFF395D00),
                      width: 3,
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Удалить блок',
            onPressed: _blocks.length == 1
                ? null
                : () => setState(() {
                    final removed = _blocks.removeAt(index);
                    removed.dispose();
                    _active = _active.clamp(0, _blocks.length - 1);
                    _dirty = true;
                  }),
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _attachments() {
    final attachments = _note?.attachments ?? const <NoteAttachment>[];
    if (attachments.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 36),
        Text('Вложения', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final item in attachments)
              Card(
                child: SizedBox(
                  width: 230,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (item.mediaType.startsWith('image/'))
                        FutureBuilder<List<int>>(
                          future: widget.api.downloadNoteAttachment(
                            _note!.id,
                            item.id,
                          ),
                          builder: (_, snapshot) => snapshot.hasData
                              ? Image.memory(
                                  Uint8List.fromList(snapshot.data!),
                                  height: 110,
                                  width: 210,
                                  fit: BoxFit.cover,
                                )
                              : const SizedBox(
                                  height: 110,
                                  child: Center(
                                    child: Icon(Icons.image_outlined),
                                  ),
                                ),
                        )
                      else
                        const Padding(
                          padding: EdgeInsets.all(18),
                          child: Icon(
                            Icons.audiotrack_rounded,
                            color: _accent,
                            size: 38,
                          ),
                        ),
                      ListTile(
                        dense: true,
                        title: Text(
                          item.filename,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${(item.size / 1024).toStringAsFixed(1)} КБ',
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          IconButton(
                            tooltip: 'Скачать вложение',
                            onPressed: _busy ? null : () => _download(item),
                            icon: const Icon(Icons.download_outlined),
                          ),
                          IconButton(
                            tooltip: 'Удалить вложение',
                            onPressed: _busy
                                ? null
                                : () => _removeAttachment(item),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.light,
    child: PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _close();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_note == null ? 'Новая заметка' : 'Редактор заметки'),
          leading: IconButton(
            onPressed: _busy ? null : _close,
            icon: const Icon(Icons.arrow_back),
          ),
          actions: [
            if (androidUI)
              IconButton(
                tooltip: 'Сохранить',
                onPressed: _busy ? null : () => _save(),
                icon: const Icon(Icons.save_outlined),
              )
            else
              TextButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        await _save();
                      },
                icon: const Icon(Icons.save_outlined),
                label: const Text('Сохранить'),
              ),
            const SizedBox(width: 16),
          ],
        ),
        body: Column(
          children: [
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            if (_error != null)
              MaterialBanner(
                content: Text(
                  _error!,
                  style: const TextStyle(color: Colors.red),
                ),
                actions: [
                  TextButton(
                    onPressed: () => setState(() => _error = null),
                    child: const Text('Закрыть'),
                  ),
                ],
              ),
            Expanded(
              child: ListView(
                padding: androidUI
                    ? const EdgeInsets.fromLTRB(12, 6, 12, 24)
                    : const EdgeInsets.fromLTRB(24, 16, 24, 40),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 850),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _title,
                            onChanged: (_) => setState(() => _dirty = true),
                            maxLength: 200,
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF192B45),
                            ),
                            decoration: const InputDecoration(
                              hintText: 'Название заметки',
                              filled: true,
                              enabledBorder: OutlineInputBorder(
                                borderSide: BorderSide(color: Color(0xFF89998D)),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderSide: BorderSide(color: Color(0xFF395D00), width: 3),
                              ),
                              hintStyle: TextStyle(color: Color(0xFF475149)),
                              fillColor: Colors.white,
                            ),
                          ),
                          if (!androidUI)
                            Text(
                              'Выделите текст для форматирования. Без выделения формат применяется к следующему вводу.',
                              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          const SizedBox(height: 10),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              child: androidUI
                                  ? ExpansionTile(
                                      title: const Text('Форматирование'),
                                      tilePadding: EdgeInsets.zero,
                                      children: [_toolbar()],
                                    )
                                  : _toolbar(),
                            ),
                          ),
                          const SizedBox(height: 18),
                          for (var index = 0; index < _blocks.length; index++)
                            _blockEditor(index),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => setState(() {
                                _append(const NoteBlock());
                                _active = _blocks.length - 1;
                                _dirty = true;
                              }),
                              icon: const Icon(Icons.add),
                              label: const Text('Добавить блок'),
                            ),
                          ),
                          const SizedBox(height: 24),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _busy ? null : _attach,
                                icon: const Icon(Icons.attach_file),
                                label: const Text('Прикрепить фото или аудио'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _busy ? null : _linkTask,
                                icon: const Icon(Icons.link),
                                label: const Text('Связать с задачей'),
                              ),
                              FilledButton.icon(
                                onPressed: _busy ? null : _createTask,
                                icon: const Icon(Icons.add_task),
                                label: const Text('Сделать задачей'),
                              ),
                            ],
                          ),
                          if ((_note?.taskIds ?? const <int>[]).isNotEmpty) ...[
                            const SizedBox(height: 18),
                            Text(
                              'Связанные задачи',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final id in _note!.taskIds)
                                  InputChip(
                                    label: Text(
                                      widget.tasks
                                              .where((task) => task.id == id)
                                              .map((task) => task.title)
                                              .firstOrNull ??
                                          _createdTaskTitles[id] ??
                                          'Задача #$id',
                                    ),
                                    onDeleted: _busy
                                        ? null
                                        : () async {
                                            final note = _note!;
                                            await _run(() async {
                                              final updated = await widget.api
                                                  .unlinkNoteTask(note.id, id);
                                              if (mounted)
                                                setState(() => _note = updated);
                                            });
                                          },
                                  ),
                              ],
                            ),
                          ],
                          _attachments(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
