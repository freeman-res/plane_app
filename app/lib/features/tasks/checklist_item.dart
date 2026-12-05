class ChecklistItem {
  const ChecklistItem({
    required this.id,
    required this.taskId,
    required this.text,
    required this.isDone,
    required this.position,
  });

  final int id;
  final int taskId;
  final String text;
  final bool isDone;
  final int position;

  factory ChecklistItem.fromJson(Map<String, dynamic> json) => ChecklistItem(
    id: json['id'] as int,
    taskId: json['task_id'] as int,
    text: json['text'] as String,
    isDone: json['is_done'] as bool,
    position: json['position'] as int,
  );
}
