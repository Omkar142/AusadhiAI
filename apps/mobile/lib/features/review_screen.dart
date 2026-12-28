import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app_controller.dart';
import '../core/l10n.dart';
import '../domain/models.dart';
import '../domain/safety_policy.dart';
import 'design.dart';

class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  final _name = TextEditingController();
  final _strength = TextEditingController();
  bool _initialized = false;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _syncFromDraft();
  }

  @override
  void dispose() {
    _name.dispose();
    _strength.dispose();
    super.dispose();
  }

  void _syncFromDraft() {
    final d = c.pendingDraft;
    if (d == null) return;
    _name.text = d.fields.medicineLabel ?? '';
    _strength.text = d.fields.printedStrength ?? '';
    _initialized = true;
  }

  ProposalDraft _withProv(ProposalDraft draft, String field, String excerpt) {
    final prov = draft.provenance.where((p) => p.field != field).toList();
    if (excerpt.isNotEmpty) prov.add(c.correctionProv(field, excerpt));
    return ProposalDraft(
      fields: draft.fields,
      provenance: prov,
      identityStatus: draft.identityStatus == 'unknown' && excerpt.isNotEmpty
          ? 'patient_reported'
          : draft.identityStatus,
      missingFields: draft.missingFields.where((f) => f != field).toList(),
      conflicts: draft.conflicts,
    );
  }

  void _apply(
      ProposalDraft Function(ProposalDraft) edit, String field, String excerpt) {
    final cur = c.pendingDraft;
    if (cur == null) return;
    var next = edit(cur);
    if (excerpt.isNotEmpty) next = _withProv(next, field, excerpt);
    c.updatePendingDraft(next);
    setState(() {});
  }

  ProposalDraft _editFields(
          ProposalDraft d, DraftFields Function(DraftFields) f) =>
      ProposalDraft(
        fields: f(d.fields),
        provenance: d.provenance,
        identityStatus: d.identityStatus,
        missingFields: d.missingFields,
        conflicts: d.conflicts,
      );

  ProposalDraft _editSlot(ProposalDraft d, String slotRef,
      AdministrationSlot Function(AdministrationSlot) f) {
    final slots =
        d.fields.administrations.map((a) => a.slotRef == slotRef ? f(a) : a).toList();
    return _editFields(d, (fields) => fields.copyWith(administrations: slots));
  }

  Future<void> _pickTime(AdministrationSlot slot) async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.now());
    if (t == null) return;
    final hhmm =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    _apply(
        (d) => _editSlot(d, slot.slotRef, (a) => a.copyWith(alertLocalTime: hhmm)),
        'administrations.${slot.slotRef}.alert_local_time',
        hhmm);
  }

  Future<void> _pickDate(bool isStart) async {
    final cur = c.pendingDraft;
    if (cur == null) return;
    final initial = DateTime.tryParse(
            (isStart ? cur.fields.startDate : cur.fields.endDate) ?? '') ??
        DateTime.now();
    final picked = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100));
    if (picked == null) return;
    final s = DateFormat('yyyy-MM-dd').format(picked);
    _apply(
        (d) => _editFields(
            d,
            (f) => isStart
                ? f.copyWith(startDate: s)
                : f.copyWith(endDate: s, ongoingExplicit: false)),
        isStart ? 'start_date' : 'end_date',
        s);
  }

  @override
  Widget build(BuildContext context) {
    final draft = c.pendingDraft;
    if (draft == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Review')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
                'Nothing to review yet.\nSend a message, photo, or voice note in Chat first.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16)),
          ),
        ),
      );
    }
    if (!_initialized) _syncFromDraft();
    final f = draft.fields;
    final locale = c.locale;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Review before saving'),
        actions: const [],
      ),
      body: Column(children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                child: Text(
                  locale == 'hi'
                      ? 'केवल वही दिखाया गया है जो बताया गया था। अनुमान नहीं लगाया गया — जो छूटा है, वह नीचे पूछा जाएगा।'
                      : 'Only what was reported is shown. Nothing has been guessed — anything missing is asked below.',
                  style: const TextStyle(fontSize: 15, height: 1.45),
                ),
              ),
              Card(
                color: AppTokens.mint.withValues(alpha: 0.35),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            locale == 'hi' ? 'सहेजने के लिए:' : 'How to save:',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 16)),
                        const SizedBox(height: 6),
                        Text(
                            locale == 'hi'
                                ? '1. नीचे Medicine में दवा का नाम जांचें।\n2. Each dose के नीचे dose time जोड़कर How much, Unit, How taken, Food timing और Alert time भरें।\n3. Start date और End date चुनें — या Reported as ongoing चालू करें। Repeat में पहले से चुना दिखे फिर भी पूछा जाए तो dropdown खोलकर फिर से चुनें।\n4. Still needed में कुछ न बचे तब Confirm & save दबाएं।'
                                : '1. Check the medicine name under Medicine below.\n2. Under Each dose, add a dose time, then fill How much, Unit, How taken, Food timing, and Alert time.\n3. Choose the start date and an end date — or switch on Reported as ongoing. If Repeat already shows a choice but Still needed still asks how often, open it and choose again.\n4. When nothing is left under Still needed, tap Confirm & save.',
                            style: const TextStyle(fontSize: 14.5, height: 1.45)),
                      ]),
                ),
              ),
              const SectionTitle('Medicine'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(children: [
                    TextField(
                      controller: _name,
                      decoration: const InputDecoration(
                          labelText: 'Medicine name (as reported)',
                          prefixIcon: Icon(Icons.medication_outlined)),
                      onChanged: (v) => _apply(
                          (d) => _editFields(
                              d, (x) => x.copyWith(medicineLabel: v.trim())),
                          'medicine_label',
                          v.trim()),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _strength,
                      decoration: const InputDecoration(
                          labelText: 'Printed strength on the strip (optional)',
                          prefixIcon: Icon(Icons.label_outline)),
                      onChanged: (v) => _apply(
                          (d) => _editFields(
                              d, (x) => x.copyWith(printedStrength: v.trim())),
                          'printed_strength',
                          v.trim()),
                    ),
                    if (f.printedStrength != null && f.printedStrength!.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                              'Printed strength is not a dose — each dose below is set separately.',
                              style: TextStyle(fontSize: 13, color: AppTokens.amber)),
                        ),
                      ),
                  ]),
                ),
              ),
              const SectionHeader('Each dose'),
              if (f.administrations.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                      locale == 'hi'
                          ? 'अभी कोई dose नहीं जुड़ी है — नीचे “Add another dose time” दबाकर dose जोड़ें, फिर How much, Unit, How taken, Food timing और Alert time भरें।'
                          : 'No dose added yet — tap “Add another dose time” below, then fill in How much, Unit, How taken, Food timing, and Alert time for that dose.',
                      style: const TextStyle(fontSize: 14, height: 1.4)),
                ),
              for (final slot in f.administrations)
                _SlotCard(
                  slot: slot,
                  locale: locale,
                  onChanged: (updated, field, excerpt) =>
                      _apply((d) => _editSlot(d, slot.slotRef, (_) => updated),
                          field, excerpt),
                  onPickTime: () => _pickTime(slot),
                  onRemove: () => _apply(
                      (d) => _editFields(
                          d,
                          (x) => x.copyWith(administrations: x.administrations
                              .where((a) => a.slotRef != slot.slotRef)
                              .toList())),
                      '',
                      ''),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () {
                      final ref = 'slot${f.administrations.length + 1}';
                      _apply(
                          (d) => _editFields(
                              d,
                              (x) => x.copyWith(administrations: [
                                    ...x.administrations,
                                    AdministrationSlot(
                                        slotRef: ref,
                                        evidenceIds: d.provenance.isNotEmpty
                                            ? [d.provenance.first.evidenceId]
                                            : const []),
                                  ])),
                          'administrations.$ref.dose_quantity',
                          '');
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('Add another dose time'),
                  ),
                ),
              ),
              const SectionTitle('Repeat pattern'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DropdownButtonFormField<RecurrenceKind>(
                          initialValue: f.recurrence == RecurrenceKind.unknown
                              ? null
                              : f.recurrence,
                          hint: const Text('How does it repeat? (only if reported)'),
                          items: const [
                            DropdownMenuItem(
                                value: RecurrenceKind.daily, child: Text('Every day')),
                            DropdownMenuItem(
                                value: RecurrenceKind.weekdays,
                                child: Text('Selected weekdays')),
                            DropdownMenuItem(
                                value: RecurrenceKind.everyNdays,
                                child: Text('Every N days')),
                            DropdownMenuItem(
                                value: RecurrenceKind.once,
                                child: Text('One time only')),
                            DropdownMenuItem(
                                value: RecurrenceKind.unsupported,
                                child: Text('Other pattern (keep as draft)')),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            _apply(
                                (d) => _editFields(
                                    d, (x) => x.copyWith(recurrence: v)),
                                'recurrence_kind',
                                recurrenceToJson(v));
                          },
                        ),
                        if (f.recurrence == RecurrenceKind.weekdays) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            children: ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU']
                                .map((day) {
                              final selected = (f.weekdays ?? []).contains(day);
                              return FilterChip(
                                label: Text(day),
                                selected: selected,
                                onSelected: (sel) {
                                  final days = {...(f.weekdays ?? [])};
                                  sel ? days.add(day) : days.remove(day);
                                  final sorted = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU']
                                      .where(days.contains)
                                      .toList();
                                  _apply(
                                      (d) => _editFields(
                                          d, (x) => x.copyWith(weekdays: sorted)),
                                      'weekdays',
                                      sorted.join(','));
                                },
                              );
                            }).toList(),
                          ),
                        ],
                        if (f.recurrence == RecurrenceKind.everyNdays) ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            initialValue: f.intervalDays?.toString() ?? '',
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Repeat every N days'),
                            onChanged: (v) {
                              final n = int.tryParse(v);
                              if (n != null) {
                                _apply(
                                    (d) => _editFields(
                                        d, (x) => x.copyWith(intervalDays: n)),
                                    'interval_days',
                                    'every $n days');
                              }
                            },
                          ),
                        ],
                        const SizedBox(height: 12),
                        Row(children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _pickDate(true),
                              icon: const Icon(Icons.calendar_month_outlined),
                              label: Text(f.startDate == null
                                  ? 'Start date (as reported)'
                                  : 'From ${f.startDate}'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: f.ongoingExplicit == true
                                  ? null
                                  : () => _pickDate(false),
                              icon: const Icon(Icons.event_outlined),
                              label: Text(f.ongoingExplicit == true
                                  ? 'Ongoing'
                                  : f.endDate == null
                                      ? 'End date'
                                      : 'To ${f.endDate}'),
                            ),
                          ),
                        ]),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Reported as ongoing (no end date)'),
                          value: f.ongoingExplicit == true,
                          onChanged: (v) => _apply(
                              (d) => _editFields(
                                  d,
                                  (x) => x.copyWith(
                                      ongoingExplicit: v ? true : null,
                                      endDate: v ? null : x.endDate)),
                              'ongoing_explicit',
                              v ? 'ongoing' : ''),
                        ),
                      ]),
                ),
              ),
              const SectionHeader('Read-back — exactly as it will be saved'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: renderReadBack(f, locale)
                        .map((l) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Text(l,
                                  style: const TextStyle(fontSize: 16, height: 1.4)),
                            ))
                        .toList(),
                  ),
                ),
              ),
              if (!c.canConfirm && c.pendingBlockers.isNotEmpty) ...[
                const SectionTitle('Still needed before saving'),
                Card(
                  color: AppTokens.amber.withValues(alpha: 0.10),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: dedupeBlockerTexts(c.pendingBlockers, locale)
                          .map((text) => Padding(
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Icon(Icons.error_outline,
                                          size: 18, color: AppTokens.amber),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(text)),
                                    ]),
                              ))
                          .toList(),
                    ),
                  ),
                ),
              ],
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Text(
                  'Confirmation records what you reported — it is not medical verification. '
                  'Changing any dose afterwards needs a fresh review.',
                  style: TextStyle(fontSize: 13, color: AppTokens.inkSoft, height: 1.4),
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(reviewSaveGuidance(c.pendingBlockers, locale),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13.5,
                        color: c.canConfirm
                            ? AppTokens.emeraldDeep
                            : AppTokens.amber)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: FilledButton.icon(
              onPressed: c.canConfirm
                  ? () async {
                      final ok = await c.confirmAndSave();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(ok
                            ? (c.notice ??
                                'Saved privately — offline reminders are set.')
                            : 'Not saved yet — complete the items above.'),
                      ));
                      if (ok) Navigator.of(context).pop();
                    }
                  : null,
              icon: const Icon(Icons.lock_outline),
              label: Text(c.canConfirm
                  ? 'Confirm & save exactly as shown'
                  : 'Confirm — complete the items above first'),
                ),
              ),
            ],
          ),
        ),
      ]),
    );
  }
}

