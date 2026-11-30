import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api.dart';
import '../../field_pickers.dart';
import '../../form_view.dart';
import '../../widgets.dart';

class SignScreen extends StatefulWidget {
  final Json encounter;
  const SignScreen({super.key, required this.encounter});
  @override
  State<SignScreen> createState() => _SignScreenState();
}

class _SignScreenState extends State<SignScreen> {
  bool _simulateFailure = false;
  bool _busy = false;
  Json? _result;

  Future<void> _approve() async {
    setState(() => _busy = true);
    try {
      final r = await context.read<Api>().approve(
        widget.encounter['id'],
        _simulateFailure,
      );
      setState(() => _result = r);
      HapticFeedback.heavyImpact();
      final failed = List<Json>.from(
        r['actions'] ?? const [],
      ).where((a) => a['status'] != 'done').length;
      if (mounted) {
        await showSuccess(
          context,
          'Note signed',
          failed == 0
              ? 'Record, follow-up and billing created'
              : '$failed action pending — retry below',
        );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retry(Json action) async {
    final api = context.read<Api>();
    try {
      final a = await api.retryAction(action['id']);
      final r = await api.encounter(widget.encounter['id']);
      setState(() => _result = r);
      HapticFeedback.mediumImpact();
      if (mounted && a['status'] == 'done') {
        await showSuccess(
          context,
          'Retry succeeded',
          'Exactly one copy created',
        );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _addFollowUp(Json enc) async {
    final api = context.read<Api>();
    final v = await pickFieldValue(
      context,
      field: 'follow_up',
      label: 'follow-up',
      visitDate: enc['visit_date'] as String?,
    );
    if (v == null || !mounted) return;
    try {
      await api.addItem(enc['id'], {
        'field': 'follow_up',
        'category': 'follow_up',
        'text': v.text,
        'details': v.details,
      });
      final r = await api.encounter(enc['id']);
      setState(() => _result = r);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enc = _result ?? widget.encounter;
    final patient = Json.from(enc['patient'] ?? {});
    final items = List<Json>.from(enc['items'] ?? const [])
        .where(
          (i) =>
              i['phase'] == 'consult' ||
              (i['phase'] == 'intake' && fieldOf(i) == 'allergy'),
        )
        .toList();
    final order = ['allergy', ...consultFields.map((f) => f.$1)];
    int rank(Json i) {
      final r = order.indexOf(fieldOf(i));
      return r < 0 ? order.length : r;
    }

    final kept = items.where((i) => i['review_status'] != 'omitted').toList()
      ..sort((a, b) => rank(a).compareTo(rank(b)));
    final noFollowUp = !kept.any((i) => fieldOf(i) == 'follow_up');
    final edited = items.where((i) => i['review_status'] == 'edited').length;
    final omitted = items
        .where((i) => i['review_status'] == 'omitted')
        .toList();
    final pendingFlagged = items
        .where((i) => i['review_status'] == 'pending' && i['flagged'] == true)
        .length;
    final pendingUnflagged = items
        .where((i) => i['review_status'] == 'pending' && i['flagged'] != true)
        .length;
    final actions = List<Json>.from(enc['actions'] ?? const []);
    final signed = enc['status'] == 'signed';

    return Scaffold(
      appBar: AppBar(title: Text(signed ? 'Approved' : 'Complete visit')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [teal, tealLight]),
              borderRadius: BorderRadius.circular(22),
              boxShadow: softShadow,
            ),
            child: Row(
              children: [
                Hero(
                  tag: 'patient-${patient['id']}',
                  child: Initials(
                    patient['name'] ?? '',
                    size: 54,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        signed ? 'SIGNED NOTE' : 'SIGNING FOR',
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.w800,
                          color: Colors.white.withValues(alpha: 0.75),
                        ),
                      ),
                      Text(
                        patient['name'] ?? '',
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        patientFacts(Json.from(patient)),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                      Text(
                        'Visit ${fmtDate(enc['visit_date'])} · Dr. Meena Raman',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SectionHeader(
            'Final note · ${kept.length} items',
            trailing: Text(
              '$edited edited · ${omitted.length} disagreed',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final (n, i) in kept.indexed) ...[
                  if (n > 0 && fieldOf(kept[n - 1]) != fieldOf(i))
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: Colors.grey.shade200,
                    ),
                  _NoteRow(
                    item: i,
                    showHeader: n == 0 || fieldOf(kept[n - 1]) != fieldOf(i),
                  ),
                ],
                if (noFollowUp && !signed) ...[
                  Divider(height: 1, color: Colors.grey.shade200),
                  ListTile(
                    leading: const Icon(
                      Icons.event_repeat_rounded,
                      color: amber,
                    ),
                    title: const Text(
                      'No follow-up date was said',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Add one if the patient should return',
                    ),
                    trailing: TextButton(
                      onPressed: () => _addFollowUp(enc),
                      child: const Text('Add date'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (omitted.isNotEmpty) ...[
            const SectionHeader('Disagreed — left out'),
            for (final i in omitted)
              ListTile(
                dense: true,
                leading: const Icon(Icons.block, color: Colors.grey, size: 20),
                title: Text(
                  (i['text'] ?? '') as String,
                  style: const TextStyle(
                    decoration: TextDecoration.lineThrough,
                    color: Colors.grey,
                  ),
                ),
              ),
          ],
          if (!signed) ...[
            if (pendingFlagged > 0)
              AppCard(
                margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                color: amberBg,
                borderColor: amber.withValues(alpha: 0.4),
                child: Row(
                  children: [
                    const Icon(Icons.flag_rounded, color: amber),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '$pendingFlagged flagged item(s) still need a decision. Go back to resolve them.',
                        style: const TextStyle(
                          color: amber,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (pendingUnflagged > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  '$pendingUnflagged unflagged item(s) will be accepted as drafted.',
                  style: TextStyle(color: Colors.grey.shade700),
                ),
              ),
            const SizedBox(height: 8),
            SwitchListTile(
              value: _simulateFailure,
              onChanged: (v) => setState(() => _simulateFailure = v),
              title: const Text(
                'Demo: simulate billing failure',
                style: TextStyle(fontSize: 14),
              ),
              dense: true,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: PrimaryButton(
                label: 'Complete & sign visit',
                icon: Icons.draw_rounded,
                busy: _busy,
                onPressed: pendingFlagged > 0 ? null : _approve,
              ),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SectionHeader('What approval created'),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  for (final a in actions)
                    ActionStatusTile(a, onRetry: () => _retry(a)),
                ],
              ),
            ),
            if (signed)
              Padding(
                padding: const EdgeInsets.all(16),
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _approve,
                  icon: const Icon(Icons.replay),
                  label: const Text('Approve again (idempotency check)'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _NoteRow extends StatelessWidget {
  final Json item;
  final bool showHeader;
  const _NoteRow({required this.item, this.showHeader = true});

  @override
  Widget build(BuildContext context) {
    final i = item;
    final d = Json.from(i['details'] ?? {});
    final status = i['review_status'] as String? ?? 'pending';
    final cat = fieldOf(i);
    final isRelative = i['subject'] == 'relative';
    final def = [
      ...intakeFields,
      ...consultFields,
    ].where((f) => f.$1 == cat).firstOrNull;
    final catLabel = def?.$2 ?? 'Note';
    final catIcon = def?.$3 ?? Icons.notes_rounded;
    final allergyStatus = d['allergy_status'] as String?;
    final allergyColor = switch (allergyStatus) {
      'present' => Colors.red.shade700,
      'denied' => Colors.green.shade700,
      _ => Colors.blueGrey,
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(16, showHeader ? 12 : 2, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          showHeader
              ? Icon(catIcon, size: 20, color: teal)
              : const SizedBox(width: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showHeader) ...[
                  Text(
                    catLabel.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10.5,
                      letterSpacing: 1,
                      fontWeight: FontWeight.w800,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  (i['edited_text'] ?? i['text'] ?? '') as String,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (cat == 'allergy') ...[
                      Pill(
                        isRelative
                            ? (i['subject_label'] ?? 'Relative')
                            : 'Patient',
                        color: isRelative ? const Color(0xFF8B5CF6) : tealLight,
                      ),
                      if (allergyStatus != null)
                        Pill(allergyStatus.toUpperCase(), color: allergyColor),
                    ] else if (isRelative)
                      Pill(
                        i['subject_label'] ?? 'Relative',
                        color: const Color(0xFF8B5CF6),
                      ),
                    if (cat == 'follow_up' && d['interval_text'] != null)
                      Pill(
                        '${d['interval_text']} → ${fmtDate(d['proposed_date'])}',
                        icon: Icons.event_rounded,
                      ),
                    if (cat == 'treatment_given' && d['fee_code'] != null)
                      Pill(
                        'Fee ${d['fee_code']}',
                        color: accent,
                        icon: Icons.receipt_long_rounded,
                      ),
                    if (cat == 'test')
                      const Pill('No charge', color: Colors.blueGrey),
                    if (cat == 'medication')
                      for (final k in ['dose', 'frequency', 'duration'])
                        if (d[k] != null && '${d[k]}'.isNotEmpty)
                          Pill('${d[k]}', color: const Color(0xFF2563EB)),
                    switch (status) {
                      'edited' => const Pill(
                        'Edited',
                        color: Colors.indigo,
                        icon: Icons.edit_rounded,
                      ),
                      'pending' => const Pill(
                        'Agreed on sign',
                        color: Colors.blueGrey,
                      ),
                      _ => Pill(
                        'Agreed',
                        color: Colors.green.shade700,
                        icon: Icons.check_rounded,
                      ),
                    },
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
