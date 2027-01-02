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

/// Style-aware template selector: pure en/hi plus experimental Roman
/// code-mixed chat styles (Hinglish/Onglish) used only to mirror the
/// user's own chat style. Clinical Review rendering stays in the
/// selected pure locale.
String _style(String locale, String en, String hi, String hinglish,
        String onglish) =>
    switch (locale) {
      'hi' => hi,
      'hinglish' => hinglish,
      'onglish' => onglish,
      _ => en,
    };

/// Public alias for widget-level styled strings.
String styleText(String locale, String en, String hi, String hinglish,
        String onglish) =>
    _style(locale, en, hi, hinglish, onglish);

// Word-boundary markers (matched as whole words, never substrings —
// "kha" inside Odia "khaibi" must not count as Hindi). Strong markers
// are words that essentially never occur in the other language; one
// strong token decides the style even in very short follow-ups.
const _hindiRomanMarkers = [
  'mujhe', 'mera', 'meri', 'hai', 'hain', 'liya', 'lena', 'dava', 'dawa',
  'subah', 'shaam', 'roz', 'goli', 'khana', 'batao', 'kitna', 'kitni',
  'raha', 'rahi', 'nahi', 'kya', 'kab',
];
const _hindiStrong = {'mujhe', 'subah', 'shaam', 'dawa', 'goli'};
const _odiaRomanMarkers = [
  'mu', 'ebe', 'aucha', 'heba', 'khaibi', 'neba', 'asuchi', 'kemiti',
  'kete', 'gote', 'basi', 'kale', 'paini', 'dina', 'au', 'hela', 'thare',
  'moro', 'mora', 'idea', 'nahin',
];
const _odiaStrong = {
  'khaibi', 'neba', 'aucha', 'ebe', 'kemiti', 'paini', 'janini', 'moro',
  'mora', 'kahili', 'petare', 'sarila', 'jhada', 'katiba', 'sabu', 'thara',
};

/// True when the user typed (or tapped) a spoken "I don't know" in
/// ANY supported style — English, Hinglish, Onglish/Roman Odia, or
/// Devanagari Hindi. Seniors type like they speak on WhatsApp:
/// "mu janini", "mujhe nahi pata", "nahi pata". Such answers must
/// never reach the AI as a medication instruction.
bool isDontKnowText(String text) {
  final t = text.trim().toLowerCase().replaceAll('’', "'");
  if (t.isEmpty) return false;
  if (t.contains('नहीं पता') || t.contains('नही पता')) return true;
  const phrases = [
    "i don't know",
    'dont know',
    'do not know',
    'mu janini',
    'janini',
    'mujhe nahi pata',
    'nahi pata',
    'nahi jaanta',
    'nahi jaanti',
    'pata nahi',
    'kuch nahi pata',
    // Roman Odia/Hinglish "no idea" family (live screenshot):
    // moro/mora/mo + idea + nahin/nahi.
    'moro idea',
    'mora idea',
    'mo idea',
    'idea nahin',
    'idea nahi',
  ];
  return phrases.any(t.contains);
}

/// V1.4 context-aware intent routing (deterministic, local, zero tokens).
/// Uncertainty statements ("dosage confirmed nahin", "photo bi nahin",
/// "naam jana nahi") must route to clarification — never to dose-time
/// quick replies or a guessed schedule.
enum ChatIntent {
  capture,
  clarification,
  general,
  greeting,
  acknowledge,
  recall,
  topicSwitch,
}

