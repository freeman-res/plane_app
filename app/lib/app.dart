import 'package:material_ui/material_ui.dart';

import 'features/tasks/tasks_page.dart';
import 'ui/app_theme.dart';

class WorkNotesApp extends StatefulWidget {
  const WorkNotesApp({super.key});

  @override
  State<WorkNotesApp> createState() => _WorkNotesAppState();
}

class _WorkNotesAppState extends State<WorkNotesApp> {
  final mode = ValueNotifier(ThemeMode.system);
  @override
  void dispose() {
    mode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ThemePreference(
      notifier: mode,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: mode,
        builder: (context, value, child) => MaterialApp(
          title: 'WorkNotes',
          debugShowCheckedModeBanner: false,
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: value,
          themeAnimationDuration: AppMotion.switchView,
          themeAnimationCurve: AppMotion.curve,
          home: const TasksPage(),
        ),
      ),
    );
  }
}
