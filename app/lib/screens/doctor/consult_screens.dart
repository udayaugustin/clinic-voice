import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api.dart';
import '../../form_view.dart';
import '../../live_capture_screen.dart';
import '../../widgets.dart';
import 'review_screen.dart';

String _val(Json i) => (i['edited_text'] ?? i['text'] ?? '') as String;

/// What the front desk captured: allergies, reason, vitals, current medicines.
class IntakeSummaryCard extends StatelessWidget {
  final Json enc;
  final bool compact;
  const IntakeSummaryCard(this.enc, {super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final p = enc['patient'] is Map
        ? Json.from(enc['patient'])
        : <String, dynamic>{};
    final intake = List<Json>.from(enc['items'] ?? const [])
        .where((i) => i['phase'] == 'intake' && i['review_status'] != 'omitted')
        .toList();
    List<Json> f(String k) => intake.where((i) => fieldOf(i) == k).toList();
    final allergies = f('allergy');
    final reason = f('reason');
    final meds = f('current_medication');
    final vitals = f('vitals');
    final vitalsDetails = vitals.isEmpty
        ? <String, dynamic>{}
        : Json.from(vitals.first['details'] ?? {});

    return AppCard(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Initials((p['name'] ?? '?') as String, size: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (p['name'] ?? 'Patient') as String,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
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
            ],
          ),
          if (reason.isNotEmpty) ...[
            const SizedBox(height: 14),
            _label('Came for'),
            Text(
              reason.map(_val).join(' · '),
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          _label('Allergies'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: allergies.isEmpty
                ? [const Pill('Not asked', color: Colors.blueGrey)]
                : [
                    for (final a in allergies)
                      Pill(
                        _allergyText(a),
                        color: _allergyColor(a),
                        icon: Icons.warning_amber_rounded,
                      ),
                  ],
          ),
          if (vitalsDetails.isNotEmpty && !compact) ...[
            const SizedBox(height: 12),
            _label('Vitals'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in vitalsDetails.entries)
                  if (e.value != null && '${e.value}'.isNotEmpty)
                    Pill(
                      '${_vitalName(e.key)} ${e.value}',
                      color: const Color(0xFF2563EB),
                    ),
              ],
            ),
          ],
          if (meds.isNotEmpty && !compact) ...[
            const SizedBox(height: 12),
            _label('Already taking'),
            Text(meds.map(_val).join(', ')),
          ],
        ],
      ),
    );
  }

  static String _vitalName(String k) => switch (k) {
    'bp' => 'BP',
    'temperature' => 'Temp',
    'weight' => 'Weight',
    'pulse' => 'Pulse',
    _ => k,
  };

  static String _allergyText(Json a) {
    final d = Json.from(a['details'] ?? {});
    final who = a['subject'] == 'relative' ? ' (relative)' : '';
    return switch (d['allergy_status']) {
      'unknown' => 'Unknown$who',
      'denied' => 'None known$who',
      _ when _val(a).toLowerCase().contains('relative') => _val(a),
      _ => '${_val(a)}$who',
    };
  }

  static Color _allergyColor(Json a) {
    final d = Json.from(a['details'] ?? {});
    if (a['subject'] == 'relative') return const Color(0xFF7C3AED);
    return switch (d['allergy_status']) {
      'present' => Colors.red.shade700,
      'denied' => Colors.green.shade700,
      _ => amber,
    };
  }

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      t.toUpperCase(),
      style: TextStyle(
        fontSize: 11,
        letterSpacing: 1.1,
        fontWeight: FontWeight.w800,
        color: Colors.grey.shade600,
      ),
    ),
  );
}

Widget consultCapture(Json enc) => LiveCaptureScreen(
  encounterId: enc['id'],
  phase: 'consult',
  title: 'Consultation',
  language: (enc['language'] ?? 'ta-IN') as String,
  header: IntakeSummaryCard(enc, compact: true),
  hint:
      'Tap Start and consult as usual. Complaint, findings, medicines, tests '
      'and follow-up are picked up automatically.',
  overlayTitle: 'Filling the consultation note',
  overlayDone: 'Note ready to check',
  initialTurns: List<Json>.from(enc['turns'] ?? const []),
  onFinish: (api) => api.consultFinish(enc['id']),
  next: (e) => ReviewScreen(encounterId: e['id']),
);

/// Patient summary from the front desk with one big action: start consulting.
class ConsultStartScreen extends StatefulWidget {
  final String encounterId;
  const ConsultStartScreen({super.key, required this.encounterId});
  @override
  State<ConsultStartScreen> createState() => _ConsultStartScreenState();
}

class _ConsultStartScreenState extends State<ConsultStartScreen> {
  Json? _enc;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    context
        .read<Api>()
        .encounter(widget.encounterId)
        .then(
          (e) {
            if (mounted) setState(() => _enc = e);
          },
          onError: (Object e) {
            if (mounted) showError(context, e);
          },
        );
  }

  Future<void> _start() async {
    setState(() => _starting = true);
    HapticFeedback.heavyImpact();
    try {
      final api = context.read<Api>();
      if (_enc!['status'] == 'waiting') {
        await api.consultStart(widget.encounterId);
      }
      final enc = await api.encounter(widget.encounterId);
      if (!mounted) return;
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => consultCapture(enc)));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enc = _enc;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Next patient'),
        actions: [ModeBadge(context.watch<Api>())],
      ),
      body: enc == null
          ? const SkeletonList(count: 3)
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      IntakeSummaryCard(enc),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
                        child: Text(
                          'When you start, the conversation is recorded and '
                          'turned into a note you can check before signing.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: PrimaryButton(
                      label: enc['status'] == 'consulting'
                          ? 'Continue consultation'
                          : 'Start consultation',
                      icon: Icons.mic_rounded,
                      busy: _starting,
                      onPressed: _start,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
