import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A desktop shortcut that remains available on every section of the app.
class TaskCreateShortcuts extends StatelessWidget {
  const TaskCreateShortcuts({
    super.key,
    required this.onCreate,
    this.onTemplates,
    this.onProject,
    required this.child,
  });

  final VoidCallback onCreate;
  final VoidCallback? onTemplates;
  final VoidCallback? onProject;
  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      if (onTemplates != null)
        const SingleActivator(
          LogicalKeyboardKey.keyN,
          control: true,
          shift: true,
        ): onTemplates!,
      if (onProject != null)
        const SingleActivator(
          LogicalKeyboardKey.keyP,
          control: true,
          shift: true,
        ): onProject!,
      const SingleActivator(LogicalKeyboardKey.keyN, control: true): onCreate,
    },
    child: Focus(autofocus: true, child: child),
  );
}
