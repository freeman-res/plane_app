class Task {
  const Task({
    required this.id,
    required this.title,
    required this.description,
    required this.status,
    this.projectId,
    this.parentId,
    this.attachmentCount = 0,
    this.deadline,
    this.startDate,
    this.startTime,
    this.endTime,
    this.priority = 'medium',
    this.urgent,
    this.moscow,
    this.urgencyFromServer,
    this.tags = const [],
    this.isOverdue = false,
    this.deletedAt,
    this.completedAt,
    this.seriesId,
  });

  final int id;
  final String title;
  final String description;
  final String status;
  final int? projectId;
  final int? parentId;
  final int attachmentCount;
  final String? deadline;
  final String? startDate;
  final String? startTime;
  final String? endTime;
  final String priority;

  /// null means urgency follows the deadline (today or the next two days).
  final bool? urgent;

  /// Project planning category. null means not yet classified.
  final String? moscow;
  final bool? urgencyFromServer;
  final List<String> tags;
  final bool isOverdue;
  final String? deletedAt;
  final DateTime? completedAt;
  final String? seriesId;

  String? get deadlineClock => endTime?.substring(0, 5);

  DateTime? get timedDeadline {
    final day = DateTime.tryParse(deadline ?? '');
    if (day == null || endTime == null) return null;
    final parts = endTime!.split(':');
    return DateTime(day.year, day.month, day.day, int.parse(parts[0]), int.parse(parts[1]));
  }

  bool get isDone => status == 'done';

  /// Calendar days until the selected deadline; negative values are past due.
  int? daysUntilDeadline({DateTime? today}) {
    final due = DateTime.tryParse(deadline ?? '');
    if (due == null) return null;
    final now = today ?? DateTime.now();
    final dueDay = DateTime.utc(due.year, due.month, due.day);
    final currentDay = DateTime.utc(now.year, now.month, now.day);
    return dueDay.difference(currentDay).inDays;
  }

  bool get isUrgent {
    if (urgencyFromServer != null) return urgencyFromServer!;
    if (urgent != null) return urgent!;
    final due = DateTime.tryParse(deadline ?? '');
    if (due == null) return false;
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day);
    return !due.isAfter(start.add(const Duration(days: 2)));
  }

  String get matrixQuadrant =>
      '${isUrgent ? 'urgent' : 'not_urgent'}_'
      '${priority == 'high' ? 'important' : 'not_important'}';

  factory Task.fromJson(Map<String, dynamic> json) {
    return Task(
      id: json['id'] as int,
      title: json['title'] as String,
      description: json['description'] as String,
      status: json['status'] as String,
      projectId: json['project_id'] as int?,
      parentId: json['parent_id'] as int?,
      attachmentCount: json['attachment_count'] as int? ?? 0,
      deadline: json['deadline'] as String?,
      startDate: json['start_date'] as String?,
      startTime: json['start_time'] as String?,
      endTime: json['end_time'] as String?,
      priority: json['priority'] as String? ?? 'medium',
      urgent: json['urgent'] as bool?,
      moscow: json['moscow'] as String?,
      urgencyFromServer: json['is_urgent'] as bool?,
      tags: (json['tags'] as List<dynamic>? ?? const [])
          .map((tag) => tag as String)
          .toList(),
      isOverdue: json['is_overdue'] as bool? ?? false,
      deletedAt: json['deleted_at'] as String?,
      completedAt: DateTime.tryParse(json['completed_at'] as String? ?? '')?.toLocal(),
      seriesId: json['series_id'] as String?,
    );
  }
}
