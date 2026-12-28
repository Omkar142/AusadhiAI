/// Approved localized clinical templates + UI strings.
/// Clinical paths render ONLY from validated structured fields through these
/// templates — raw model reply/clarifications are never displayed or spoken
/// as medication instructions (AI_OUTPUT_AND_TRUST.md).
library;

import '../domain/models.dart';

/// Locales with any reviewed template coverage in this milestone.
/// Odia (or) and other scheduled languages: framework present, templates not
/// yet validated — capability stays `unsupported` until reviewed (R11).
const kSupportedLocales = {'en', 'hi'};
const kFrameworkLocales = [
  'as', 'bn', 'brx', 'doi', 'gu', 'hi', 'kn', 'ks', 'kok', 'mai', 'ml', 'mni',
  'mr', 'ne', 'or', 'pa', 'sa', 'sat', 'sd', 'ta', 'te', 'ur',
];

bool localeValidated(String locale) => kSupportedLocales.contains(locale);

String _l(String locale, String en, String hi) => locale == 'hi' ? hi : en;

String mealText(MealRelation m, String locale) => switch (m) {
      MealRelation.before =>
        _l(locale, 'before food', 'भोजन से पहले'),
      MealRelation.after => _l(locale, 'after food', 'भोजन के बाद'),
      MealRelation.withFood => _l(locale, 'with food', 'भोजन के साथ'),
      MealRelation.explicitNone =>
        _l(locale, 'no food instruction reported', 'भोजन संबंधी कोई निर्देश नहीं बताया गया'),
      MealRelation.unknown => _l(locale, 'food timing not reported', 'भोजन का समय नहीं बताया गया'),
    };

String recurrenceText(DraftFields f, String locale) => switch (f.recurrence) {
      RecurrenceKind.daily => _l(locale, 'Every day', 'हर दिन'),
      RecurrenceKind.weekdays => _l(
          locale,
          'on ${(f.weekdays ?? []).join(', ')}',
          '(${f.weekdays ?? []}) दिनों पर'),
      RecurrenceKind.everyNdays =>
        _l(locale, 'every ${f.intervalDays} day(s)', 'हर ${f.intervalDays} दिन'),
      RecurrenceKind.once => _l(locale, 'one time only', 'केवल एक बार'),
      _ => _l(locale, 'schedule not confirmed', 'कार्यक्रम पुष्टि नहीं हुआ'),
    };

/// Deterministic read-back lines from validated fields only.
List<String> renderReadBack(DraftFields f, String locale) {
  final lines = <String>[];
  final name = f.medicineLabel ?? _l(locale, '(name not reported)', '(नाम नहीं बताया गया)');
  final strength = f.printedStrength;
  lines.add(strength == null || strength.isEmpty ? name : '$name • $strength');
  for (final a in f.administrations) {
    final head = [a.doseQuantity, a.doseUnit].whereType<String>().where((s) => s.isNotEmpty).join(' ');
    final route = routeLabel(a.route, locale);
    final meal = mealText(a.mealRelation, locale);
    final bits = <String>[
      if (head.isNotEmpty) head,
      if (route.isNotEmpty) route,
      if (a.mealRelation != MealRelation.unknown) meal,
    ];
    if (bits.isEmpty) {
      bits.add(_l(locale, 'dose details not yet reported',
          'खुराक की जानकारी नहीं दी गई'));
    }
    lines.add('• ${bits.join(', ')}${a.alertLocalTime != null ? ' — ${formatTime12h(a.alertLocalTime)}' : ''}');
  }
  lines.add('${_l(locale, 'Repeat', 'दोहराव')}: ${recurrenceText(f, locale)}');
  if (f.ongoingExplicit == true) {
    lines.add(_l(locale, 'Duration: reported as ongoing', 'अवधि: जारी रहने के रूप में बताई गई'));
  } else if (f.endDate != null) {
    lines.add('${_l(locale, 'From', 'आरंभ')} ${friendlyDate(f.startDate)} ${_l(locale, 'to', 'से')} ${friendlyDate(f.endDate)}');
  }
  return lines;
}

