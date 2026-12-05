import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A desktop shortcut that remains available on every section of the app.
class TaskCreateShortcuts extends StatelessWidget {
  const TaskCreateShortcuts({
    super.key,
    required this.onCreate,
    required this.child,
  });

  final VoidCallback onCreate;
  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyN, control: true): onCreate,
    },
    child: Focus(autofocus: true, child: child),
  );
}
