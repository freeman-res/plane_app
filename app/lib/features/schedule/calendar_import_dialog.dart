import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import 'calendar_import_models.dart';

class CalendarImportDialog extends StatefulWidget {
  const CalendarImportDialog({super.key, required this.api});

  final ApiClient api;

  @override
  State<CalendarImportDialog> createState() => _CalendarImportDialogState();
}

class _CalendarImportDialogState extends State<CalendarImportDialog> {
  static const _pickerScript = r'''
Add-Type -AssemblyName System.Windows.Forms
$picker = New-Object System.Windows.Forms.OpenFileDialog
$picker.Filter = 'Календарь (*.ics)|*.ics'
if ($picker.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
  [Console]::Write($picker.FileName)
}
''';

  String? _source;
  String? _filename;
  String? _error;
  List<CalendarImportItem> _items = const [];
  final Map<String, String> _selected = {};
  bool _busy = false;

  Future<void> _chooseFile() async {
    if (!Platform.isWindows) {
      setState(() => _error = 'Выбор файла пока доступен в приложении для Windows.');
      return;
    }
    try {
      final result = await Process.run(
        'powershell.exe',
        ['-NoProfile', '-STA', '-Command', _pickerScript],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      if (result.exitCode != 0) {
        throw const ApiException('Не удалось открыть окно выбора файла.');
      }
      final path = (result.stdout as String).trim();
      if (path.isEmpty || !mounted) return;
      setState(() {
        _busy = true;
        _error = null;
      });
      final file = File(path);
      if (await file.length() > 2000000) {
        throw const ApiException('Файл ICS должен быть меньше 2 МБ.');
      }
      final bytes = await file.readAsBytes();
      final source = utf8.decode(bytes);
      final items = await widget.api.previewCalendarImport(bytes);
      if (!mounted) return;
      setState(() {
        _source = source;
        _filename = path;
        _items = items;
        _selected.clear();
        for (final item in items) {
          if (item.canImport) {
            _selected[item.uid] = item.startTime == null || item.tags.isNotEmpty ||
                    (item.repeatUnit == null &&
                        item.uid.startsWith('task-') &&
                        item.uid.endsWith('@worknotes.local'))
                ? 'tasks' : 'schedule';
          }
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    if (_source == null || _selected.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.importCalendar(_source!, _selected);
      if (mounted) Navigator.pop(context, result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _row(CalendarImportItem item) {
    final chosen = _selected[item.uid];
    final subtitle = item.issue ?? (item.duplicate
        ? 'Уже есть в приложении'
        : '${item.firstDate ?? 'Дата неизвестна'}'
          '${item.lastDate != null && item.lastDate != item.firstDate ? ' — ${item.lastDate}' : ''}'
          '${item.startTime != null ? ', ${item.startTime}' : ''}'
          '${item.repeatUnit != null ? ' · Повтор: ${item.repeatInterval} ${item.repeatUnit}' : ''}');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Checkbox(
          value: chosen != null,
          onChanged: !item.canImport || _busy ? null : (value) => setState(() {
            if (value == true) {
              _selected[item.uid] = item.startTime == null || item.tags.isNotEmpty
                  ? 'tasks' : 'schedule';
            } else {
              _selected.remove(item.uid);
            }
          }),
        ),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            Text(subtitle, style: TextStyle(
              fontSize: 12,
              color: item.issue != null ? Colors.red : const Color(0xFF78879C),
            )),
          ],
        )),
        if (chosen != null && item.startTime != null && item.repeatUnit == null && item.tags.isEmpty)
          DropdownButton<String>(
            value: chosen,
            onChanged: _busy ? null : (value) => setState(() => _selected[item.uid] = value!),
            items: const [
              DropdownMenuItem(value: 'tasks', child: Text('Задача')),
              DropdownMenuItem(value: 'schedule', child: Text('Расписание')),
            ],
          )
        else if (chosen != null)
          Text(chosen == 'tasks' ? 'Задача' : 'Расписание'),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Открыть календарь .ics'),
    content: SizedBox(
      width: 610,
      height: 460,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OutlinedButton.icon(
          onPressed: _busy ? null : _chooseFile,
          icon: const Icon(Icons.folder_open_outlined),
          label: Text(_filename == null ? 'Выбрать файл .ics' : _filename!),
        ),
        const SizedBox(height: 10),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          Padding(padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_error!, style: const TextStyle(color: Colors.red))),
        if (_source != null)
          Padding(padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('Найдено ${_items.length} событий · выбрано ${_selected.length}. '
                'Неизвестные правила отмечены причиной ошибки.')),
        Expanded(child: ListView.builder(
          itemCount: _items.length,
          itemBuilder: (context, index) => _row(_items[index]),
        )),
      ]),
    ),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Отмена')),
      FilledButton(onPressed: _busy || _selected.isEmpty ? null : _import,
        child: const Text('Импортировать выбранное')),
    ],
  );
}