/// Plain-language question for any field path or blocker code.
/// Raw internal names (administrations, dose_quantity, recurrence_kind…)
/// are mapped here in one place so no patient screen can leak them.
String questionForField(String field) {
  final f = field
      .replaceAll(RegExp(r'^administrations\.[A-Za-z0-9_-]+\.'), '')
      .replaceAll(RegExp(r'^administrations$'), 'dose');
  return switch (f) {
    'medicine_label' || 'medicine' || 'identity_unknown' =>
      'What is the medicine called? (or send a photo of the strip)',
    'dose_quantity' => 'How much should you take each time?',
    'dose_unit' => 'Is that a tablet, a capsule, or ml?',
    'dose' => 'How much should you take, and when?',
    'route' => 'How do you take it — by mouth, by injection, or on the skin?',
    'alert_local_time' => 'What time should we remind you?',
    'meal_relation' =>
      'Did they say anything about food — before, after, or with food?',
    'recurrence_kind' =>
      'How often do you take it — every day, on certain days, or just once?',
    'weekdays' => 'Which days of the week?',
    'interval_days' => 'Every how many days?',
    'start_date' => 'When did you start, or will you start, taking it?',
    'end_date' || 'ongoing_explicit' =>
      'When should it stop — or is it ongoing with no end date?',
    'frequency' => 'How often did they say to take it?',
    'conflict_present' =>
      'Two instructions seem to disagree. Which one did the pharmacist give you?',
    'unknown_evidence' =>
      'I lost the source for that detail — please tell me again, or add the photo.',
    _ => 'Could you confirm that part again, in your own words?',
  };
}

String questionForBlocker(String code, String locale) {
  final kind = code.split(':').first;
  final rest = code.contains(':') ? code.substring(code.indexOf(':') + 1) : '';
  final en = switch (kind) {
    'missing' => questionForField(rest),
    'implausible' => 'Please check — ${questionForField(rest)}',
    'uncertain' => 'Just to be sure — ${questionForField(rest)}',
    'no_provenance' => questionForField(rest),
    'unknown_evidence' => questionForField('unknown_evidence'),
    'conflict_present' => questionForField('conflict_present'),
    'duplicate_alert_time' =>
      'Two doses have the same reminder time. What time should the second one be?',
    'schedule' => switch (rest) {
        'duration_required' =>
          'When should it stop — or is it ongoing with no end date?',
        'duration_conflict' =>
          'Did they give an end date, or is it ongoing? Please tell me which.',
        'weekdays_required' => 'Which days of the week?',
        'interval_required' => 'Every how many days?',
        'invalid_start_date' =>
          'When did you start, or will you start, taking it?',
        'invalid_end_date' =>
          'When should it stop — or is it ongoing with no end date?',
        'invalid_time' => 'What time should we remind you?',
        'duplicate_time' =>
          'Two doses would use the same reminder time. Choose a different time for one of them.',
        'duplicate_slot' => 'Those doses look duplicated — are they morning and evening doses?',
        'end_before_start' =>
          'The end date is before the start date. Which dates did they give you?',
        'once_date_conflict' =>
          'You said one-time only, but gave a date range. Is it just one day?',
        'unsupported' =>
          'That pattern needs a few exact dates — tell me the specific days, or ask the pharmacist to confirm them.',
        _ => 'Could you tell me the days and times again, in your own words?',
      },
    'identity_unknown' => questionForField('medicine_label'),
    'identity_conflicting' =>
      'The medicine name is unclear from that. What is it called?',
    _ => 'Could you tell me that part again, in your own words?',
  };
  if (locale != 'hi') return en;
  // Hindi: keep the same questions fully translated for the common fields.
  final hi = switch (kind) {
    'missing' || 'uncertain' || 'no_provenance' || 'implausible' => switch (rest
        .replaceAll(RegExp(r'^administrations\.[A-Za-z0-9_-]+\.'), '')) {
        'medicine_label' => 'दवा का नाम क्या है? (या स्ट्रिप की फोटो भेजें)',
        'dose_quantity' => 'हर बार कितना लेना है?',
        'dose_unit' => 'वह गोली है, कैप्सूल है, या ml है?',
        'route' => 'आप इसे कैसे लेते हैं — मुँह से, इंजेक्शन से, या त्वचा पर?',
        'alert_local_time' => 'हम आपको किस समय याद दिलाएं?',
        'meal_relation' =>
          'क्या उन्होंने भोजन के बारे में कुछ कहा था — पहले, बाद में, या साथ में?',
        'recurrence_kind' =>
          'आप इसे कितनी बार लेते हैं — हर दिन, कुछ दिनों पर, या केवल एक बार?',
        'weekdays' => 'सप्ताह के कौन से दिन?',
        'interval_days' => 'कितने दिनों के बाद?',
        'start_date' => 'आपने इसे कब शुरू किया, या कब शुरू करेंगे?',
        'end_date' || 'ongoing_explicit' =>
          'यह कब बंद होना चाहिए — या यह बिना अंतिम तिथि के जारी है?',
        _ => 'क्या आप वह हिस्सा फिर से बता सकते हैं?',
      },
    'conflict_present' =>
      'दो निर्देशों में असहमति लगती है। फार्मासिस्ट ने आपको कौन सा निर्देश दिया था?',
    'duplicate_alert_time' =>
      'दो खुराकों का रिमाइंडर समय एक ही है। दूसरी खुराक किस समय होनी चाहिए?',
    _ => en,
  };
  return hi;
}

