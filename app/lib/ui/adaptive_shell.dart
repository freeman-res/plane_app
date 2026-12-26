import '../mobile/android_ui.dart';

import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// Navigation adapts to the available window width, including resized desktops.
class AppAdaptiveShell extends StatelessWidget {
  const AppAdaptiveShell({
    super.key,
    required this.body,
    required this.sectionKey,
    required this.selectedIndex,
    required this.onSelect,
    required this.sidebar,
    required this.drawer,
    this.scaffoldKey,
    this.floatingActionButton,
  });

  final Widget body;
  final String sectionKey;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final Widget sidebar;
  final Widget drawer;
  final GlobalKey<ScaffoldState>? scaffoldKey;
  final Widget? floatingActionButton;

  static const destinations =
      <({String label, IconData icon, IconData active})>[
        (
          label: 'Сводка',
          icon: Icons.dashboard_outlined,
          active: Icons.dashboard_rounded,
        ),
        (
          label: 'План',
          icon: Icons.calendar_view_week_outlined,
          active: Icons.calendar_view_week_rounded,
        ),
        (
          label: 'Задачи',
          icon: Icons.checklist_rounded,
          active: Icons.task_alt_rounded,
        ),
        (
          label: 'Заметки',
          icon: Icons.sticky_note_2_outlined,
          active: Icons.sticky_note_2_rounded,
        ),
        (
          label: 'Ещё',
          icon: Icons.more_horiz_rounded,
          active: Icons.more_horiz_rounded,
        ),
      ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final phone = width < 600;
      final desktop = width >= 1024;
      final scheme = Theme.of(context).colorScheme;
      return Scaffold(
        key: scaffoldKey,
        drawer: desktop ? null : Drawer(width: 280, child: drawer),
        floatingActionButton: phone ? floatingActionButton : null,
        bottomNavigationBar: phone
            ? NavigationBar(
                height: androidUI ? 66 : null,
                selectedIndex: selectedIndex,
                onDestinationSelected: onSelect,
                destinations: [
                  for (final item in destinations)
                    NavigationDestination(
                      icon: Icon(item.icon),
                      selectedIcon: Icon(item.active),
                      label: item.label,
                    ),
                ],
              )
            : null,
        body: Row(
          children: [
            if (desktop) sidebar,
            if (!desktop && !phone) ...[
              NavigationRail(
                selectedIndex: selectedIndex,
                onDestinationSelected: onSelect,
                destinations: [
                  for (final item in destinations)
                    NavigationRailDestination(
                      icon: Icon(item.icon),
                      selectedIcon: Icon(item.active),
                      label: Text(item.label),
                    ),
                ],
                groupAlignment: -0.8,
              ),
              VerticalDivider(width: 1, color: scheme.outlineVariant),
            ],
            Expanded(
              child: ClipRect(
                child: AnimatedSwitcher(
                  duration: AppMotion.effective(context, AppMotion.switchView),
                  switchInCurve: AppMotion.curve,
                  switchOutCurve: AppMotion.curve,
                  child: KeyedSubtree(
                    key: ValueKey(sectionKey),
                    child: androidUI
                        ? SafeArea(bottom: !phone, child: body)
                        : body,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