class _SlotCard extends StatefulWidget {
  const _SlotCard({
    required this.slot,
    required this.locale,
    required this.onChanged,
    required this.onPickTime,
    required this.onRemove,
  });
  final AdministrationSlot slot;
  final String locale;
  final void Function(AdministrationSlot, String field, String excerpt) onChanged;
  final VoidCallback onPickTime;
  final VoidCallback onRemove;
  @override
  State<_SlotCard> createState() => _SlotCardState();
}

class _SlotCardState extends State<_SlotCard> {
  late final TextEditingController _qty;
  late final TextEditingController _unit;
  late final TextEditingController _route;

  @override
  void initState() {
    super.initState();
    _qty = TextEditingController(text: widget.slot.doseQuantity ?? '');
    _unit = TextEditingController(text: widget.slot.doseUnit ?? '');
    _route = TextEditingController(text: widget.slot.route ?? '');
  }

  @override
  void didUpdateWidget(_SlotCard old) {
    super.didUpdateWidget(old);
    // Only touch controllers when the draft value actually differs from
    // what the field already shows — reassigning .text on every parent
    // rebuild resets the cursor while the patient is typing.
    if (old.slot.doseQuantity != widget.slot.doseQuantity &&
        _qty.text != (widget.slot.doseQuantity ?? '')) {
      _qty.text = widget.slot.doseQuantity ?? '';
    }
    if (old.slot.doseUnit != widget.slot.doseUnit &&
        _unit.text != (widget.slot.doseUnit ?? '')) {
      _unit.text = widget.slot.doseUnit ?? '';
    }
    if (old.slot.route != widget.slot.route &&
        _route.text != (widget.slot.route ?? '')) {
      _route.text = widget.slot.route ?? '';
    }
  }

