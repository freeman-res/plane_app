import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import 'checklist_item.dart';
import 'task.dart';

class TaskChecklistDialog extends StatefulWidget {
  const TaskChecklistDialog({super.key, required this.api, required this.task});

  final ApiClient api;
  final Task task;

  @override
  State<TaskChecklistDialog> createState() => _TaskChecklistDialogState();
}

class _TaskChecklistDialogState extends State<TaskChecklistDialog> {
  final _text = TextEditingController();
  List<ChecklistItem> _items = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    if (mounted) setState(() => _loading = true);
    try {
      final items = await widget.api.getChecklist(widget.task.id);
      if (mounted) setState(() { _items = items; _error = null; });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _change(Future<void> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await action();
      await _reload();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _add() {
    final value = _text.text.trim();
    if (value.isEmpty) return;
    _change(() async {
      await widget.api.addChecklistItem(widget.task.id, value);
      _text.clear();
    });
  }

  Future<void> _edit(ChecklistItem item) async {
    final controller = TextEditingController(text: item.text);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Изменить пункт'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 500,
          decoration: const InputDecoration(labelText: 'Что нужно сделать'),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Сохранить')),
        ],
      ),
    );
    // Let the route's reverse animation release the TextField first.
    Future<void>.delayed(const Duration(milliseconds: 300), controller.dispose);
    if (value != null && value.isNotEmpty) {
      await _change(() async => widget.api.updateChecklistItem(widget.task.id, item.id, text: value));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final completed = _items.where((item) => item.isDone).length;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(child: Text(widget.task.title,
                  maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge)),
                IconButton(tooltip: 'Закрыть', onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded)),
              ]),
              const SizedBox(height: 4),
              Text('Чек-лист · $completed из ${_items.length}',
                style: TextStyle(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 16),
              LinearProgressIndicator(value: _items.isEmpty ? 0 : completed / _items.length,
                minHeight: 5, borderRadius: BorderRadius.circular(5)),
              if (_error != null) Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(children: [
                  Expanded(child: Text(_error!, style: TextStyle(color: scheme.error))),
                  IconButton(tooltip: 'Повторить', onPressed: _reload,
                    icon: const Icon(Icons.refresh_rounded)),
                ]),
              ),
              const SizedBox(height: 12),
              if (_loading) const LinearProgressIndicator(),
              Flexible(child: _loading
                ? const SizedBox(height: 80)
                : _items.isEmpty
                ? Padding(padding: const EdgeInsets.symmetric(vertical: 30),
                    child: Center(child: Text('Добавьте первый шаг',
                      style: TextStyle(color: scheme.onSurfaceVariant))))
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: _items.length,
                    itemBuilder: (context, index) {
                      final item = _items[index];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        minVerticalPadding: 8,
                        leading: Checkbox(value: item.isDone,
                          onChanged: _busy ? null : (value) => _change(() async =>
                            widget.api.updateChecklistItem(widget.task.id, item.id,
                              isDone: value ?? false))),
                        title: Text(item.text,
                          style: TextStyle(decoration: item.isDone
                            ? TextDecoration.lineThrough : null)),
                        onTap: _busy ? null : () => _edit(item),
                        trailing: IconButton(
                          tooltip: 'Удалить пункт',
                          onPressed: _busy ? null : () => _change(() =>
                            widget.api.deleteChecklistItem(widget.task.id, item.id)),
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                      );
                    },
                  )),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: TextField(
                  controller: _text, maxLength: 500,
                  decoration: const InputDecoration(
                    hintText: 'Новый шаг', counterText: ''),
                  onSubmitted: (_) => _add(),
                )),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Добавить пункт',
                  onPressed: _busy ? null : _add,
                  icon: const Icon(Icons.add_rounded),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