ChatIntent classifyIntent(String userText) {
  final t = userText.trim().toLowerCase().replaceAll(RegExp(r'[.!?]+$'), '');
  if (t.isEmpty) return ChatIntent.general;
  // Greetings are conversation, NEVER medication extraction (V1.5 P0:
  // "Hi" must not become a failed note).
  const greetings = {
    'hi', 'hii', 'hello', 'hey', 'namaste', 'namaskar', 'namashkar',
    'namaskar sir', 'namaste sir',
  };
  if (greetings.contains(t)) return ChatIntent.greeting;
  if (RegExp(r'^(hi|hello|hey|namaste|namaskar)\b').hasMatch(t) &&
      t.split(RegExp(r'\s+')).length <= 3 &&
      !RegExp(r'\b(mg|ml|tablet|goli|capsule)\b').hasMatch(t)) {
    return ChatIntent.greeting;
  }
  const acks = {
    'ok', 'okay', 'okayy', 'achha', 'accha', 'theek hai', 'thik achi',
    'thik achhi', 'hmm', 'haan', 'ha', 'ji', 'samajh gaya', 'samajh gayi',
  };
  if (acks.contains(t)) return ChatIntent.acknowledge;
  // Recall of saved records (local only, no AI needed to answer).
  if (RegExp(r'what medicines|saved medicines|medicine list|list kan|list achi|kon kon.*medicine|kan kan.*ausadh')
          .hasMatch(t)) {
    return ChatIntent.recall;
  }
  // Topic switch: pause the current draft, keep it untouched.
  if (RegExp(r'pare kahibi|chhadau|baad me.*kahunga|later.*tell|status.*kan|kan karibi\?*$')
          .hasMatch(t) &&
      t.length < 60) {
    // Bare "kan karibi?" alone is general help, not necessarily a
    // switch; treat longer deferrals as switches.
    if (t.contains('pare kahibi') || t.contains('chhadau')) {
      return ChatIntent.topicSwitch;
    }
    return ChatIntent.general;
  }
  if (isDontKnowText(t)) return ChatIntent.clarification;
  const uncertainPhrases = [
    'confirmed nahin', 'confirmed nahi', 'confirm nahin', 'confirm nahi',
    'photo v nahin', 'photo bi nahin', 'photo nahin', 'photo nahi',
    'naam jana nahi', 'naam jana nahin', 'jana nahi', 'jana nahin',
    'kouta kan', 'konta kan', 'janinichi', 'janini nahi',
    'dose jana nahi', 'dosage confirmed',
  ];
  if (uncertainPhrases.any(t.contains)) return ChatIntent.clarification;
  // Dose-bearing captures: quantity/unit/time words or strength pattern.
  if (RegExp(r'\b(mg|ml|goli|tablet|capsule|khaibi|khaiba|neba|lena|khaana|khane|petare|pare )\b')
          .hasMatch(t) ||
      RegExp(r'\d+\s*(mg|ml)\b').hasMatch(t) ||
      RegExp(r'\b(ek|gote|dui|do|aadhi)\b.*\b(goli|tablet|khurak)\b').hasMatch(t)) {
    return ChatIntent.capture;
  }
  return ChatIntent.general;
}

/// Natural greeting reply (mirrors style; native review pending).
String greetingText(String locale) => _style(
      locale,
      'Namaste! I’m Aushadhi Saathi, your medicine companion. You can send a photo, a voice note, or tell me what your doctor or pharmacist said.',
      'नमस्ते! मैं आपका औषधि साथी हूं। आप फोटो, वॉयस नोट भेज सकते हैं, या डॉक्टर/फार्मासिस्ट ने जो कहा वह बता सकते हैं।',
      'Namaste! Main aapka Aushadhi Saathi hun. Aap photo, voice note bhej sakte hain, ya doctor/pharmacist ne jo kaha woh bata sakte hain.',
      'Namaskar! Mu apananka Aushadhi Saathi. Apana photo, voice note pathai paribe, ki doctor/pharmacist kana kahithile seha kohiparibe.',
    );

/// One unconfirmed medicine mention inside a multi-medicine message.
typedef MedicineMention = ({
  String purpose,
  String fragment,
  String? quantity,
  String? mealRelation,
});

/// Split a complex instruction into per-purpose unconfirmed mentions.
/// Deterministic/local pattern split only — names/purposes stay
/// UNCONFIRMED until the user clarifies (never invented identities).
List<MedicineMention> medicineMentions(String userText) {
  final t = userText.toLowerCase();
  final out = <MedicineMention>[];
  void add(String purpose, String fragment, String? qty, String? meal) {
    if (fragment.trim().isEmpty) return;
    out.add((purpose: purpose, fragment: fragment.trim(), quantity: qty, mealRelation: meal));
  }

  String? qtyIn(String s) {
    final m = RegExp(r'\b(\d+|ek|gote|dui|do|two|one|aadhi)\b').firstMatch(s);
    if (m == null) return null;
    return switch (m.group(1)) {
      'ek' || 'gote' || 'one' => '1',
      'dui' || 'do' || 'two' => '2',
      'aadhi' => '1/2',
      final v => v,
    };
  }

  if (t.contains('khali petare') || t.contains('khali peta')) {
    add('fasting', 'khali petare gote', qtyIn(t), 'before');
  }
  if (t.contains('jhada') || t.contains('jhaada')) {
    add('loose_motion', 'jhada pain 2 ta', '2', 'after');
  }
  if (t.contains('peta kata') || t.contains('peta katiba')) {
    add('stomach_pain', 'peta kata pain gote', '1', 'after');
  }
  if (out.isEmpty && RegExp(r'\b(goli|tablet|medicine|ausadh|osudha)\b').hasMatch(t)) {
    add('general', t, qtyIn(t), null);
  }
  return out;
}

