class CalendarImportItem {
  const CalendarImportItem({
    required this.uid,
    required this.title,
    required this.firstDate,
    required this.lastDate,
    required this.startTime,
    this.endTime,
    required this.repeatUnit,
    required this.repeatInterval,
    required this.issue,
    required this.duplicate,
    required this.tags,
  });

  final String uid;
  final String title;
  final String? firstDate;
  final String? lastDate;
  final String? startTime;
  final String? endTime;

  bool get canSchedule =>
      startTime != null &&
      endTime != null &&
      firstDate == lastDate &&
      tags.isEmpty;
  String get preferredKind =>
      !canSchedule ||
          (repeatUnit == null &&
              uid.startsWith('task-') &&
              uid.endsWith('@worknotes.local'))
      ? 'tasks'
      : 'schedule';
  final String? repeatUnit;
  final int repeatInterval;
  final String? issue;
  final bool duplicate;
  final List<String> tags;

  bool get canImport => issue == null && !duplicate;

  factory CalendarImportItem.fromJson(Map<String, dynamic> json) =>
      CalendarImportItem(
        uid: json['uid'] as String,
        title: json['title'] as String,
        firstDate: json['first_date'] as String?,
        lastDate: json['last_date'] as String?,
        startTime: json['start_time'] as String?,
        endTime: json['end_time'] as String?,
        repeatUnit: json['repeat_unit'] as String?,
        repeatInterval: json['repeat_interval'] as int? ?? 1,
        issue: json['issue'] as String?,
        duplicate: json['duplicate'] as bool? ?? false,
        tags: (json['tags'] as List<dynamic>? ?? const []).cast<String>(),
      );
}
