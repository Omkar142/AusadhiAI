/// Strict structural validation of untrusted provider proposals (mirror of
/// contracts/proposal.schema.json v1.1 essentials) + duplicate-key detection
/// that Dart's jsonDecode would otherwise hide. Domain/safety checks live in
/// safety_policy.dart — schema validity alone never proves safety.
library;

import 'models.dart';

/// Recursive JSON scanner detecting duplicate keys within any single object.
/// String values are never mistaken for keys.
bool hasDuplicateJsonKeys(String raw) {
  var i = 0;
  bool dup = false;

  void ws() {
    while (i < raw.length && ' \t\n\r'.contains(raw[i])) {
      i++;
    }
  }

  String parseString() {
    final buf = StringBuffer();
    i++; // opening quote
    while (i < raw.length) {
      final c = raw[i];
      if (c == '\\' && i + 1 < raw.length) {
        buf.write(raw[i + 1]);
        i += 2;
      } else if (c == '"') {
        i++;
        break;
      } else {
        buf.write(c);
        i++;
      }
    }
    return buf.toString();
  }

  void parseValue(int depth) {
    if (depth > 64 || i >= raw.length) return;
    ws();
    if (i >= raw.length) return;
    final c = raw[i];
    if (c == '{') {
      i++;
      final keys = <String>{};
      ws();
      if (i < raw.length && raw[i] == '}') {
        i++;
        return;
      }
      while (i < raw.length) {
        ws();
        if (i >= raw.length || raw[i] != '"') break;
        final key = parseString();
        if (!keys.add(key)) dup = true;
        ws();
        if (i < raw.length && raw[i] == ':') i++;
        parseValue(depth + 1);
        ws();
        if (i < raw.length && raw[i] == ',') {
          i++;
          continue;
        }
        if (i < raw.length && raw[i] == '}') i++;
        break;
      }
    } else if (c == '[') {
      i++;
      ws();
      if (i < raw.length && raw[i] == ']') {
        i++;
        return;
      }
      while (i < raw.length) {
        parseValue(depth + 1);
        ws();
        if (i < raw.length && raw[i] == ',') {
          i++;
          continue;
        }
        if (i < raw.length && raw[i] == ']') i++;
        break;
      }
    } else if (c == '"') {
      parseString();
    } else {
      while (i < raw.length && ',}] \t\n\r'.indexOf(raw[i]) < 0) {
        i++;
      }
    }
  }

  parseValue(0);
  return dup;
}

const _intents = {
  'capture', 'clarify', 'recall', 'intake_report', 'other', 'urgent_escalation'
};
const _flags = {
  'uncertain_audio', 'uncertain_image', 'conflict', 'missing_critical',
  'unsupported_regimen', 'unsupported_language', 'suspected_injection',
  'urgent', 'medical_advice_request'
};
const _slotRefRe = r'^[a-zA-Z0-9_-]+$';
final _slotRef = RegExp(_slotRefRe);
final _time = RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$');
final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');

List<String> validateProposalShape(Map<String, dynamic> j) {
  final e = <String>[];
  const topKeys = {
    'schema_version', 'intent', 'detected_locale', 'reply', 'drafts',
    'clarifications', 'flags', 'draft_revision', 'evidence_snapshot_id'
  };
  for (final k in j.keys) {
    if (!topKeys.contains(k)) e.add('extra:$k');
  }
  if (j['schema_version'] != '1.1') e.add('schema_version');
  if (!_intents.contains(j['intent'])) e.add('intent');
  if ((j['reply'] as String? ?? '').length > 2000) e.add('reply_length');
  final drafts = j['drafts'];
  if (drafts is! List || drafts.length > 10) e.add('drafts');
  final flags = (j['flags'] as List?) ?? [];
  for (final fl in flags) {
    if (!_flags.contains(fl)) e.add('flag:$fl');
  }
  if (drafts is List) {
    for (var di = 0; di < drafts.length; di++) {
      final d = drafts[di];
      if (d is! Map) {
        e.add('draft[$di]');
        continue;
      }
      final f = d['fields'];
      if (f is! Map) {
        e.add('draft[$di].fields');
        continue;
      }
      const fieldKeys = {
        'medicine_label', 'printed_strength', 'dose_quantity', 'dose_unit',
        'route', 'frequency', 'weekdays', 'interval_days', 'meal_relation',
        'meal', 'duration_reported', 'start_date', 'end_date',
        'ongoing_explicit', 'alert_preference', 'recurrence_kind',
        'administrations'
      };
      for (final k in f.keys) {
        if (!fieldKeys.contains(k)) e.add('draft[$di].fields.extra:$k');
      }
      for (final dk in ['start_date', 'end_date']) {
        final v = f[dk];
        if (v != null && !_date.hasMatch(v.toString())) {
          e.add('draft[$di].fields.$dk');
        }
      }
      final admins = (f['administrations'] as List?) ?? [];
      if (admins.length > 12) e.add('draft[$di].administrations');
      for (final a in admins) {
        if (a is! Map) continue;
        final ref = (a['slot_ref'] ?? '').toString();
        if (!_slotRef.hasMatch(ref)) e.add('slot_ref:$ref');
        final t = a['alert_local_time'];
        if (t != null && !_time.hasMatch(t.toString())) {
          e.add('alert_time:$ref');
        }
      }
    }
  }
  return e;
}

List<String> validateProposal(Proposal p) =>
    validateProposalShape(p.toJson());