/// True when frequency words are ambiguous ("sabu dosage 2 ta" could
/// mean 2-per-dose or twice-daily — must ask, never guess).
bool hasDoseAmbiguity(String userText) {
  final t = userText.toLowerCase();
  return RegExp(r'sabu dosage|sab dosage|sab kuch 2|dosage 2 ta').hasMatch(t);
}

/// Targeted ambiguity choices (bound to the current question only).
List<({String label, String send})> ambiguityChoices(String locale) => [
      (
        label: _style(locale, 'Twice a day', 'दिन में दो बार',
            'Dinaku dui thara', 'Dinaku dui thara'),
        send: 'din mein do baar',
      ),
      (
        label: _style(locale, 'Two tablets at once', 'एक बार में दो गोली',
            'Eka tharare dui tablet', 'Eka tharare dui tablet'),
        send: 'eka tharare dui tablet',
      ),
      (
        label: _style(locale, 'I don’t know', 'मुझे नहीं पता',
            'Mujhe nahi pata', 'Mu jani nahi'),
        send: 'I don’t know',
      ),
    ];

/// Partial-understanding acknowledgement listing unconfirmed mentions.
String partialUnderstandingText(
    List<MedicineMention> mentions, String locale) {
  final lines = mentions
      .map((m) => '• ${purposeLabel(m.purpose, locale)} — Unconfirmed')
      .join('\n');
  return _style(
        locale,
        'Okay, I understood some of it. You mentioned different medicines:\n$lines\n'
        'Medicine identity and instructions must be clarified before medication reminders are activated.',
        'अच्छा, मैं कुछ समझ पाया। आपने अलग-अलग दवाइयों के बारे में कहा:\n$lines\n'
        'दवा रिमाइंडर चालू करने से पहले पहचान और निर्देश स्पष्ट करने होंगे।',
        'Achha, ebe mu kichhi bujhiparili. Apana alaga alaga medicine bisayare kahuchhanti:\n$lines\n'
        'Medicine identity au instructions confirm nahale medication reminder activate heini.',
        'Achha, ebe mu kichhi bujhiparili. Apana alaga alaga medicine bisayare kahuchhanti:\n$lines\n'
        'Medicine identity au instructions spashta nahale medication reminder activate heba nahi.',
      );
}

String purposeLabel(String purpose, String locale) => switch (purpose) {
      'fasting' => _style(locale, 'Medicine to take on empty stomach',
          'खाली पेट लेने वाली दवा', 'Khali petare neba medicine',
          'Khali petare neba medicine'),
      'loose_motion' => _style(locale, 'Medicine for loose motions',
          'दस्त के लिए दवा', 'Jhada pain medicine', 'Jhada pain medicine'),
      'stomach_pain' => _style(locale, 'Medicine for stomach pain',
          'पेट दर्द के लिए दवा', 'Peta kata pain medicine',
          'Peta kata pain medicine'),
      _ => _style(locale, 'Medicine', 'दवा', 'Medicine', 'Osudha'),
    };

/// Empathetic clarification offer (mockup-approved shape, native review
/// pending). Never guesses a dose/time; offers a separate clarification
/// reminder instead.
String clarificationOfferText(String locale) => _style(
      locale,
      'That’s okay — no problem. I understood you don’t yet know the medicine name and dose. '
      'I won’t guess the medicine time. Shall I set a reminder to confirm the instructions with your pharmacist?',
      'ठीक है — कोई बात नहीं। मैंने समझा कि आपको अभी दवा का नाम और खुराक नहीं पता। '
      'मैं दवा का समय अंदाज़ा नहीं लगाऊंगा। क्या मैं फार्मासिस्ट से निर्देश पुष्टि करने का रिमाइंडर लगा दूं?',
      'Thik hai, koi baat nahi. Maine samjha aapko abhi dawa ka naam aur dose nahi pata. '
      'Main dawa ka time guess nahi karunga. Kya main pharmacist se instructions confirm karne ka reminder laga dun?',
      'Thik achhi, kichi asubidha nahi. Apananku medicine ra nama au dose jana nahi boli mu bujhiparili. '
      'Mu medicine nebara samaya guess karibini. Pharmacist nka tharu instructions confirm kariba pain reminder rakhibi ki?',
    );

/// Choices offered after an uncertainty statement: set a separate
/// clarification reminder now, or confirm later. Never dose times.
List<({String label, String send})> clarificationChoices(String locale) => [
      (
        label: _style(locale, 'Yes, remind me to confirm', 'हां, याद दिलाएं',
            'Han, reminder rakha', 'Han, reminder rakha'),
        send: '__clarify_reminder__',
      ),
      (
        label: _style(locale, 'I’ll confirm later', 'बाद में पुष्टि करूंगा',
            'Pare confirm karibi', 'Pare confirm karibi'),
        send: '__clarify_later__',
      ),
    ];