String blockerText(String code, String locale) =>
    questionForBlocker(code, locale);

/// Review-page blocker questions with duplicates removed (different
/// blocker codes can render the same plain-language question, e.g.
/// missing:...alert_local_time and schedule:invalid_time), order preserved.
List<String> dedupeBlockerTexts(List<String> codes, String locale) {
  final seen = <String>{};
  final out = <String>[];
  for (final code in codes) {
    final text = blockerText(code, locale);
    if (seen.add(text)) out.add(text);
  }
  return out;
}

/// Plain-language questions for each missing field of one dose slot, in
/// fill order — shown inside the dose card so patients see what this
/// dose still needs without scrolling to the page-level blocker list.
List<String> slotMissingTexts(AdministrationSlot slot, String locale) {
  final fields = <String>[
    if ((slot.doseQuantity ?? '').trim().isEmpty) 'dose_quantity',
    if ((slot.doseUnit ?? '').trim().isEmpty) 'dose_unit',
    if ((slot.route ?? '').trim().isEmpty) 'route',
    if (slot.mealRelation == MealRelation.unknown) 'meal_relation',
    if (slot.alertLocalTime == null) 'alert_local_time',
  ];
  return fields.map((f) => questionForBlocker('missing:$f', locale)).toList();
}

/// One-line "what to do next" for the Review confirm area, so the reason
/// Confirm is disabled is visible without scrolling to the blocker list.
String reviewSaveGuidance(List<String> codes, String locale) {
  final texts = dedupeBlockerTexts(codes, locale);
  if (texts.isEmpty) {
    return _l(locale, 'Ready — tap Confirm to save privately on this device.',
        'तैयार है — इस डिवाइस पर निजी रूप से सहेजने के लिए Confirm दबाएं।');
  }
  if (texts.length == 1) {
    return _l(locale, '1 thing left: ${texts.first}',
        '1 बात बाकी: ${texts.first}');
  }
  return _l(locale, '${texts.length} things left — first: ${texts.first}',
      '${texts.length} बातें बाकी — पहली: ${texts.first}');
}

String clarificationFor(String field, String locale) {
  final q = questionForField(field);
  return _l(locale,
      '$q You can just reply in your own words — or tap “I don’t know” and I’ll keep a draft reminder instead of guessing.',
      '$q आप अपने शब्दों में उत्तर दे सकते हैं — या “मुझे नहीं पता” चुनें, मैं अनुमान लगाने के बजाय ड्राफ्ट रिमाइंडर रखूँगा।');
}

/// Per-capability language summary shown to patients (§1: distinguish text
/// availability from voice availability).
String capabilitySummary(String code) => switch (code) {
      'en' => 'Text and voice available',
      'hi' => 'Text available · Voice coming soon',
      _ => 'Coming soon',
    };

String urgentText(String locale) => _l(locale,
    'If this is an emergency or possible overdose, contact local emergency services or poison control now. I can’t diagnose or advise treatment.',
    'यदि यह आपात स्थिति या संभावित अधिक मात्रा है, तो स्थानीय आपातकालीन सेवाओं या ज़हर नियंत्रण से तुरंत संपर्क करें। मैं निदान या उपचार की सलाह नहीं दे सकता।');

String missedDoseText(String locale) => _l(locale,
    'Follow only the printed instructions or ask your pharmacist/prescriber what to do. I won’t suggest taking extra doses.',
    'केवल छपे हुए निर्देशों का पालन करें या अपने फार्मासिस्ट/चिकित्सक से पूछें। मैं अतिरिक्त खुराक लेने का सुझाव नहीं दूँगा।');

