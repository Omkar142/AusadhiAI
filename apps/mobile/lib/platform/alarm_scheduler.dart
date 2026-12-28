/// Android alarm scheduling behind an interface (fake for tests).
/// Native side: AlarmManager one-shot alarms + BootReceiver/TimeChange
/// re-registration from durable SharedPreferences specs; notification
/// actions are queued natively and drained into intake events on reconcile.
library;

import 'package:flutter/services.dart';

class AlarmSpec {
  const AlarmSpec({
    required this.requestCode,
    required this.occurrenceKey,
    required this.epochMillis,
    required this.title,
    required this.body,
    this.soundPath,
  });
  final int requestCode;
  final String occurrenceKey;
  final int epochMillis;
  final String title;
  final String body;
  /// Precomputed spoken phrase file (preferred-language tone). Null
  /// means the default bell; synthesis never happens at alarm time.
  final String? soundPath;
}

abstract interface class AlarmScheduler {
  Future<bool> schedule(AlarmSpec spec); // true = accepted_by_os
  Future<void> cancel(int requestCode);
  Future<bool> canScheduleExact();
  Future<List<Map<String, dynamic>>> drainNotificationActions();
}

class MethodChannelAlarmScheduler implements AlarmScheduler {
  static const _ch = MethodChannel('com.aushadhi/alarms');
  @override
  Future<bool> schedule(AlarmSpec spec) async {
    final ok = await _ch.invokeMethod<bool>('scheduleExact', {
      'requestCode': spec.requestCode,
      'occurrenceKey': spec.occurrenceKey,
      'epochMillis': spec.epochMillis,
      'title': spec.title,
      'body': spec.body,
      if (spec.soundPath != null) 'soundPath': spec.soundPath,
    });
    return ok ?? false;
  }

  @override
  Future<void> cancel(int requestCode) =>
      _ch.invokeMethod<void>('cancel', {'requestCode': requestCode});

  @override
  Future<bool> canScheduleExact() async =>
      await _ch.invokeMethod<bool>('canScheduleExact') ?? false;

  @override
  Future<List<Map<String, dynamic>>> drainNotificationActions() async {
    final raw = await _ch.invokeMethod<List<dynamic>>('drainActions');
    return (raw ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }
}

class FakeAlarmScheduler implements AlarmScheduler {
  final scheduled = <AlarmSpec>[];
  final cancelled = <int>[];
  bool exactAllowed = true;
  @override
  Future<bool> schedule(AlarmSpec spec) async {
    scheduled.add(spec);
    return exactAllowed;
  }

  @override
  Future<void> cancel(int requestCode) async => cancelled.add(requestCode);
  @override
  Future<bool> canScheduleExact() async => exactAllowed;
  @override
  Future<List<Map<String, dynamic>>> drainNotificationActions() async => [];
}
