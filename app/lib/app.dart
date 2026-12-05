import 'package:material_ui/material_ui.dart';

import 'features/tasks/tasks_page.dart';
import 'ui/app_theme.dart';

class WorkNotesApp extends StatelessWidget {
  const WorkNotesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WorkNotes',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      themeAnimationDuration: AppMotion.switchView,
      themeAnimationCurve: AppMotion.curve,
      home: const TasksPage(),
    );
  }
}