String mockBanner(String locale) => _l(locale,
    'Demo version: the assistant is simulated on this phone. Nothing is sent anywhere.',
    'डेमो संस्करण: सहायक इस फ़ोन पर अनुकरणित है। कुछ भी कहीं नहीं भेजा जाता।');

/// Native-name + plain-language status for every framework locale.
/// Never show raw BCP-47 codes like "or" as a language label (§8).
String languageName(String code) => switch (code) {
      'en' => 'English',
      'hi' => 'हिन्दी (Hindi)',
      'or' => 'ଓଡ଼ିଆ (Odia)',
      'mr' => 'मराठी (Marathi)',
      'ta' => 'தமிழ் (Tamil)',
      'bn' => 'বাংলা (Bengali)',
      'as' => 'অসমীয়া (Assamese)',
      'brx' => 'बड़ो (Bodo)',
      'doi' => 'डोगरी (Dogri)',
      'gu' => 'ગુજરાતી (Gujarati)',
      'kn' => 'ಕನ್ನಡ (Kannada)',
      'ks' => 'कॉशुर (Kashmiri)',
      'kok' => 'कोंकणी (Konkani)',
      'mai' => 'मैथिली (Maithili)',
      'ml' => 'മലയാളം (Malayalam)',
      'mni' => 'ꯃꯅꯤꯄꯨꯔꯤ (Manipuri)',
      'ne' => 'नेपाली (Nepali)',
      'pa' => 'ਪੰਜਾਬੀ (Punjabi)',
      'sa' => 'संस्कृतम् (Sanskrit)',
      'sat' => 'ᱥᱟᱱᱛᱟᱲᱤ (Santali)',
      'sd' => 'سنڌي (Sindhi)',
      'te' => 'తెలుగు (Telugu)',
      'ur' => 'اردو (Urdu)',
      _ => code,
    };

String languageStatus(String code) => switch (code) {
      'en' => 'Available now',
      'hi' => 'Available now • उपलब्ध',
      _ => 'Coming soon',
    };

/// Patient-friendly 12-hour time: '08:00' -> '8:00 AM', '19:00' -> '7:00 PM'.
String formatTime12h(String? hhmm) {
  if (hhmm == null) return '';
  final parts = hhmm.split(':');
  if (parts.length != 2) return hhmm;
  final h = int.tryParse(parts[0]) ?? 0;
  final m = parts[1];
  final suffix = h < 12 ? 'AM' : 'PM';
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:$m $suffix';
}

/// Patient-friendly date: '2026-12-16' -> '16 Dec 2026'.
String friendlyDate(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

/// Plain route words for patient dose lines.
String routeLabel(String? route, String locale) => switch (route) {
      'oral' => locale == 'hi' ? 'मुँह से लें' : 'by mouth',
      'injection' => locale == 'hi' ? 'इंजेक्शन' : 'injection',
      'topical' => locale == 'hi' ? 'त्वचा पर लगाएं' : 'on the skin',
      null => '',
      '' => '',
      _ => route,
    };

/// Patient-facing alarm/reminder label. Raw scheduler states
/// (accepted_by_os, pending_os, …) must never reach patient screens (§4).
String alarmLabel(String? status) => switch (status) {
      'accepted_by_os' => 'Reminder set on this device',
      'pending_os' => 'Reminder being set…',
      'cancelled' => 'Reminder cancelled',
      'skipped_past' => 'Time already passed — no reminder was set',
      'failed' => 'Reminder needs attention — open Family → Settings',
      'dst_gap_needs_review' => 'Time needs your review (clock change)',
      _ => 'Reminder scheduled',
    };

/// Complete dose line — fixes truncated "1 tablet · with" (§4/§8).
String doseSummary(String? qty, String? unit, String? route, String? mealJson,
    String locale) {
  final head = [qty, unit].whereType<String>().where((s) => s.isNotEmpty).join(' ');
  final r = routeLabel(route, locale);
  final meal = mealText(mealFromJson(mealJson), locale);
  final parts = <String>[
    if (head.isNotEmpty) head,
    if (r.isNotEmpty) r,
  ];
  final headLine = parts.join(', ');
  if (mealJson == null || mealJson == 'explicit_none') {
    return headLine.isEmpty ? meal : '$headLine • $meal';
  }
  return headLine.isEmpty ? meal : '$headLine • $meal';
}
