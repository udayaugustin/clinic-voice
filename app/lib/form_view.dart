import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'api.dart';
import 'field_pickers.dart';
import 'live_widgets.dart' show SourceTranslationPair;
import 'widgets.dart';

bool isUnresolved(Json i) =>
    i['flagged'] == true && i['review_status'] == 'pending';

String fieldOf(Json i) => (i['field'] ?? i['category'] ?? '') as String;

class ItemCard extends StatelessWidget {
  final Json item;
  final bool readOnly;
  final VoidCallback onAccept, onEdit, onOmit, onSource;
  const ItemCard({
    super.key,
    required this.item,
    required this.readOnly,
    required this.onAccept,
    required this.onEdit,
    required this.onOmit,
    required this.onSource,
  });

  @override
  Widget build(BuildContext context) {
    final details = Json.from(item['details'] ?? {});
    final status = item['review_status'] as String? ?? 'pending';
    final unresolved = isUnresolved(item);
    final omitted = status == 'omitted';
    final text = (item['edited_text'] ?? item['text'] ?? '') as String;
    final isRelative = item['subject'] == 'relative';

    final allergyStatus = details['allergy_status'] as String?;
    final allergyColor = switch (allergyStatus) {
      'present' => Colors.red.shade700,
      'denied' => Colors.green.shade700,
      _ => Colors.blueGrey,
    };

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 250),
      opacity: omitted ? 0.6 : 1,
      child: AppCard(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
        color: unresolved
            ? amberBg
            : (omitted ? const Color(0xFFF3F4F4) : Colors.white),
        borderColor: unresolved ? amber.withValues(alpha: 0.45) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (isRelative || fieldOf(item) == 'allergy')
                  Pill(
                    isRelative
                        ? (item['subject_label'] ?? 'Relative')
                        : 'Patient',
                    color: isRelative ? const Color(0xFF7C3AED) : teal,
                  ),
                if (allergyStatus != null)
                  Pill(allergyStatus.toUpperCase(), color: allergyColor),
                if (item['clinician_added'] == true)
                  const Pill('Added by hand', color: Colors.indigo),
                if (details['provisional'] == true)
                  const Pill(
                    'Checking…',
                    color: Colors.blueGrey,
                    icon: Icons.hourglass_top_rounded,
                  ),
                if (details['verified'] == true)
                  Pill(
                    'verified',
                    color: Colors.green.shade700,
                    icon: Icons.verified_rounded,
                  ),
                _statusPill(status),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              text,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                decoration: omitted ? TextDecoration.lineThrough : null,
                color: omitted ? Colors.grey : null,
              ),
            ),
            ..._detailLines(details),
            if (fieldOf(item) == 'follow_up' &&
                details['interval_text'] != null) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.event, size: 16, color: teal),
                  const SizedBox(width: 6),
                  Text(
                    '"${details['interval_text']}" → ${fmtDate(details['proposed_date'])}',
                    style: const TextStyle(
                      color: teal,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
            if ('${details['verifier_note'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.fact_check_rounded, size: 16, color: amber),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Checker: ${details['verifier_note']}',
                      style: const TextStyle(color: amber, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ],
            if (item['flag_reason'] != null && item['flagged'] == true) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.flag,
                    size: 16,
                    color: unresolved ? amber : Colors.grey,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      item['flag_reason'],
                      style: TextStyle(
                        color: unresolved ? amber : Colors.grey.shade600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (item['original_phrase'] != null) ...[
              const SizedBox(height: 6),
              Text(
                '“${item['original_phrase']}”',
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontStyle: FontStyle.italic,
                  fontSize: 13,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                if (!readOnly) ...[
                  _action(
                    Icons.check_rounded,
                    'Agree',
                    Colors.green.shade700,
                    status == 'accepted',
                    onAccept,
                  ),
                  _action(
                    Icons.edit_rounded,
                    'Edit',
                    Colors.indigo,
                    status == 'edited',
                    onEdit,
                  ),
                  _action(
                    Icons.close_rounded,
                    'Disagree',
                    Colors.red.shade700,
                    status == 'omitted',
                    onOmit,
                  ),
                ],
                const Spacer(),
                if (item['source_turn_id'] != null)
                  IconButton.filledTonal(
                    onPressed: onSource,
                    tooltip: 'View source',
                    icon: const Icon(Icons.graphic_eq_rounded),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _action(
    IconData icon,
    String label,
    Color color,
    bool selected,
    VoidCallback onTap,
  ) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: selected ? color : color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: selected ? Colors.white : color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.white : color,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _statusPill(String status) => switch (status) {
    'accepted' => Pill('AGREED', color: Colors.green.shade700),
    'edited' => const Pill('EDITED', color: Colors.indigo),
    'omitted' => const Pill('DISAGREED', color: Colors.grey),
    _ => const Pill('TO CHECK', color: Colors.blueGrey),
  };

  // Structured details for medicines and vitals, shown as compact chips.
  List<Widget> _detailLines(Json d) {
    final keys = switch (fieldOf(item)) {
      'medication' ||
      'current_medication' => ['dose', 'frequency', 'duration', 'instructions'],
      'vitals' => ['bp', 'temperature', 'pulse', 'weight'],
      'test' => ['condition'],
      'treatment_given' => ['fee_code'],
      _ => const <String>[],
    };
    final chips = [
      for (final k in keys)
        if (d[k] != null && '${d[k]}'.isNotEmpty)
          Pill(
            k == 'bp'
                ? 'BP ${d[k]}'
                : k == 'fee_code'
                ? 'Fee ${d[k]}'
                : k == 'condition'
                ? 'If: ${d[k]}'
                : '${d[k]}',
            color: Colors.blueGrey,
          ),
    ];
    if (chips.isEmpty) return const [];
    return [
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, children: chips),
    ];
  }
}

class SourceSheet extends StatefulWidget {
  final Json item;
  final Json? turn;
  final Future<void> Function() onChanged;
  final bool readOnly;
  const SourceSheet({
    super.key,
    required this.item,
    required this.turn,
    required this.onChanged,
    required this.readOnly,
  });
  @override
  State<SourceSheet> createState() => SourceSheetState();
}

class SourceSheetState extends State<SourceSheet> {
  Json? _turn;
  final _player = AudioPlayer();
  bool _playing = false;
  bool _loadingAudio = false;

  @override
  void initState() {
    super.initState();
    _turn = widget.turn;
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _replay() async {
    if (_playing) {
      await _player.stop();
      setState(() => _playing = false);
      return;
    }
    setState(() => _loadingAudio = true);
    try {
      final bytes = await context.read<Api>().turnAudio(_turn!['id']);
      await _player.play(BytesSource(bytes, mimeType: 'audio/wav'));
      if (mounted) setState(() => _playing = true);
    } catch (e) {
      if (mounted) showError(context, 'Could not play audio: $e');
    } finally {
      if (mounted) setState(() => _loadingAudio = false);
    }
  }

  Future<void> _editTranslation() async {
    final t = _turn!;
    final ctrl = TextEditingController(
      text: t['translation_edited'] ?? t['translation_en'] ?? '',
    );
    final text = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Correct translation'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Original (kept): ${t['original_text']}',
              style: TextStyle(color: Colors.grey.shade700),
            ),
            const SizedBox(height: 10),
            TextField(controller: ctrl, maxLines: 3, autofocus: true),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, ctrl.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    try {
      final updated = await context.read<Api>().patchTurn(t['id'], {
        'translation_edited': text.trim(),
      });
      setState(() => _turn = updated);
      await widget.onChanged();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _turn;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Source',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            if (t == null)
              const Text('Source turn not found.')
            else ...[
              Row(
                children: [
                  SpeakerPill(t['speaker_role']),
                  const SizedBox(width: 8),
                  Text(
                    'Turn #${t['seq']}',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                  if (t['translation_edited'] != null) ...[
                    const SizedBox(width: 8),
                    const Pill('Translation corrected', color: Colors.indigo),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              SourceTranslationPair(
                original: t['original_text'] ?? '',
                translation:
                    t['translation_edited'] ?? t['translation_en'] ?? '',
              ),
              if (widget.item['original_phrase'] != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Extracted phrase',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                Text('“${widget.item['original_phrase']}”'),
                if (widget.item['translation_phrase'] != null)
                  Text('→ ${widget.item['translation_phrase']}'),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  if (t['has_audio'] == true)
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _loadingAudio ? null : _replay,
                        icon: _loadingAudio
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                _playing
                                    ? Icons.stop_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                        label: Text(_playing ? 'Stop' : 'Replay audio'),
                      ),
                    ),
                  if (t['has_audio'] == true && !widget.readOnly)
                    const SizedBox(width: 10),
                  if (!widget.readOnly)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _editTranslation,
                        icon: const Icon(Icons.translate_rounded),
                        label: const Text('Fix translation'),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

typedef FieldDef = (String key, String label, IconData icon);

const intakeFields = <FieldDef>[
  ('name', 'Name', Icons.badge_rounded),
  ('age', 'Age', Icons.cake_rounded),
  ('gender', 'Gender', Icons.wc_rounded),
  ('phone', 'Phone', Icons.call_rounded),
  ('allergy', 'Allergies', Icons.warning_amber_rounded),
  ('current_medication', 'Current medicines', Icons.medication_rounded),
  ('reason', 'Reason for visit', Icons.chat_bubble_outline_rounded),
  ('vitals', 'Vitals', Icons.monitor_heart_rounded),
];

const consultFields = <FieldDef>[
  ('chief_complaint', 'Chief complaint', Icons.record_voice_over_rounded),
  ('examination', 'Examination', Icons.medical_information_rounded),
  ('diagnosis', 'Diagnosis', Icons.psychology_alt_rounded),
  ('treatment_given', 'Treatment given today', Icons.healing_rounded),
  ('medication', 'Medicines', Icons.medication_rounded),
  ('advice', 'Advice & instructions', Icons.tips_and_updates_rounded),
  ('test', 'Tests ordered', Icons.biotech_rounded),
  ('concern', "Patient's other concerns", Icons.sentiment_neutral_rounded),
  ('follow_up', 'Follow-up', Icons.event_repeat_rounded),
];

String fieldLabel(String key) =>
    [
      ...intakeFields,
      ...consultFields,
    ].where((f) => f.$1 == key).map((f) => f.$2).firstOrNull ??
    key;

/// A voice-filled form: flagged items first, then one section per field.
class EncounterFormView extends StatefulWidget {
  final String encounterId;
  final String phase;
  final bool readOnly;
  final bool showIntakeAllergies;
  final Widget Function(Json enc)? header;
  final Widget Function(Json enc, Future<void> Function() reload) bottomBar;

  const EncounterFormView({
    super.key,
    required this.encounterId,
    required this.phase,
    required this.bottomBar,
    this.readOnly = false,
    this.showIntakeAllergies = false,
    this.header,
  });

  @override
  State<EncounterFormView> createState() => _EncounterFormViewState();
}

class _EncounterFormViewState extends State<EncounterFormView> {
  Json? _enc;
  Timer? _poll;

  bool get _filling => _enc != null && isFilling(_enc!);
  bool get _locked => widget.readOnly || _filling;

  List<Json> get _allItems => List<Json>.from(_enc?['items'] ?? const []);
  List<Json> get _turns => List<Json>.from(_enc?['turns'] ?? const []);
  List<FieldDef> get _fields =>
      widget.phase == 'intake' ? intakeFields : consultFields;

  List<Json> get _items => _allItems
      .where(
        (i) =>
            i['phase'] == widget.phase ||
            (widget.showIntakeAllergies &&
                i['phase'] == 'intake' &&
                fieldOf(i) == 'allergy'),
      )
      .toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final e = await context.read<Api>().encounter(widget.encounterId);
      if (!mounted) return;
      setState(() => _enc = e);
      // Provisional items show at once; keep polling until the verified form lands.
      _poll?.cancel();
      if (isFilling(e)) {
        _poll = Timer(const Duration(milliseconds: 1500), _load);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _replaceItem(Json updated) {
    final items = _allItems;
    final idx = items.indexWhere((i) => i['id'] == updated['id']);
    if (idx >= 0) items[idx] = {...items[idx], ...updated};
    setState(() => _enc = {...?_enc, 'items': items});
  }

  Future<void> _decide(
    Json item,
    String status, {
    String? text,
    Json? details,
  }) async {
    try {
      final updated = await context.read<Api>().patchItem(item['id'], {
        'review_status': status,
        'edited_text': ?text,
        'details': ?details,
      });
      _replaceItem(updated);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _edit(Json item) async {
    final field = fieldOf(item);
    final v = await pickFieldValue(
      context,
      field: field,
      label: fieldLabel(field).toLowerCase(),
      item: item,
      visitDate: _enc?['visit_date'] as String?,
    );
    if (v != null) {
      await _decide(item, 'edited', text: v.text, details: v.details);
    }
  }

  Future<void> _add(String field) async {
    final v = await pickFieldValue(
      context,
      field: field,
      label: fieldLabel(field).toLowerCase(),
      visitDate: _enc?['visit_date'] as String?,
    );
    if (v == null || !mounted) return;
    try {
      await context.read<Api>().addItem(widget.encounterId, {
        'field': field,
        'category': field,
        'text': v.text,
        'details': v.details,
      });
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _source(Json item) async {
    final turn = _turns
        .where((t) => t['id'] == item['source_turn_id'])
        .firstOrNull;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => SourceSheet(
        item: item,
        turn: turn,
        onChanged: _load,
        readOnly: _locked,
      ),
    );
  }

  Widget _card(Json i) => ItemCard(
    key: ValueKey('${i['id']}-${i['details']?['provisional'] == true}'),
    item: i,
    readOnly: _locked,
    onAccept: () => _decide(i, 'accepted'),
    onEdit: () => _edit(i),
    onOmit: () => _decide(i, 'omitted'),
    onSource: () => _source(i),
  );

  @override
  Widget build(BuildContext context) {
    final enc = _enc;
    if (enc == null) return const SkeletonList(count: 5);
    final items = _items;
    final unresolved = items.where(isUnresolved).toList();
    final intakeAllergies = widget.showIntakeAllergies
        ? items
              .where(
                (i) =>
                    i['phase'] == 'intake' &&
                    fieldOf(i) == 'allergy' &&
                    !isUnresolved(i),
              )
              .toList()
        : const <Json>[];
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 40),
              children: [
                if (_filling) const _VerifyingStrip(),
                if (widget.header != null) widget.header!(enc),
                if (unresolved.isNotEmpty) ...[
                  SectionHeader(
                    'Needs your decision',
                    icon: Icons.flag_rounded,
                    trailing: Pill('${unresolved.length}', color: amber),
                  ),
                  for (final i in unresolved) _card(i),
                ],
                if (intakeAllergies.isNotEmpty) ...[
                  const SectionHeader(
                    'Allergies from front desk',
                    icon: Icons.warning_amber_rounded,
                  ),
                  for (final i in intakeAllergies) _card(i),
                ],
                for (final (key, label, icon) in _fields)
                  ..._section(key, label, icon, items),
              ],
            ),
          ),
        ),
        widget.bottomBar(enc, _load),
      ],
    );
  }

  List<Widget> _section(
    String key,
    String label,
    IconData icon,
    List<Json> items,
  ) {
    final own = items
        .where(
          (i) =>
              fieldOf(i) == key &&
              i['phase'] == widget.phase &&
              !isUnresolved(i),
        )
        .toList();
    final pinned = items.any(
      (i) => fieldOf(i) == key && i['phase'] == widget.phase,
    );
    return [
      SectionHeader(
        label,
        icon: icon,
        trailing: _locked
            ? null
            : IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Add',
                onPressed: () => _add(key),
                icon: const Icon(Icons.add_circle_outline_rounded, size: 22),
              ),
      ),
      if (own.isEmpty && !pinned)
        AppCard(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          color: const Color(0xFFF7F9F9),
          onTap: _locked ? null : () => _add(key),
          child: Row(
            children: [
              Text(
                'Not mentioned',
                style: TextStyle(
                  color: Colors.grey.shade500,
                  fontStyle: FontStyle.italic,
                ),
              ),
              const Spacer(),
              if (!_locked)
                Text(
                  'Add',
                  style: TextStyle(
                    color: tealLight,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ),
      for (final i in own) _card(i),
    ];
  }
}

/// Shown while provisional items are being checked against the transcript.
class _VerifyingStrip extends StatelessWidget {
  const _VerifyingStrip();

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
    decoration: BoxDecoration(
      color: const Color(0xFFE8F4F2),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.fact_check_rounded, size: 18, color: teal),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Verifying with the transcript…',
                style: TextStyle(fontWeight: FontWeight.w700, color: teal),
              ),
            ),
            Text(
              'You can start reading',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: const LinearProgressIndicator(minHeight: 4),
        ),
      ],
    ),
  );
}
