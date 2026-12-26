import 'package:material_ui/material_ui.dart';

import 'task.dart';

/// Iterative traversal keeps very deep branches out of the widget call stack.
Iterable<(Task, int)> subtaskRows(
  int root,
  Map<int, List<Task>> children,
) sync* {
  final seen = {root};
  final stack = [
    for (final child in (children[root] ?? const <Task>[]).reversed) (child, 0),
  ];
  while (stack.isNotEmpty) {
    final (task, depth) = stack.removeLast();
    if (!seen.add(task.id)) continue;
    yield (task, depth);
    for (final child in (children[task.id] ?? const <Task>[]).reversed) {
      stack.add((child, depth + 1));
    }
  }
}

class QuickSubtasks extends StatelessWidget {
  const QuickSubtasks({
    super.key,
    required this.root,
    required this.children,
    required this.onToggle,
    required this.projectNames,
  });

  final Task root;
  final Map<int, List<Task>> children;
  final ValueChanged<Task>? onToggle;
  final Map<int, String> projectNames;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (task, depth) in subtaskRows(root.id, children))
          CheckboxListTile(
            key: ValueKey('subtask-${root.id}-${task.id}'),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.only(left: depth.clamp(0, 3) * 8.0),
            value: task.isDone,
            title: Text(
              task.title,
              style: TextStyle(
                decoration: task.isDone ? TextDecoration.lineThrough : null,
              ),
            ),
            subtitle: task.projectId == root.projectId
                ? null
                : Text(projectNames[task.projectId] ?? 'Без проекта'),
            onChanged: onToggle == null ? null : (_) => onToggle!(task),
          ),
      ],
    ),
  );
}
