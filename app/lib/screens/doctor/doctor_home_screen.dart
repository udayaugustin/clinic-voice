import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api.dart';
import '../../widgets.dart';
import 'consult_screens.dart';
import 'review_screen.dart';
import 'sign_screen.dart';

class DoctorHomeScreen extends StatefulWidget {
  const DoctorHomeScreen({super.key});
  @override
  State<DoctorHomeScreen> createState() => _DoctorHomeScreenState();
}

class _DoctorHomeScreenState extends State<DoctorHomeScreen> {
  List<Json>? _all;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await context.read<Api>().encounters();
      if (mounted) setState(() => _all = all);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _open(Json e) async {
    HapticFeedback.selectionClick();
    final nav = Navigator.of(context);
    switch (e['status']) {
      case 'waiting' || 'consulting':
        await nav.push(
          MaterialPageRoute(
            builder: (_) => ConsultStartScreen(encounterId: e['id']),
          ),
        );
      case 'signed':
        final full = await context.read<Api>().encounter(e['id']);
        await nav.push(
          MaterialPageRoute(builder: (_) => SignScreen(encounter: full)),
        );
      default:
        await nav.push(
          MaterialPageRoute(builder: (_) => ReviewScreen(encounterId: e['id'])),
        );
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final api = context.watch<Api>();
    final all = _all;
    List<Json> by(Set<String> s) =>
        (all ?? const <Json>[]).where((e) => s.contains(e['status'])).toList();
    final waiting = by({'waiting', 'consulting'});
    final review = by({'review'});
    final signed = by({'signed'});
    return Scaffold(
      appBar: AppBar(
        title: const Text('My patients'),
        actions: [ModeBadge(api)],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: all == null
            ? const SkeletonList()
            : ListView(
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  SectionHeader(
                    'Waiting',
                    icon: Icons.chair_rounded,
                    trailing: Pill(
                      '${waiting.length}',
                      color: const Color(0xFF2563EB),
                    ),
                  ),
                  if (waiting.isEmpty) _empty('No one waiting right now'),
                  for (final e in waiting) _waitingTile(e),
                  SectionHeader(
                    'To check & sign',
                    icon: Icons.fact_check_rounded,
                    trailing: Pill('${review.length}', color: amber),
                  ),
                  if (review.isEmpty) _empty('Nothing to sign'),
                  for (final e in review) _reviewTile(e),
                  SectionHeader(
                    'Signed today',
                    icon: Icons.verified_rounded,
                    trailing: Pill(
                      '${signed.length}',
                      color: Colors.green.shade700,
                    ),
                  ),
                  for (final e in signed) _signedTile(e),
                ],
              ),
      ),
    );
  }

  Widget _empty(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
    child: Text(t, style: TextStyle(color: Colors.grey.shade500)),
  );

  Json _patient(Json e) =>
      e['patient'] is Map ? Json.from(e['patient']) : <String, dynamic>{};

  List<(String, Color)> _allergyChips(Json e) {
    final a = e['allergy_summary'];
    if (a is! List) return const [];
    return [
      for (final x in a)
        if (x is Map)
          (
            switch (x['status']) {
              'unknown' =>
                'Allergies unknown${x['subject'] == 'relative' ? ' (relative)' : ''}',
              'denied' => 'No known allergies',
              _ => '${x['text'] ?? 'Allergy'}',
            },
            x['subject'] == 'relative'
                ? const Color(0xFF7C3AED)
                : switch (x['status']) {
                    'present' => Colors.red.shade700,
                    'denied' => Colors.green.shade700,
                    _ => amber,
                  },
          )
        else
          ('$x', Colors.red.shade700),
    ];
  }

  List<String> _vitalChips(Json e) {
    final v = e['vitals'];
    if (v is! Map) return const [];
    return [
      for (final k in ['bp', 'temperature', 'pulse', 'weight'])
        if (v[k] != null && '${v[k]}'.isNotEmpty)
          '${k == 'bp'
              ? 'BP'
              : k == 'temperature'
              ? 'Temp'
              : k[0].toUpperCase() + k.substring(1)} ${v[k]}',
    ];
  }

  Widget _waitingTile(Json e) {
    final p = _patient(e);
    final allergies = _allergyChips(e);
    final withDoctor = e['status'] == 'consulting';
    return AppCard(
      onTap: () => _open(e),
      borderColor: withDoctor ? Colors.red.shade200 : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Initials((p['name'] ?? '?') as String),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (p['name'] ?? 'Patient') as String,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      patientFacts(p),
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              withDoctor
                  ? Pill('In progress', color: Colors.red.shade600)
                  : const Icon(Icons.chevron_right_rounded),
            ],
          ),
          if (e['reason'] != null) ...[
            const SizedBox(height: 10),
            Text(
              '${e['reason']}',
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (_vitalChips(e).isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final v in _vitalChips(e))
                  Pill(v, color: const Color(0xFF2563EB)),
              ],
            ),
          ],
          if (allergies.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (text, color) in allergies)
                  Pill(text, color: color, icon: Icons.warning_amber_rounded),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _reviewTile(Json e) {
    final p = _patient(e);
    final flagged = (e['flagged_count'] ?? 0) as int;
    return AppCard(
      onTap: () => _open(e),
      child: Row(
        children: [
          Initials((p['name'] ?? '?') as String),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (p['name'] ?? 'Patient') as String,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                Text(
                  '${e['item_count'] ?? 0} items to check',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
              ],
            ),
          ),
          if (flagged > 0)
            Pill('$flagged to decide', color: amber, icon: Icons.flag_rounded)
          else
            Pill('Ready to sign', color: Colors.green.shade700),
        ],
      ),
    );
  }

  Widget _signedTile(Json e) {
    final p = _patient(e);
    return AppCard(
      onTap: () => _open(e),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Initials((p['name'] ?? '?') as String, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              (p['name'] ?? 'Patient') as String,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Icon(Icons.verified_rounded, color: Colors.green.shade700),
        ],
      ),
    );
  }
}
