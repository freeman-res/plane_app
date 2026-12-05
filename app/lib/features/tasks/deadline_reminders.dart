import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'task.dart';

/// Local Android notifications at 09:00 the day before and on the due date.
abstract final class DeadlineReminders {
  static const _channel = MethodChannel('worknotes/deadlines');

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> enable() async {
    if (!supported) return false;
    return await _channel.invokeMethod<bool>('enable') ?? false;
  }

  static Future<bool> isEnabled() async {
    if (!supported) return false;
    return await _channel.invokeMethod<bool>('isEnabled') ?? false;
  }

  static Future<void> disable() async {
    if (supported) await _channel.invokeMethod<bool>('disable');
  }

  static Future<void> sync(List<Task> tasks) async {
    if (!supported) return;
    await _channel.invokeMethod<bool>('sync', {
      'tasks': jsonEncode([
        for (final task in tasks)
          {'id': task.id, 'title': task.title, 'status': task.status,
           'deadline': task.deadline},
      ]),
    });
  }
}
