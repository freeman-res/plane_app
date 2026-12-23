import 'package:material_ui/material_ui.dart';

import 'graph_model.dart';

class GraphLinkDialog extends StatefulWidget {
  const GraphLinkDialog({
    super.key,
    required this.graph,
    required this.from,
    this.to,
  });
  final TaskGraph graph;
  final Vertex from;
  final Vertex? to;
  @override
  State<GraphLinkDialog> createState() => _GraphLinkDialogState();
}

class _GraphLinkDialogState extends State<GraphLinkDialog> {
  late Vertex? target = widget.to;
  String query = '';
  String kind = 'related';
  @override
  Widget build(BuildContext context) {
    final a = widget.from;
    final b = target;
    final choices = widget.graph.nodes.values
        .where(
          (n) =>
              n.key != a.key &&
              (a.task ? n.kind != 'p' : n.task) &&
              ('${n.title} #${n.id}').toLowerCase().contains(query),
        )
        .toList();
    final both = a.task && b?.task == true;
    final labels = {
      'related': 'Связано с',
      'depends': 'Зависит от',
      'blocks': 'Блокирует',
      'child': 'Сделать подзадачей у',
    };
    return AlertDialog(
      title: const Text('Новая связь'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(a.title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            if (b == null) ...[
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Название или #номер',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) =>
                    setState(() => query = v.trim().toLowerCase()),
              ),
              SizedBox(
                height: 230,
                child: choices.isEmpty
                    ? const Center(child: Text('Нет подходящих записей'))
                    : ListView.builder(
                        itemCount: choices.length,
                        itemBuilder: (_, i) {
                          final v = choices[i];
                          return ListTile(
                            title: Text(v.title),
                            subtitle: Text(
                              '${v.label} #${v.id} · ${widget.graph.nodes["p${v.project}"]?.title ?? "Без проекта"}',
                            ),
                            onTap: () => setState(() => target = v),
                          );
                        },
                      ),
              ),
            ] else ...[
              if (both)
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  isExpanded: true,
                  items: [
                    for (final option in labels.entries)
                      DropdownMenuItem(
                        value: option.key,
                        child: Text(option.value),
                      ),
                  ],
                  onChanged: (v) => setState(() => kind = v!),
                )
              else
                const Text('Связать с'),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(b.title),
                subtitle: Text('${b.label} #${b.id}'),
                trailing: IconButton(
                  tooltip: 'Выбрать другую запись',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() {
                    target = null;
                    kind = 'related';
                  }),
                ),
              ),
              if (both)
                Text(switch (kind) {
                  'child' =>
                    'У задачи «${a.title}» сменится родитель. Её подзадачи останутся с ней.',
                  'blocks' =>
                    'Пока «${a.title}» не выполнена, «${b.title}» нельзя начать или завершить.',
                  'depends' =>
                    'Сначала планируется «${b.title}». Менять статусы можно в любом порядке.',
                  _ => 'Обе задачи будут ссылаться друг на друга.',
                }, style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: b == null
              ? null
              : () => Navigator.pop(context, (b, both ? kind : 'note')),
          child: const Text('Связать'),
        ),
      ],
    );
  }
}
