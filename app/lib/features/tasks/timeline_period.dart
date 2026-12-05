import 'calendar_month.dart';

class TimelinePeriod {
  const TimelinePeriod({
    required this.start,
    required this.end,
    required this.days,
  });

  final String start;
  final String end;
  final List<CalendarDay> days;

  factory TimelinePeriod.fromJson(Map<String, dynamic> json) => TimelinePeriod(
    start: json['start'] as String,
    end: json['end'] as String,
    days: (json['days'] as List<dynamic>)
        .map((day) => CalendarDay.fromJson(day as Map<String, dynamic>))
        .toList(),
  );
}
