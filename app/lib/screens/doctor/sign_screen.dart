import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api.dart';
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

  @override
  Widget build(BuildContext context) {
    final enc = _result ?? widget.encounter;
    final patient = Json.from(enc['patient'] ?? {});
    final items = List<Json>.from(enc['items'] ?? const []);
    final kept = items.where((i) => i['review_status'] != 'omitted').toList();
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
      appBar: AppBar(title: Text(signed ? 'Approved' : 'Sign visit note')),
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
                        'DOB ${fmtDate(patient['dob'])} · MRN ${patient['mrn'] ?? '—'}',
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
              '$edited edited · ${omitted.length} omitted',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final (n, i) in kept.indexed) ...[
                  if (n > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: Colors.grey.shade200,
                    ),
                  _NoteRow(item: i),
                ],
              ],
            ),
          ),
          if (omitted.isNotEmpty) ...[
            const SectionHeader('Omitted'),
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
                label: 'Sign & approve',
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
  const _NoteRow({required this.item});

  @override
  Widget build(BuildContext context) {
    final i = item;
    final d = Json.from(i['details'] ?? {});
    final status = i['review_status'] as String? ?? 'pending';
    final cat = i['category'] as String?;
    final isRelative = i['subject'] == 'relative';
    final (catLabel, catIcon) = switch (cat) {
      'allergy' => ('Allergy', Icons.warning_amber_rounded),
      'treatment_given' => ('Treatment given', Icons.healing_rounded),
      'test' => ('Test requested', Icons.biotech_rounded),
      'follow_up' => ('Follow-up', Icons.event_rounded),
      'symptom' => ('Symptom', Icons.sick_rounded),
      'assessment' => ('Assessment', Icons.psychology_rounded),
      _ => ('Summary', Icons.notes_rounded),
    };
    final allergyStatus = d['allergy_status'] as String?;
    final allergyColor = switch (allergyStatus) {
      'present' => Colors.red.shade700,
      'denied' => Colors.green.shade700,
      _ => Colors.blueGrey,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(catIcon, size: 20, color: teal),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                    switch (status) {
                      'edited' => const Pill(
                        'Edited',
                        color: Colors.indigo,
                        icon: Icons.edit_rounded,
                      ),
                      'pending' => const Pill(
                        'Accepted on sign',
                        color: Colors.blueGrey,
                      ),
                      _ => Pill(
                        'Accepted',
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