/// Localized reply when no medication note could be formed yet.
/// Mirrors the user's style instead of always answering in English.
String couldNotTurnText(String locale) => _style(
      locale,
      'I couldn’t turn that into a medication note yet. Your message is saved — add the missing details below.',
      'मैं अभी इसे दवा के नोट में नहीं बदल पाया। आपका संदेश सहेज लिया गया है — नीचे कमी की जानकारी जोड़ें।',
      'Main use abhi dawa ke note mein nahi bana paya. Aapka message save ho gaya hai — neeche kami ki detail jodein.',
      'Mu eha kebe osudha note re paribartana kariparini. Apananka sandesa save heigala — tale kamti bibarana jodantu.',
    );

/// Localized "noted, stays a draft" reply for a don't-know answer.
String clarifyDoneText(String locale) => _style(
      locale,
      'Noted — that stays as a draft. I’ll remind you to clarify; '
      'no medication reminder was set. You can complete it anytime in Review.',
      'ठीक है — यह ड्राफ्ट ही रहेगा। मैं आपको याद दिलाऊंगा कि आप इसे स्पष्ट करें; '
      'कोई दवा रिमाइंडर सेट नहीं हुआ। आप इसे कभी भी Review में पूरा कर सकते हैं।',
      'Thik hai — yeh draft hi rahega. Main aapko yaad dilaunga ki aap ise clear karein; '
      'koi dawa reminder set nahi hua. Aap ise kabhi bhi Review mein pura kar sakte hain.',
      'Thik achi — eha draft rahithiba. Mu apananku mone paidebi ki apana eha spashta karantu; '
      'kothi osudha reminder set heinahi. Apana eha kebehele Review re pura kariparibe.',
    );

/// Chat reply style for a user message: Roman-script Hinglish/Onglish
/// text gets Roman replies; native-script or plain English keeps the
/// preferred pure locale. Detection only affects chat wording, never
/// the selected clinical locale. Short follow-ups with one strong
/// marker (e.g. "paracetamol khaibi") resolve to that style.
String replyLocaleFor(String userText, String preferred) {
  if (RegExp(r'[\u0900-\u097F\u0980-\u09FF\u0A00-\u0A7F\u0A80-\u0AFF'
          r'\u0B00-\u0B7F\u0B80-\u0BFF]')
      .hasMatch(userText)) {
    return preferred;
  }
  final tokens = userText
      .toLowerCase()
      .split(RegExp(r'[^a-z]+'))
      .where((w) => w.isNotEmpty)
      .toSet();
  final hiStrong = tokens.any(_hindiStrong.contains);
  final orStrong = tokens.any(_odiaStrong.contains);
  if (orStrong && !hiStrong) return 'onglish';
  if (hiStrong && !orStrong) return 'hinglish';
  final hiScore = tokens.where(_hindiRomanMarkers.contains).length;
  final orScore = tokens.where(_odiaRomanMarkers.contains).length;
  if (orScore >= 2 && orScore >= hiScore) return 'onglish';
  if (hiScore >= 2) return 'hinglish';
  if (orScore == 1 && hiScore == 0 && preferred == 'hi') return 'onglish';
  if (hiScore == 1 && orScore == 0 && preferred == 'en') return 'hinglish';
  return preferred;
}

/// Style continuity for short follow-ups: messages with no detectable
/// style inherit the previous reply style (so "Doctor ne ye medicine
/// lene ko kaha hai" followed by "1 tablet" stays Hinglish), while
/// strong-signal messages always reset to their own detected style.
String replyLocaleWithContinuity(
    String userText, String preferred, String? previousStyle) {
  final detected = replyLocaleFor(userText, preferred);
  if (detected != preferred) return detected;
  if (previousStyle == 'hinglish' || previousStyle == 'onglish') {
    return previousStyle!;
  }
  return detected;
}

String mealText(MealRelation m, String locale) => switch (m) {
      MealRelation.before => _style(
          locale, 'before food', 'भोजन से पहले', 'khane se pehle', 'khaiba agare'),
      MealRelation.after => _style(
          locale, 'after food', 'भोजन के बाद', 'khane ke baad', 'khaiba pare'),
      MealRelation.withFood => _style(
          locale, 'with food', 'भोजन के साथ', 'khane ke saath', 'khaiba saathare'),
      MealRelation.explicitNone => _style(
          locale,
          'no food instruction reported',
          'भोजन संबंधी कोई निर्देश नहीं बताया गया',
          'khane ke baare mein kuch nahi bataya gaya',
          'khaiba bisayare kichhi kahiparini'),
      MealRelation.unknown => _style(
          locale,
          'food timing not reported',
          'भोजन का समय नहीं बताया गया',
          'khane ka time nahi bataya gaya',
          'khaiba samaya kahiparini'),
    };

