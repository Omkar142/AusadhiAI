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
      RecurrenceKind.daily => _l(locale, 'every day', 'हर दिन'),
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
  lines.add(strength == null || strength.isEmpty
      ? name
      : '$name — ${_l(locale, 'printed strength', 'छपा हुआ सामर्थ्य')}: $strength');
  for (final a in f.administrations) {
    lines.add(_l(
      locale,
      '• ${a.doseQuantity ?? '?'} ${a.doseUnit ?? ''} (${a.route ?? '?'}) — '
          '${mealText(a.mealRelation, locale)}; alert ${a.alertLocalTime ?? '--:--'}',
      '• ${a.doseQuantity ?? '?'} ${a.doseUnit ?? ''} (${a.route ?? '?'}) — '
          '${mealText(a.mealRelation, locale)}; अलर्ट ${a.alertLocalTime ?? '--:--'}',
    ));
  }
  lines.add('${_l(locale, 'Repeat', 'दोहराव')}: ${recurrenceText(f, locale)}');
  if (f.ongoingExplicit == true) {
    lines.add(_l(locale, 'Duration: reported as ongoing', 'अवधि: जारी रहने के रूप में बताई गई'));
  } else if (f.endDate != null) {
    lines.add('${_l(locale, 'From', 'आरंभ')} ${f.startDate ?? ''} '
        '${_l(locale, 'to', 'से')} ${f.endDate}');
  }
  return lines;
}

String blockerText(String code, String locale) {
  final en = switch (code.split(':').first) {
    'missing' => 'Still needed: ${code.substring(code.indexOf(':') + 1).replaceAll('_', ' ')}',
    'uncertain' => 'Uncertain value — please confirm clearly: ${code.substring(code.indexOf(':') + 1)}',
    'no_provenance' => 'No source found for: ${code.substring(code.indexOf(':') + 1)}',
    'unknown_evidence' => 'Source evidence is missing or changed. Please add it again.',
    'conflict_present' => 'Two sources disagree. Please clarify which instruction you were given.',
    'duplicate_alert_time' => 'Two doses share the same alert time. Choose different alert times.',
    'schedule' => 'Schedule is incomplete: ${code.substring(code.indexOf(':') + 1).replaceAll('_', ' ')}',
    _ => 'Please review: ${code.replaceAll('_', ' ')}',
  };
  final hi = switch (code.split(':').first) {
    'missing' => 'अभी आवश्यक है: ${code.substring(code.indexOf(':') + 1)}',
    'uncertain' => 'मान स्पष्ट नहीं है — कृपया स्पष्ट पुष्टि करें: ${code.substring(code.indexOf(':') + 1)}',
    'no_provenance' => 'इसका स्रोत नहीं मिला: ${code.substring(code.indexOf(':') + 1)}',
    'unknown_evidence' => 'स्रोत साक्ष्य उपलब्ध नहीं है। कृपया फिर जोड़ें।',
    'conflict_present' => 'दो स्रोतों में असहमति है। कृपया स्पष्ट करें आपको कौन सा निर्देश मिला था।',
    'duplicate_alert_time' => 'दो खुराकों का अलर्ट समय एक ही है। अलग समय चुनें।',
    'schedule' => 'कार्यक्रम अधूरा है: ${code.substring(code.indexOf(':') + 1)}',
    _ => 'कृपया समीक्षा करें: $code',
  };
  return locale == 'hi' ? hi : en;
}

String clarificationFor(String field, String locale) {
  final label = field.replaceAll('administrations.', 'dose: ').replaceAll('_', ' ');
  return _l(locale,
      'I need one detail to save this safely: what was reported for “$label”? Tap “I don’t know” if unsure — I’ll keep a clarifying reminder instead of guessing.',
      'इसे सुरक्षित रूप से सहेजने के लिए एक विवरण चाहिए: “$label” के बारे में क्या बताया गया था? यदि निश्चित नहीं हैं तो “मुझे नहीं पता” चुनें — मैं अनुमान नहीं लगाऊँगा।');
}

String urgentText(String locale) => _l(locale,
    'If this is an emergency or possible overdose, contact local emergency services or poison control now. I can’t diagnose or advise treatment.',
    'यदि यह आपात स्थिति या संभावित अधिक मात्रा है, तो स्थानीय आपातकालीन सेवाओं या ज़हर नियंत्रण से तुरंत संपर्क करें। मैं निदान या उपचार की सलाह नहीं दे सकता।');

String missedDoseText(String locale) => _l(locale,
    'Follow only the printed instructions or ask your pharmacist/prescriber what to do. I won’t suggest taking extra doses.',
    'केवल छपे हुए निर्देशों का पालन करें या अपने फार्मासिस्ट/चिकित्सक से पूछें। मैं अतिरिक्त खुराक लेने का सुझाव नहीं दूँगा।');

String mockBanner(String locale) => _l(locale,
    'MOCK MODE — simulated AI on this device. Nothing is sent anywhere.',
    'मॉक मोड — इस डिवाइस पर अनुकरणित AI। कुछ भी कहीं नहीं भेजा जाता।');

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
      'or' => 'In testing — not yet available for medicines',
      _ => 'Coming soon — not yet validated',
    };

/// Patient-facing alarm/reminder label. Raw scheduler states
/// (accepted_by_os, pending_os, …) must never reach patient screens (§4).
String alarmLabel(String? status) => switch (status) {
      'accepted_by_os' => 'Reminder set on this device',
      'pending_os' => 'Reminder being set…',
      'cancelled' => 'Reminder cancelled',
      'failed' => 'Reminder needs attention — open Family → Settings',
      'dst_gap_needs_review' => 'Time needs your review (clock change)',
      _ => 'Reminder scheduled',
    };

/// Complete dose line — fixes truncated "1 tablet · with" (§4/§8).
String doseSummary(String? qty, String? unit, String? route, String? mealJson,
    String locale) {
  final parts = <String>[
    [qty, unit].whereType<String>().where((s) => s.isNotEmpty).join(' '),
    if (route != null && route.isNotEmpty)
      locale == 'hi' ? 'मुँह से लें' : route,
  ].where((s) => s.isNotEmpty).toList();
  final meal = mealText(mealFromJson(mealJson), locale);
  final head = parts.join(', ');
  if (mealJson == null || mealJson == 'explicit_none') {
    return head.isEmpty ? meal : '$head • $meal';
  }
  return head.isEmpty ? meal : '$head • $meal';
}
