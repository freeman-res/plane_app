import 'dart:convert';
import 'dart:io';
import 'dart:ui';

/// Coordinates are relative to the canvas centre, independent of graph size.
class GraphPositions {
  GraphPositions(this.directory);

  factory GraphPositions.local() {
    final env = Platform.environment;
    final home =
        env['LOCALAPPDATA'] ?? env['HOME'] ?? Directory.systemTemp.path;
    return GraphPositions(Directory('$home/WorkNotes'));
  }

  final Directory directory;
  final _layouts = <bool, Map<String, Offset>>{};

  File _file(bool hierarchy) => File(
    '${directory.path}/${hierarchy ? 'hierarchy' : 'graph'}-positions.json',
  );

  Map<String, Offset> load(bool hierarchy) =>
      _layouts.putIfAbsent(hierarchy, () {
        final file = _file(hierarchy);
        try {
          if (!file.existsSync()) return {};
          final json = jsonDecode(file.readAsStringSync());
          if (json is! Map<String, dynamic>) return {};
          final points = <String, Offset>{};
          for (final entry in json.entries) {
            if (entry.value case [num x, num y]) {
              if (x.isFinite && y.isFinite) {
                points[entry.key] = Offset(x.toDouble(), y.toDouble());
              }
            }
          }
          return points;
        } on FormatException {
          return {};
        } on FileSystemException {
          return {};
        }
      });

  void save(bool hierarchy, Map<String, Offset> positions) {
    _layouts[hierarchy] = positions;
    directory.createSync(recursive: true);
    final file = _file(hierarchy);
    final temp = File('${file.path}.$pid.tmp');
    temp.writeAsStringSync(
      jsonEncode({
        for (final entry in positions.entries)
          entry.key: [entry.value.dx, entry.value.dy],
      }),
    );
    temp.renameSync(file.path);
  }
}