String recurrenceText(DraftFields f, String locale) => switch (f.recurrence) {
      RecurrenceKind.daily =>
        _style(locale, 'Every day', 'हर दिन', 'Har din', 'Pratyeka dina'),
      RecurrenceKind.weekdays => _style(
          locale,
          'on ${(f.weekdays ?? []).join(', ')}',
          '(${f.weekdays ?? []}) दिनों पर',
          '(${f.weekdays ?? []}) walon par',
          '(${f.weekdays ?? []}) dina re'),
      RecurrenceKind.everyNdays => _style(locale, 'every ${f.intervalDays} day(s)',
          'हर ${f.intervalDays} दिन', 'har ${f.intervalDays} din',
          'pratyeka ${f.intervalDays} dina'),
      RecurrenceKind.once => _style(
          locale, 'one time only', 'केवल एक बार', 'sirf ek baar', 'kebala thare'),
      _ => _style(locale, 'schedule not confirmed', 'कार्यक्रम पुष्टि नहीं हुआ',
          'schedule confirm nahi hua', 'schedule sthira heinahi'),
    };

/// Deterministic read-back lines from validated fields only.
List<String> renderReadBack(DraftFields f, String locale) {
  final lines = <String>[];
  final name = f.medicineLabel ??
      _style(locale, '(name not reported)', '(नाम नहीं बताया गया)',
          '(naam nahi bataya gaya)', '(naan kahiparini)');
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
      bits.add(_style(locale, 'dose details not yet reported',
          'खुराक की जानकारी नहीं दी गई', 'dose ki detail abhi nahi di gayi',
          'dose bisayare ebe kichhi kahiparini'));
    }
    lines.add('• ${bits.join(', ')}${a.alertLocalTime != null ? ' — ${formatTime12h(a.alertLocalTime)}' : ''}');
  }
  lines.add(
      '${_style(locale, 'Repeat', 'दोहराव', 'Dohrana', 'Punarabritti')}: ${recurrenceText(f, locale)}');
  if (f.ongoingExplicit == true) {
    lines.add(_style(locale, 'Duration: reported as ongoing',
        'अवधि: जारी रहने के रूप में बताई गई', 'Duration: chalta rahega, aisa bataya gaya',
        'Avadhi: chaliba boli kahagala'));
  } else if (f.endDate != null) {
    lines.add(
        '${_style(locale, 'From', 'आरंभ', 'Shuru', 'Aarambha')} ${friendlyDate(f.startDate)} ${_style(locale, 'to', 'से', 'se', 'ru')} ${friendlyDate(f.endDate)}');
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

/// One-tap quick replies for the current clarification blocker
/// (WhatsApp-style in-chat answers). Each chip sends a natural
/// sentence the merge/extraction path already understands — chips
/// record ONLY what the user taps, never a suggested dose.
List<({String label, String send})> quickRepliesForBlocker(
    String code, String locale) {
  final kind = code.split(':').first;
  final rest = code.contains(':') ? code.substring(code.indexOf(':') + 1) : '';
  final field =
      rest.replaceAll(RegExp(r'^administrations\.[A-Za-z0-9_-]+\.'), '');
  String dontKnow() => _style(
        locale,
        'I don’t know',
        'मुझे नहीं पता',
        'Mujhe nahi pata',
        'Mu janini',
      );
  List<({String label, String send})> chip(String en, String hi, String hing,
          String ongl, String send) =>
      [(label: _style(locale, en, hi, hing, ongl), send: send)];
  switch (field) {
    case 'dose_quantity':
      return [
        ...chip('½ tablet', '½ गोली', '½ goli', '½ goli', 'half tablet'),
        ...chip('1 tablet', '1 गोली', '1 goli', '1 goli', '1 tablet'),
        ...chip('2 tablets', '2 गोलियां', '2 goliyan', '2 goli', '2 tablets'),
        (label: dontKnow(), send: 'I don’t know'),
      ];
    case 'dose_unit':
      return [
        ...chip('Tablet', 'गोली', 'Goli', 'Goli', 'tablet'),
        ...chip('Capsule', 'कैप्सूल', 'Capsule', 'Capsule', 'capsule'),
        ...chip('ml', 'ml', 'ml', 'ml', 'ml'),
        ...chip('Drops', 'बूंदें', 'Drops', 'Bundha', 'drops'),
        (label: dontKnow(), send: 'I don’t know'),
      ];
    case 'route':
      return [
        ...chip('By mouth', 'मुँह से', 'Munh se', 'Munha ru', 'by mouth'),
        ...chip('Injection', 'इंजेक्शन', 'Injection', 'Injection', 'injection'),
        ...chip('On the skin', 'त्वचा पर', 'Twacha par', 'Twacha upare',
            'on the skin'),
        (label: dontKnow(), send: 'I don’t know'),
      ];
    case 'meal_relation':
      return [
        ...chip('Before food', 'भोजन से पहले', 'Khane se pehle', 'Khaiba agare',
            'before food'),
        ...chip('After food', 'भोजन के बाद', 'Khane ke baad', 'Khaiba pare',
            'after food'),
        ...chip('With food', 'भोजन के साथ', 'Khane ke saath', 'Khaiba saathare',
            'with food'),
        (label: dontKnow(), send: 'I don’t know'),
      ];
    case 'alert_local_time':
      return [
        ...chip('Morning 8 AM', 'सुबह 8 बजे', 'Subah 8 baje', 'Sakalu 8 ta',
            'remind at 08:00'),
        ...chip('Night 8 PM', 'रात 8 बजे', 'Raat 8 baje', 'Rati 8 ta',
            'remind at 20:00'),
        (label: dontKnow(), send: 'I don’t know'),
      ];
    case 'recurrence_kind':
      return [
        ...chip('Once a day', 'दिन में एक बार', 'Din mein ek baar',
            'Dina ku thare', 'once daily'),
        ...chip('Twice a day', 'दिन में दो बार', 'Din mein do baar',
            'Dina ku dui thara', 'twice daily'),
        ...chip('Only once', 'केवल एक बार', 'Sirf ek baar', 'Kebala thare',
            'one time only'),
        (label: dontKnow(), send: 'I don’t know'),
      ];
    default:
      if (kind == 'missing' && field == 'dose') {
        return [
          ...chip('1 tablet daily', 'रोज़ 1 गोली', 'Roz 1 goli', 'Dina ku 1 goli',
              '1 tablet daily'),
          (label: dontKnow(), send: 'I don’t know'),
        ];
      }
      return const [];
  }
}

/// Shared UI strings that must follow the user's Roman chat style
/// too (reviewer: conversation in Roman Odia but Review/Routine in
/// English). Clinical values stay canonical; only chrome localizes.
String uiText(String key, String locale) => switch (key) {
      'reviewTitle' => _style(locale, 'Review before saving',
          'सहेजने से पहले समीक्षा', 'Save karne se pehle review', 'Save kariba agare review'),
      'todayRoutine' => _style(locale, 'Today’s routine',
          'आज का कार्यक्रम', 'Aaj ka routine', 'Aaji routine'),
      'upNext' => _style(locale, 'Up next', 'आगामी', 'Agli khurak', 'Para khurak'),
      'upcoming' =>
        _style(locale, 'Upcoming', 'आगामी', 'Agli khurak', 'Para khurak'),
      'howToSave' => _style(
          locale,
          'How to save:',
          'सहेजने के लिए:',
          'Save karne ke liye:',
          'Save kariba pain:'),
      _ => key,
    };

/// Guidance when a printed strength (e.g. "150mg") was typed as the
/// dose quantity with a tablet/capsule unit. Strength ≠ count: the
/// user must say how many whole tablets (usually 1), not the mg on
/// the strip. Never guesses the count.
String strengthInQtyGuidance(String locale) => _style(
      locale,
      'That looks like the strength printed on the strip (like 150mg), '
      'not how many tablets to take. Please write how many tablets — '
      '1, 1/2, or 2. The mg stays only as the strip strength.',
      'यह स्ट्रिप पर छपी हुई ताकत (जैसे 150mg) लगती है, कितनी गोलियां लेनी हैं वह नहीं। '
      'कृपया लिखें कितनी गोलियां — 1, 1/2, या 2। mg केवल स्ट्रिप की ताकत के रूप में रहेगा।',
      'Yeh strip par likhi strength (jaise 150mg) lag rahi hai, kitni goliyan leni hain woh nahi. '
      'Please likhein kitni goliyan — 1, 1/2, ya 2. mg sirf strip strength ke roop mein rahega.',
      'Eha strip re lekha strength (jemiti 150mg) laguchi, kete goli neba seha nuhen. '
      'Dayakari lekhaantu kete goli — 1, 1/2, ki 2. mg kebala strip strength achiba.',
    );

String questionForBlocker(String code, String locale) {
  final kind = code.split(':').first;
  final rest = code.contains(':') ? code.substring(code.indexOf(':') + 1) : '';
  if (rest.endsWith('.dose_quantity.strength')) {
    return strengthInQtyGuidance(locale);
  }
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
  if (locale == 'hinglish' || locale == 'onglish') {
    return _romanQuestion(kind, rest, locale, en);
  }
  if (locale != 'hi') return en;
  // Hindi: keep the same questions fully translated for the common fields.
  final hi = switch (kind) {
    'missing' || 'uncertain' || 'no_provenance' || 'implausible' => switch (rest
        .replaceAll(RegExp(r'^administrations\.[A-Za-z0-9_-]+\.'), '')) {
        'medicine_label' => 'दवा का नाम क्या है? (या स्ट्रिप की फोटो भेजें)',
        'dose' || 'administrations' => 'कितना लेना है, और कब?',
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

/// Roman code-mixed (Hinglish/Onglish) chat questions. Experimental
/// style mirroring the user's own WhatsApp-style typing; native review
/// pending (see docs/LANGUAGE_MATRIX.md). Falls back to English for
/// kinds without a Roman variant.
String _romanQuestion(String kind, String rest, String locale, String en) {
  final field = rest
      .replaceAll(RegExp(r'^administrations\.[A-Za-z0-9_-]+\.'), '')
      .replaceAll(RegExp(r'^administrations$'), 'dose');
  if (locale == 'hinglish') {
    return switch (kind) {
      'missing' || 'uncertain' || 'no_provenance' || 'implausible' => switch (field) {
          'medicine_label' => 'Dawa ka naam kya hai? (ya strip ki photo bhej dein)',
          'dose' => 'Kitna lena hai, aur kab lena hai?',
          'dose_quantity' => 'Har baar kitna lena hai?',
          'dose_unit' => 'Woh goli hai, capsule hai, ya ml hai?',
          'route' => 'Aap ise kaise lete hain — munh se, injection se, ya twacha par?',
          'alert_local_time' => 'Hum aapko kis time yaad dilayein?',
          'meal_relation' =>
            'Kya unhone khane ke baare mein kuch kaha tha — pehle, baad mein, ya saath mein?',
          'recurrence_kind' =>
            'Aap ise kitni baar lete hain — har din, kuch dinon par, ya sirf ek baar?',
          'weekdays' => 'Hafte ke kaun se din?',
          'interval_days' => 'Kitne dinon ke baad?',
          'start_date' => 'Aapne ise kab shuru kiya, ya kab shuru karenge?',
          'end_date' || 'ongoing_explicit' =>
            'Yeh kab band hona chahiye — ya yeh bina end date ke chalta rahega?',
          _ => 'Kya aap woh hissa phir se bata sakte hain?',
        },
      'conflict_present' =>
        'Do instructions mein farak lag raha hai. Pharmacist ne aapko kaunsi instruction di thi?',
      'duplicate_alert_time' =>
        'Do doses ka reminder time ek hi hai. Dusri dose kis time honi chahiye?',
      _ => en,
    };
  }
  return switch (kind) {
    'missing' || 'uncertain' || 'no_provenance' || 'implausible' => switch (field) {
        'medicine_label' => 'Osudha ra naan kana? (na strip photo pathantu)',
        'dose' => 'Kete neba, au kebe neba?',
        'dose_quantity' => 'Pratyeka baara kete neba?',
        'dose_unit' => 'Se goli, capsule, ki ml?',
        'route' => 'Apana eha kemiti nebe — munha ru, injection ru, ki twacha upare?',
        'alert_local_time' => 'Ame apananku kete bele mone paideba?',
        'meal_relation' =>
          'Se khaiba bisayare kichhi kahithile ki — agare, pare, ki saathare?',
        'recurrence_kind' =>
          'Apana eha kete baara nebe — pratyeka dina, kichhi dina, ki kebala thare?',
        'weekdays' => 'Saptaaha ra keun dina?',
        'interval_days' => 'Kete dina pare?',
        'start_date' => 'Apana eha kebe aarambha kale, ki kebe aarambha karibe?',
        'end_date' || 'ongoing_explicit' =>
          'Eha kebe band haba — ki eha bina sesha tarikha re chaliba?',
        _ => 'Se angsa puni kohiparibe ki?',
      },
    'conflict_present' =>
      'Dui ti nirdesha alaga laguchi. Pharmasist apananku keun nirdesha deithile?',
    'duplicate_alert_time' =>
      'Dui ti dose ra reminder samaya eka. Dwitiya dose kete bele haba?',
    _ => en,
  };
}

/// Suffix after a clarification question in chat (mirrors reply style).
/// Short by design (mockup): the draft/no-reminder reassurance lives
/// in Review, not repeated in every chat bubble.
String clarifySuffix(String locale) => _style(
      locale,
      'Reply in your own words, tap a choice, or tap “I don’t know”.',
      'अपने शब्दों में जवाब दें, विकल्प चुनें, या “मुझे नहीं पता” दबाएं।',
      'Apne shabdon mein jawab dein, choice chunein, ya “Mujhe nahi pata” dabayein.',
      'Apananka shabda re uttara diantu, choice chhuantu, ki “Mu janini” chhuantu.',
    );

/// Intro line before a chat read-back (mirrors reply style).
String readBackIntro(String locale) => _style(
      locale,
      'Here’s what I understood — please review carefully:',
      'यह मैंने समझा — कृपया ध्यान से देखें:',
      'Yeh maine samjha — please dhyaan se dekhiye:',
      'Mu eha bujhilini — dayakari dhyaana di dekhaantu:',
    );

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

/// Tap-only dose unit presets. Values are canonical English stored in
/// the draft (safety checks read them); labels localize for display.
const kUnitPresets = ['tablet', 'capsule', 'ml', 'drops', 'spoon'];

/// Maps any legacy/free-text unit to a preset, or null when unknown
/// (unknown stays manual under "Other" — never guessed).
String? knownUnit(String? raw) {
  final u = (raw ?? '').trim().toLowerCase();
  if (u.isEmpty) return null;
  if (kUnitPresets.contains(u)) return u;
  if (u.contains('tablet') || u == 'tab' || u == 'tabs' || u == 'goli') {
    return 'tablet';
  }
  if (u.contains('capsule') || u == 'cap' || u == 'caps') return 'capsule';
  if (u == 'ml' || u.contains('millilit')) return 'ml';
  if (u.contains('drop')) return 'drops';
  if (u.contains('spoon')) return 'spoon';
  return null;
}

/// Display label for a dose unit in the user's style.
String unitLabel(String unit, String locale) => switch (unit) {
      'tablet' => _style(locale, 'Tablet', 'गोली', 'Goli', 'Goli'),
      'capsule' => _style(locale, 'Capsule', 'कैप्सूल', 'Capsule', 'Capsule'),
      'ml' => 'ml',
      'drops' => _style(locale, 'Drops', 'बूंदें', 'Drops', 'Bundha'),
      'spoon' =>
        _style(locale, 'Spoon', 'चम्मच', 'Chammach', 'Chamacha'),
      _ => unit,
    };

/// Tap-only quantity presets (fractions seniors struggle to type).
const kQtyPresets = ['1/4', '1/2', '1', '1½', '2', '3'];

/// Plain route words for patient dose lines.
String routeLabel(String? route, String locale) => switch (route) {
      'oral' => _style(locale, 'by mouth', 'मुँह से लें', 'munh se lo', 'munha ru neba'),
      'injection' => _style(locale, 'injection', 'इंजेक्शन', 'injection', 'injection'),
      'topical' => _style(
          locale, 'on the skin', 'त्वचा पर लगाएं', 'twacha par lagayein', 'twacha upare lagantu'),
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

/// Approved spoken reminder phrase for one dose slot, rendered only
/// from validated fields through templates (never raw model text).
/// Precomputed at confirm time and played as the alarm sound; the
/// bell remains the fallback when no voice pack exists.
String alarmPhrase(String medName, AdministrationSlot slot, String locale) {
  final qty = (slot.doseQuantity ?? '').trim();
  final unit = knownUnit(slot.doseUnit) ?? (slot.doseUnit ?? '').trim();
  final amount = [qty, unitLabel(unit, locale)]
      .where((s) => s.isNotEmpty)
      .join(' ');
  final name = medName.trim().isEmpty ? 'medicine' : medName.trim();
  final when =
      slot.alertLocalTime != null ? formatTime12h(slot.alertLocalTime) : '';
  return _style(
    locale,
    'Medicine time. Take $amount $name${when.isEmpty ? '' : ' at $when'}.',
    'दवा का समय हुआ। $name $amount लें${when.isEmpty ? '' : ' — $when'}।',
    'Dawa ka time ho gaya. $amount $name lo${when.isEmpty ? '' : ' — $when'}।',
    'Osudha samaya heigala. $amount $name neba${when.isEmpty ? '' : ' — $when'}।',
  );
}

/// Generic lock-screen notification wording. The medicine name never
/// appears in the notification title/body by default (privacy on the
/// lock screen); details live inside the app and in the spoken tone.
String alarmNotificationTitle(String medName) => 'Medicine reminder';

String alarmNotificationBody(String medName, String locale) => _style(
      locale,
      'Time for your medicine. Open Aushadhi AI to log.',
      'दवा का समय हुआ। लॉग करने के लिए Aushadhi AI खोलें।',
      'Dawa ka time ho gaya. Log karne ke liye Aushadhi AI kholein.',
      'Osudha samaya heigala. Log kariba pain Aushadhi AI kholantu.',
    );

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
