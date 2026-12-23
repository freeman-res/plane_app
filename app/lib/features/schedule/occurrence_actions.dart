import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import 'schedule_dialog.dart';
import 'schedule_entry.dart';

enum _Choice { edit, series, reset, skip }

Future<void> showOccurrenceActions(
  BuildContext context,
  ScheduleOccurrence event,
  ApiClient api,
  Future<void> Function(Future<void> Function()) perform, {
  VoidCallback? editSeries,
}) async {
  final choice = await showDialog<_Choice>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(event.title),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, _Choice.edit),
          child: Text('Изменить только это занятие · ${event.date}'),
        ),
        if (editSeries != null)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, _Choice.series),
            child: const Text('Изменить всю серию'),
          ),
        if (event.originalDate != null)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, _Choice.reset),
            child: Text('Вернуть по расписанию · ${event.originalDate}'),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, _Choice.skip),
          child: const Text('Отменить это занятие'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
      ],
    ),
  );
  if (!context.mounted || choice == null) return;
  switch (choice) {
    case _Choice.series:
      editSeries!();
    case _Choice.reset:
      await perform(() => api.editOccurrence(event, null));
    case _Choice.skip:
      await perform(() async {
        await api.skipScheduleDate(
          event.scheduleId,
          event.originalDate ?? event.date,
        );
      });
    case _Choice.edit:
      final draft = await showDialog<ScheduleDraft>(
        context: context,
        builder: (_) => ScheduleDialog(
          projects: const [],
          singleOccurrence: true,
          entry: ScheduleEntry(
            id: event.scheduleId,
            title: event.title,
            description: event.description,
            firstDate: event.date,
            startTime: event.startTime,
            endTime: event.endTime,
            projectId: event.projectId,
            repeatEveryWeeks: 0,
          ),
        ),
      );
      if (draft != null && context.mounted) {
        await perform(() => api.editOccurrence(event, draft));
      }
  }
}
