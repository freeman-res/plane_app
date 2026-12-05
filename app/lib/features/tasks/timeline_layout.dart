/// Intervals are expressed as minutes after midnight, with the end exclusive.
class TimelineInterval {
  const TimelineInterval(this.start, this.end);
  final double start;
  final double end;
}

class TimelinePlacement {
  const TimelinePlacement({
    required this.index,
    required this.start,
    required this.end,
    required this.column,
    required this.columns,
  });
  final int index;
  final double start;
  final double end;
  final int column;
  final int columns;
}

double minuteOfDay(String text) {
  final pieces = text.split(':');
  return int.parse(pieces[0]) * 60 +
      int.parse(pieces[1]) +
      (pieces.length > 2 ? double.parse(pieces[2]) / 60 : 0);
}

/// Overlapping events share a row and receive separate, equal-width columns.
List<TimelinePlacement> layoutTimeline(List<TimelineInterval> intervals) {
  final sorted =
      [
        for (var i = 0; i < intervals.length; i++)
          if (intervals[i].start < 0 ||
              intervals[i].end > 1440 ||
              intervals[i].start >= intervals[i].end)
            throw ArgumentError('Event time must be within a single day')
          else
            (i, intervals[i]),
      ]..sort((a, b) {
        final start = a.$2.start.compareTo(b.$2.start);
        return start != 0 ? start : a.$1.compareTo(b.$1);
      });
  final positions = <TimelinePlacement>[];
  for (var index = 0; index < sorted.length;) {
    var groupEnd = sorted[index].$2.end;
    var endIndex = index + 1;
    while (endIndex < sorted.length && sorted[endIndex].$2.start < groupEnd) {
      if (sorted[endIndex].$2.end > groupEnd) {
        groupEnd = sorted[endIndex].$2.end;
      }
      endIndex++;
    }
    final columnEnd = <double>[];
    final local = <(int, TimelineInterval, int)>[];
    for (var i = index; i < endIndex; i++) {
      final (original, event) = sorted[i];
      var column = columnEnd.indexWhere((end) => end <= event.start);
      if (column == -1) {
        column = columnEnd.length;
        columnEnd.add(event.end);
      } else {
        columnEnd[column] = event.end;
      }
      local.add((original, event, column));
    }
    for (final (original, event, column) in local) {
      positions.add(
        TimelinePlacement(
          index: original,
          start: event.start,
          end: event.end,
          column: column,
          columns: columnEnd.length,
        ),
      );
    }
    index = endIndex;
  }
  return positions;
}
