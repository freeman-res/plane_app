import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

bool get androidUI {
  bool android = !kIsWeb && Platform.isAndroid;
  assert(() {
    if (debugDefaultTargetPlatformOverride != null) {
      android = debugDefaultTargetPlatformOverride == TargetPlatform.android;
    }
    return true;
  }());
  return android;
}

String taskCount(int n) {
  final last = n % 10;
  final teen = n % 100 >= 11 && n % 100 <= 14;
  final noun = teen
      ? 'задач'
      : last == 1
      ? 'задача'
      : last >= 2 && last <= 4
      ? 'задачи'
      : 'задач';
  return '$n $noun';
}

class MobileHeader extends StatelessWidget {
  const MobileHeader(
    this.title, {
    super.key,
    this.menu,
    this.actions = const [],
  });
  final String title;
  final VoidCallback? menu;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (menu != null)
        IconButton(
          tooltip: 'Меню',
          onPressed: menu,
          icon: const Icon(Icons.menu),
        ),
      Expanded(
        child: Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ),
      ...actions,
    ],
  );
}

class MobileMetric extends StatelessWidget {
  const MobileMetric(this.label, this.count, {super.key, this.alert = false});
  final String label;
  final int count;
  final bool alert;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$count',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: alert && count > 0 ? scheme.error : scheme.onSurface,
              ),
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
