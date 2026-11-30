import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api.dart';
import '../../widgets.dart';
import '../assistant/capture_screen.dart' show SourceTranslationPair;
import 'sign_screen.dart';

const _sections = <(String, List<String>)>[
  ('Visit summary', ['summary', 'symptom', 'assessment']),
  ('Allergies', ['allergy']),
  ('Treatment given', ['treatment_given']),
  ('Tests requested', ['test']),
  ('Follow-up', ['follow_up']),
];

bool isUnresolved(Json i) =>
    i['flagged'] == true && i['review_status'] == 'pending';

class ReviewScreen extends StatefulWidget {
  final String encounterId;
  const ReviewScreen({super.key, required this.encounterId});
  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  Json? _enc;

  List<Json> get _items => List<Json>.from(_enc?['items'] ?? const []);
  List<Json> get _turns => List<Json>.from(_enc?['turns'] ?? const []);
  bool get _signed => _enc?['status'] == 'signed';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final e = await context.read<Api>().encounter(widget.encounterId);
      if (mounted) setState(() => _enc = e);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _replaceItem(Json updated) {
    final items = _items;
    final idx = items.indexWhere((i) => i['id'] == updated['id']);
    if (idx >= 0) items[idx] = updated;
    setState(() => _enc = {...?_enc, 'items': items});
  }

  Future<void> _decide(Json item, String status, {String? text}) async {
    try {
      final updated = await context.read<Api>().patchItem(item['id'], {
        'review_status': status,
        'edited_text': ?text,
      });
      _replaceItem(updated);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _edit(Json item) async {
    final ctrl = TextEditingController(
      text: item['edited_text'] ?? item['text'],
    );
    final text = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Edit item'),
        content: TextField(controller: ctrl, maxLines: 4, autofocus: true),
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
    if (text != null && text.trim().isNotEmpty) {
      await _decide(item, 'edited', text: text.trim());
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
      builder: (_) => _SourceSheet(
        item: item,
        turn: turn,
        onChanged: _load,
        readOnly: _signed,
      ),
    );
  }

  Future<void> _addItem() async {
    final added = await showDialog<Json>(
      context: context,
      builder: (_) => const _AddItemDialog(),
    );
    if (added == null || !mounted) return;
    try {
      await context.read<Api>().addItem(widget.encounterId, added);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _sign() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => SignScreen(encounter: _enc!)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final api = context.watch<Api>();
    final enc = _enc;
    if (enc == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Doctor review')),
        body: const SkeletonList(count: 5),
      );
    }
    final items = _items;
    final unresolved = items.where(isUnresolved).toList();
    final rest = items.where((i) => !isUnresolved(i)).toList();
    final manual = enc['manual_note'] as String?;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Doctor review'),
        actions: [ModeBadge(api)],
      ),
      floatingActionButton: _signed
          ? null
          : FloatingActionButton.small(
              onPressed: _addItem,
              tooltip: 'Add item',
              child: const Icon(Icons.add),
            ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 160),
          children: [
            PatientHeader(
              Json.from(enc['patient'] ?? {}),
              visitDate: enc['visit_date'],
            ),
            if (_signed)
              Card(
                color: Colors.green.shade50,
                margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: ListTile(
                  leading: Icon(Icons.verified, color: Colors.green.shade700),
                  title: const Text('Signed'),
                  subtitle: Text(
                    '${enc['signed_by']?['name'] ?? ''} · ${enc['signed_at'] ?? ''}',
                  ),
                ),
              ),
            if (manual != null && manual.isNotEmpty) ...[
              const SectionHeader('Manual note (no recording)'),
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(manual),
                ),
              ),
            ],
            if (unresolved.isNotEmpty) ...[
              SectionHeader(
                'Needs your decision',
                trailing: Pill('${unresolved.length}', color: amber),
              ),
              for (final i in unresolved) _row(i),
            ],
            for (final (title, cats) in _sections) ...[
              if (rest.any((i) => cats.contains(i['category']))) ...[
                SectionHeader(title),
                for (final i in rest.where((i) => cats.contains(i['category'])))
                  _row(i),
              ],
            ],
            if (items.isEmpty && (manual == null || manual.isEmpty))
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No draft items.'),
              ),
          ],
        ),
      ),
      bottomNavigationBar: _signed
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: PrimaryButton(
                  onPressed: unresolved.isEmpty ? _sign : null,
                  icon: unresolved.isEmpty
                      ? Icons.draw_rounded
                      : Icons.flag_rounded,
                  label: unresolved.isEmpty
                      ? 'Review & sign'
                      : 'Resolve ${unresolved.length} flagged item${unresolved.length == 1 ? '' : 's'} to sign',
                ),
              ),
            ),
    );
  }

  Widget _row(Json item) => ItemCard(
    item: item,
    readOnly: _signed,
    onAccept: () => _decide(item, 'accepted'),
    onEdit: () => _edit(item),
    onOmit: () => _decide(item, 'omitted'),
    onSource: () => _source(item),
  );
}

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
                Pill(
                  isRelative
                      ? (item['subject_label'] ?? 'Relative')
                      : 'Patient',
                  color: isRelative ? const Color(0xFF7C3AED) : teal,
                ),
                if (allergyStatus != null)
                  Pill(allergyStatus.toUpperCase(), color: allergyColor),
                if (item['clinician_added'] == true)
                  const Pill('Added by doctor', color: Colors.indigo),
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
            if (item['category'] == 'follow_up' &&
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
                    'Accept',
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
                    Icons.block_rounded,
                    'Omit',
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
    'accepted' => Pill('ACCEPTED', color: Colors.green.shade700),
    'edited' => const Pill('EDITED', color: Colors.indigo),
    'omitted' => const Pill('OMITTED', color: Colors.grey),
    _ => const Pill('PENDING', color: Colors.blueGrey),
  };
}

class _SourceSheet extends StatefulWidget {
  final Json item;
  final Json? turn;
  final Future<void> Function() onChanged;
  final bool readOnly;
  const _SourceSheet({
    required this.item,
    required this.turn,
    required this.onChanged,
    required this.readOnly,
  });
  @override
  State<_SourceSheet> createState() => _SourceSheetState();
}

class _SourceSheetState extends State<_SourceSheet> {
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

class _AddItemDialog extends StatefulWidget {
  const _AddItemDialog();
  @override
  State<_AddItemDialog> createState() => _AddItemDialogState();
}

class _AddItemDialogState extends State<_AddItemDialog> {
  String _category = 'summary';
  final _text = TextEditingController();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add clinician item'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _category,
          items: const [
            DropdownMenuItem(value: 'summary', child: Text('Visit summary')),
            DropdownMenuItem(value: 'assessment', child: Text('Assessment')),
            DropdownMenuItem(value: 'allergy', child: Text('Allergy')),
            DropdownMenuItem(
              value: 'treatment_given',
              child: Text('Treatment given'),
            ),
            DropdownMenuItem(value: 'test', child: Text('Test')),
            DropdownMenuItem(value: 'follow_up', child: Text('Follow-up')),
          ],
          onChanged: (v) => setState(() => _category = v ?? 'summary'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _text,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'Item text'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, {
          'category': _category,
          'text': _text.text.trim(),
          'subject': 'patient',
        }),
        child: const Text('Add'),
      ),
    ],
  );
}
