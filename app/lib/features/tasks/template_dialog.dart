import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import 'task_templates.dart';

class TemplateDialog extends StatefulWidget {
  const TemplateDialog({super.key, required this.api});
  final ApiClient api;

  @override
  State<TemplateDialog> createState() => _TemplateDialogState();
}

class _TemplateDialogState extends State<TemplateDialog> {
  List<TaskTemplate> _custom = [];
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
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() => _run(() async {
    _custom = await widget.api.getTemplates();
  });

  Future<void> _edit([TaskTemplate? item]) async {
    final draft = await showDialog<TaskTemplate>(
      context: context,
      builder: (_) => _TemplateEditor(item),
    );
    if (!mounted || draft == null) return;
    await _run(() async {
      final saved = await widget.api.saveTemplate(draft);
      _custom = [..._custom.where((t) => t.id != saved.id), saved];
    });
  }

  Future<void> _delete(TaskTemplate item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить набор?'),
        content: Text(
          'Уже созданные задачи из набора «${item.name}» сохранятся.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _run(() async {
      await widget.api.deleteTemplate(item.id!);
      _custom.removeWhere((t) => t.id == item.id);
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Наборы задач'),
    content: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) ...[
            Text(_error!),
            TextButton(onPressed: _load, child: const Text('Загрузить заново')),
          ],
          for (final item in [..._custom, ...taskTemplates])
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item.name),
              subtitle: Text(
                '${item.id == null ? "Готовый" : "Мой набор"} · задач ${item.titles.length}',
              ),
              onTap: _busy ? null : () => Navigator.pop(context, item),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Создать задачи по шаблону',
                    onPressed: _busy
                        ? null
                        : () => Navigator.pop(context, item),
                    icon: const Icon(Icons.play_arrow_rounded),
                  ),
                  PopupMenuButton<String>(
                    enabled: !_busy,
                    tooltip: 'Действия с набором',
                    onSelected: (action) =>
                        action == 'delete' ? _delete(item) : _edit(item),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'edit',
                        child: Text(
                          item.id == null ? 'Изменить копию' : 'Редактировать',
                        ),
                      ),
                      if (item.id != null)
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Удалить'),
                        ),
                    ],
                  ),
                ],
              ),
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
        onPressed: _busy ? null : () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('Новый набор'),
      ),
    ],
  );
}

class _TemplateEditor extends StatefulWidget {
  const _TemplateEditor(this.item);
  final TaskTemplate? item;

  @override
  State<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<_TemplateEditor> {
  final _form = GlobalKey<FormState>();
  late String _name = widget.item?.name ?? '';
  late String _lines = widget.item?.titles.join('\n') ?? '';
  List<String> get _titles => _lines
      .split('\n')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(
      widget.item?.id == null ? 'Новый набор' : 'Редактировать набор',
    ),
    content: SizedBox(
      width: 440,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: _name,
              maxLength: 200,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Название набора'),
              onChanged: (value) => _name = value,
              validator: (_) =>
                  _name.trim().isEmpty ? 'Введите название' : null,
            ),
            TextFormField(
              initialValue: _lines,
              minLines: 4,
              maxLines: 10,
              decoration: const InputDecoration(
                labelText: 'Задачи',
                helperText: 'Каждая задача с новой строки, до 50 задач',
              ),
              onChanged: (value) => _lines = value,
              validator: (_) {
                if (_titles.isEmpty || _titles.length > 50)
                  return 'Укажите от 1 до 50 задач';
                if (_titles.any((s) => s.length > 200))
                  return 'Не более 200 символов в строке';
                return null;
              },
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(
              context,
              TaskTemplate(
                id: widget.item?.id,
                name: _name.trim(),
                titles: _titles,
              ),
            );
          }
        },
        child: const Text('Сохранить'),
      ),
    ],
  );
}