  String get _base => 'administrations.${widget.slot.slotRef}';

  @override
  Widget build(BuildContext context) {
    final slot = widget.slot;
    final missing = slotMissingTexts(slot, widget.locale);
    final slotComplete = missing.isEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                  color: AppTokens.mint, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.schedule_rounded, color: AppTokens.emeraldDeep),
            ),
            const SizedBox(width: 10),
            Text('Dose ${slot.slotRef.replaceAll('slot', '')}',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16.5)),
            const Spacer(),
            if (slot.alertLocalTime != null)
              Chip(label: Text(slot.alertLocalTime!)),
            const SizedBox(width: 8),
            Chip(
              avatar: Icon(
                  slotComplete ? Icons.check_circle : Icons.error_outline,
                  size: 16,
                  color:
                      slotComplete ? AppTokens.emeraldDeep : AppTokens.amber),
              label: Text(slotComplete
                  ? (widget.locale == 'hi' ? 'खुराक पूरी है' : 'Dose complete')
                  : (widget.locale == 'hi'
                      ? 'खुराक अधूरी है'
                      : 'Dose incomplete')),
              backgroundColor: slotComplete
                  ? AppTokens.mint
                  : AppTokens.amber.withValues(alpha: 0.15),
            ),
            IconButton(
              tooltip: widget.locale == 'hi'
                  ? 'यह dose हटाएं'
                  : 'Remove this dose',
              icon: const Icon(Icons.delete_outline),
              onPressed: widget.onRemove,
            ),
          ]),
          const SizedBox(height: 14),
          // Tap-first quantity: seniors must never need to type a
          // fraction. Presets cover the common counts; "Other" keeps
          // the exact typed value (and any legacy value) intact.
          Text(
              widget.locale == 'hi'
                  ? 'कितना लें? (थपथपाएं)'
                  : 'How much? (tap one)',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final q in kQtyPresets)
              ChoiceChip(
                label: Text(q, style: const TextStyle(fontSize: 16)),
                selected: slot.doseQuantity == q,
                // Tapping a preset always selects it (ChoiceChip reports
                // false when another chip was selected — that would
                // clear the value instead of switching to the tap).
                onSelected: (_) => widget.onChanged(
                    widget.slot.copyWith(doseQuantity: q),
                    '$_base.dose_quantity',
                    q),
              ),
          ]),
          const SizedBox(height: 10),
          TextField(
            controller: _qty,
            style: const TextStyle(fontSize: 18),
            decoration: const InputDecoration(labelText: 'Other amount (e.g. 5)'),
            onChanged: (v) => widget.onChanged(slot.copyWith(doseQuantity: v.trim()),
                '$_base.dose_quantity', v.trim()),
          ),
          if (looksLikeStrengthInQty(slot.doseQuantity, slot.doseUnit)) ...[
            const SizedBox(height: 10),
            Text(
              strengthInQtyGuidance(widget.locale),
              style: const TextStyle(
                  fontSize: 14.5, height: 1.4, color: AppTokens.amber),
            ),
          ],
          const SizedBox(height: 14),
          // Tap-first unit: presets write canonical values; the text
          // field below is the "Other…" escape hatch and always shows
          // the exact stored value (legacy free text never lost).
          Text(
              widget.locale == 'hi' ? 'किसमें लें? (थपथपाएं)' : 'Unit (tap one)',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final u in kUnitPresets)
              ChoiceChip(
                label: Text(unitLabel(u, widget.locale),
                    style: const TextStyle(fontSize: 16)),
                selected: knownUnit(slot.doseUnit) == u,
                onSelected: (_) => widget.onChanged(
                    widget.slot.copyWith(doseUnit: u),
                    '$_base.dose_unit',
                    u),
              ),
          ]),
          const SizedBox(height: 10),
          TextField(
            controller: _unit,
            style: const TextStyle(fontSize: 18),
            decoration:
                const InputDecoration(labelText: 'Other unit (e.g. puff)'),
            onChanged: (v) => widget.onChanged(slot.copyWith(doseUnit: v.trim()),
                '$_base.dose_unit', v.trim()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _route,
            style: const TextStyle(fontSize: 18),
            decoration: const InputDecoration(
                labelText: 'How taken? (oral, injection, topical…)',
                prefixIcon: Icon(Icons.route_outlined)),
            onChanged: (v) => widget.onChanged(
                slot.copyWith(route: v.trim()), '$_base.route', v.trim()),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final v in const ['oral', 'injection', 'topical', 'inhalation'])
              ChoiceChip(
                label: Text(routeLabel(v, widget.locale)),
                selected: slot.route == v,
                onSelected: (_) => widget.onChanged(
                    widget.slot.copyWith(route: v),
                    '$_base.route',
                    routeLabel(v, widget.locale)),
              ),
          ]),
          const SizedBox(height: 12),
          DropdownButtonFormField<MealRelation>(
            initialValue:
                slot.mealRelation == MealRelation.unknown ? null : slot.mealRelation,
            hint: const Text('Food timing (only if reported)'),
            items: const [
              DropdownMenuItem(value: MealRelation.before, child: Text('Before food')),
              DropdownMenuItem(value: MealRelation.after, child: Text('After food')),
              DropdownMenuItem(value: MealRelation.withFood, child: Text('With food')),
              DropdownMenuItem(
                  value: MealRelation.explicitNone,
                  child: Text('No food instruction reported')),
            ],
            onChanged: (v) {
              if (v == null) return;
              widget.onChanged(slot.copyWith(mealRelation: v), '$_base.meal_relation',
                  mealToJson(v));
            },
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: widget.onPickTime,
            icon: const Icon(Icons.alarm_outlined),
            label: Text(slot.alertLocalTime == null
                ? 'Choose alert time'
                : 'Alert at ${slot.alertLocalTime}'),
          ),
          if (missing.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '${widget.locale == 'hi' ? 'इस खुराक के लिए बाकी:' : 'Still needed for this dose:'} ${missing.join(' ')}',
              style: const TextStyle(
                  fontSize: 13.5, height: 1.4, color: AppTokens.amber),
            ),
          ],
        ]),
      ),
    );
  }
}
