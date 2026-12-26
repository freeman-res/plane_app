class TaskAttachment {
  const TaskAttachment(this.id, this.filename, this.size);

  factory TaskAttachment.fromJson(Map<String, dynamic> row) => TaskAttachment(
    row['id'] as int,
    row['filename'] as String,
    row['size'] as int,
  );

  final int id;
  final String filename;
  final int size;

  String get sizeLabel => size < 1024
      ? '$size Б'
      : size < 1024 * 1024
      ? '${(size / 1024).toStringAsFixed(1)} КБ'
      : '${(size / 1024 / 1024).toStringAsFixed(1)} МБ';
}
