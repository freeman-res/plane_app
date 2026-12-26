import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../notes/note_file_dialog.dart';
import 'task.dart';
import 'task_attachment.dart';

const fileHint =
    'DOC, DOCX, TXT, PNG, PPT, PPTX, PDF, XLS, XLSX, MD · до 20 МБ';

Future<NotePickedFile?> pickTaskFile() async {
  try {
    final file = await NoteFileDialog.pick(task: true);
    if (file == null) return null;
    if (!RegExp(
      r'\.(docx?|txt|png|pptx?|pdf|xlsx?|md)$',
      caseSensitive: false,
    ).hasMatch(file.name)) {
      throw const ApiException('Этот формат не поддерживается.');
    }
    if (file.bytes.isEmpty) throw const ApiException('Файл пуст.');
    if (file.bytes.length > 20 * 1024 * 1024) {
      throw const ApiException('Файл больше 20 МБ.');
    }
    return file;
  } on PlatformException catch (e) {
    throw ApiException(e.message ?? 'Не удалось прочитать файл.');
  } on FormatException catch (e) {
    throw ApiException(e.message);
  }
}

class TaskFilesDialog extends StatefulWidget {
  const TaskFilesDialog({
    super.key,
    required this.api,
    required this.task,
    required this.onChange,
  });
  final ApiClient api;
  final Task task;
  final VoidCallback onChange;

  @override
  State<TaskFilesDialog> createState() => _TaskFilesDialogState();
}

class _TaskFilesDialogState extends State<TaskFilesDialog> {
  List<TaskAttachment>? _files;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() => _run(() async {
    _files = await widget.api.getTaskFiles(widget.task.id);
  });

  Future<void> _add() => _run(() async {
    final picked = await pickTaskFile();
    if (picked == null || !mounted) return;
    final file = await widget.api.uploadTaskFile(
      widget.task.id,
      picked.name,
      picked.bytes,
    );
    _files!.add(file);
    widget.onChange();
  });

  Future<void> _download(TaskAttachment file) => _run(() async {
    final bytes = await widget.api.downloadTaskFile(widget.task.id, file.id);
    if (mounted) await NoteFileDialog.save(file.filename, bytes);
  });

  Future<void> _delete(TaskAttachment file) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить файл навсегда?'),
        content: Text(
          '«${file.filename}» исчезнет из задачи. Исходный файл на устройстве сохранится.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _run(() async {
      await widget.api.deleteTaskFile(widget.task.id, file.id);
      _files!.remove(file);
      widget.onChange();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      scrollable: true,
      title: Text(
        'Файлы · ${widget.task.title}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(fileHint, style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            if (_files == null && !_busy)
              TextButton(onPressed: _load, child: const Text('Повторить')),
            if (_files?.isEmpty == true) const Text('Пока нет вложений'),
            for (final file in _files ?? const <TaskAttachment>[])
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(file.filename),
                        Text(file.sizeLabel, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Сохранить ${file.filename}',
                    icon: const Icon(Icons.download_outlined),
                    onPressed: _busy ? null : () => _download(file),
                  ),
                  IconButton(
                    tooltip: 'Удалить ${file.filename}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _busy ? null : () => _delete(file),
                  ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
        FilledButton.icon(
          onPressed: _busy || _files == null ? null : _add,
          icon: const Icon(Icons.attach_file),
          label: const Text('Прикрепить файл'),
        ),
      ],
    );
  }
}
