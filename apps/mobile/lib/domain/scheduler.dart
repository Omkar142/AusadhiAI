/// Deterministic fixed-calendar occurrence generation (Dart port of the
/// reference oracle semantics in specs/evaluation/check_reference.py, extended
/// with explicitly-ongoing schedules). No interval inference: recurrence is
/// typed, slots carry their own alert times. Calendar logic is app code —
/// the Python oracle remains a test-only check.
library;

import 'models.dart';

class ScheduleSpec {
  const ScheduleSpec({
    required this.recurrence,
    required this.startDate, // yyyy-MM-dd, explicitly reported
    this.endDate,
    this.ongoingExplicit = false,
    this.weekdays = const [],
    this.intervalDays,
    required this.slotRefs,
    this.timeZoneName = '',
  });

  final RecurrenceKind recurrence;
  final String startDate;
  final String? endDate; // inclusive; null iff ongoingExplicit
  final bool ongoingExplicit;
  final List<String> weekdays;
  final int? intervalDays;
  final List<String> slotRefs;
  final String timeZoneName;

  Map<String, dynamic> toJson() => {
        'recurrence': recurrenceToJson(recurrence),
        'start_date': startDate,
        'end_date': endDate,
        'ongoing_explicit': ongoingExplicit,
        'weekdays': weekdays,
        'interval_days': intervalDays,
        'slot_refs': slotRefs,
        'tz': timeZoneName,
      };

  factory ScheduleSpec.fromJson(Map<String, dynamic> j) => ScheduleSpec(
        recurrence: recurrenceFromJson(j['recurrence'] as String?),
        startDate: (j['start_date'] ?? '').toString(),
        endDate: j['end_date'] as String?,
        ongoingExplicit: j['ongoing_explicit'] == true,
        weekdays: ((j['weekdays'] as List?) ?? []).map((e) => e.toString()).toList(),
        intervalDays: (j['interval_days'] as num?)?.toInt(),
        slotRefs: ((j['slot_refs'] as List?) ?? []).map((e) => e.toString()).toList(),
        timeZoneName: (j['tz'] ?? '').toString(),
      );

  ScheduleSpec.fromDraft(DraftFields f, {String tz = ''})
      : recurrence = f.recurrence,
        startDate = f.startDate ?? '',
        endDate = f.endDate,
        ongoingExplicit = f.ongoingExplicit == true,
        weekdays = f.weekdays ?? const [],
        intervalDays = f.intervalDays,
        slotRefs = f.administrations.map((a) => a.slotRef).toList(),
        timeZoneName = tz;
}

class OccurrenceRef {
  const OccurrenceRef({
    required this.localDate,
    required this.slotRef,
    required this.alertLocalTime,
  });
  final String localDate; // yyyy-MM-dd
  final String slotRef;
  final String alertLocalTime; // HH:mm
  String get key => '${localDate}T$alertLocalTime/$slotRef';
  @override
  String toString() => key;
}

const _weekdayCodes = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
final _timeRe = RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$');

DateTime parseDate(String s) => DateTime.parse(s); // yyyy-MM-dd
String fmtDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Returns validation errors (empty = valid). Mirrors oracle error cases:
/// unsupported, duration_conflict, duration_required, end_before_start,
/// once_date_conflict, weekdays_required, interval_required, duplicate_slot,
/// duplicate_time, invalid_time.
List<String> validateSchedule(ScheduleSpec s, List<AdministrationSlot> slots) {
  final errors = <String>[];
  if (s.recurrence == RecurrenceKind.unsupported ||
      s.recurrence == RecurrenceKind.unknown) {
    errors.add('unsupported');
  }
  if (s.ongoingExplicit && s.endDate != null) errors.add('duration_conflict');
  if (!s.ongoingExplicit && s.endDate == null) errors.add('duration_required');
  DateTime? a, b;
  try {
    a = parseDate(s.startDate);
  } catch (_) {
    errors.add('invalid_start_date');
  }
  if (s.endDate != null) {
    try {
      b = parseDate(s.endDate!);
    } catch (_) {
      errors.add('invalid_end_date');
    }
  }
  if (a != null && b != null && b.isBefore(a)) errors.add('end_before_start');
  if (s.recurrence == RecurrenceKind.once && a != null && b != null && a != b) {
    errors.add('once_date_conflict');
  }
  if (s.recurrence == RecurrenceKind.weekdays && s.weekdays.isEmpty) {
    errors.add('weekdays_required');
  }
  if (s.recurrence == RecurrenceKind.everyNdays &&
      (s.intervalDays == null || s.intervalDays! < 1)) {
    errors.add('interval_required');
  }
  final slotIds = slots.map((x) => x.slotRef).toList();
  if (slotIds.toSet().length != slotIds.length) errors.add('duplicate_slot');
  final times = slots.map((x) => x.alertLocalTime).toList();
  if (times.any((t) => t == null || !_timeRe.hasMatch(t))) {
    errors.add('invalid_time');
  } else if (times.toSet().length != times.length) {
    errors.add('duplicate_time');
  }
  return errors;
}

/// Raw calendar-day generation. [horizonEnd] is required for ongoing
/// schedules (explicit bounded horizon — never infinite). Throws
/// [ArgumentError] with oracle-style codes on invalid specs.
List<OccurrenceRef> generateOccurrences(
  ScheduleSpec s,
  List<AdministrationSlot> slots, {
  DateTime? horizonEnd,
}) {
  final errors = validateSchedule(s, slots);
  if (errors.isNotEmpty) throw ArgumentError(errors.first);
  final start = parseDate(s.startDate);
  final DateTime end;
  if (s.endDate != null) {
    end = parseDate(s.endDate!);
  } else {
    if (horizonEnd == null) throw ArgumentError('duration_required');
    end = horizonEnd;
  }
  final sorted = [...slots]..sort((x, y) =>
      (x.alertLocalTime ?? '').compareTo(y.alertLocalTime ?? ''));
  final out = <OccurrenceRef>[];
  final totalDays = end.difference(start).inDays;
  for (var i = 0; i <= totalDays; i++) {
    final d = start.add(Duration(days: i));
    if (s.recurrence == RecurrenceKind.weekdays &&
        !s.weekdays.contains(_weekdayCodes[d.weekday - 1])) {
      continue;
    }
    if (s.recurrence == RecurrenceKind.everyNdays &&
        i % s.intervalDays! != 0) {
      continue;
    }
    for (final slot in sorted) {
      out.add(OccurrenceRef(
        localDate: fmtDate(d),
        slotRef: slot.slotRef,
        alertLocalTime: slot.alertLocalTime!,
      ));
    }
  }
  return out;
}

/// Convert a local wall-clock occurrence to an epoch instant, detecting
/// spring-forward gaps: if the constructed local DateTime's components do
/// not round-trip, the wall time does not exist that day — surface it for
/// review instead of silently shifting (SCHEDULER_CONTRACT DST policy).
({DateTime? instant, bool dstGap}) localToInstant(
    String localDate, String hhmm) {
  final d = parseDate(localDate);
  final parts = hhmm.split(':').map(int.parse).toList();
  final dt = DateTime(d.year, d.month, d.day, parts[0], parts[1]);
  final gap = dt.year != d.year ||
      dt.month != d.month ||
      dt.day != d.day ||
      dt.hour != parts[0] ||
      dt.minute != parts[1];
  return (instant: gap ? null : dt, dstGap: gap);
}
