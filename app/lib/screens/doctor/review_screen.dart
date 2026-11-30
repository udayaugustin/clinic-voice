import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api.dart';
import '../../form_view.dart';
import '../../widgets.dart';
import 'consult_screens.dart' show IntakeSummaryCard;
import 'sign_screen.dart';

/// Doctor checks the voice-filled consultation note, then signs.
class ReviewScreen extends StatefulWidget {
  final String encounterId;
  const ReviewScreen({super.key, required this.encounterId});
  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  bool _agreeing = false;
  Key _formKey = UniqueKey();

  bool _inScope(Json i) =>
      i['phase'] == 'consult' ||
      (i['phase'] == 'intake' && fieldOf(i) == 'allergy');

  Future<void> _agreeAll(Json enc, Future<void> Function() reload) async {
    final api = context.read<Api>();
    final pending = List<Json>.from(enc['items'] ?? const [])
        .where(
          (i) =>
              _inScope(i) &&
              i['review_status'] == 'pending' &&
              i['flagged'] != true,
        )
        .toList();
    if (pending.isEmpty) return;
    setState(() => _agreeing = true);
    HapticFeedback.mediumImpact();
    try {
      await Future.wait(
        pending.map(
          (i) => api.patchItem(i['id'], {'review_status': 'accepted'}),
        ),
      );
      await reload();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _agreeing = false);
    }
  }

  Future<void> _sign(Json enc) async {
    final full = await context.read<Api>().encounter(enc['id']);
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => SignScreen(encounter: full)));
    if (mounted) setState(() => _formKey = UniqueKey());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Check consultation note'),
      actions: [ModeBadge(context.watch<Api>())],
    ),
    body: EncounterFormView(
      key: _formKey,
      encounterId: widget.encounterId,
      phase: 'consult',
      showIntakeAllergies: true,
      header: (enc) => IntakeSummaryCard(enc, compact: true),
      bottomBar: (enc, reload) {
        final items = List<Json>.from(
          enc['items'] ?? const [],
        ).where(_inScope).toList();
        final flagged = items.where(isUnresolved).length;
        final pending = items
            .where(
              (i) => i['review_status'] == 'pending' && i['flagged'] != true,
            )
            .length;
        final signed = enc['status'] == 'signed';
        final filling = isFilling(enc);
        return Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: softShadow,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!signed && !filling && pending > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: _agreeing
                            ? null
                            : () => _agreeAll(enc, reload),
                        icon: const Icon(Icons.done_all_rounded),
                        label: Text('Agree to all remaining ($pending)'),
                      ),
                    ),
                  ),
                PrimaryButton(
                  label: signed
                      ? 'View signed note'
                      : filling
                      ? 'Verifying with the transcript…'
                      : flagged > 0
                      ? 'Decide $flagged flagged item(s) to complete'
                      : 'Complete visit',
                  icon: signed
                      ? Icons.verified_rounded
                      : Icons.task_alt_rounded,
                  color: (flagged > 0 || filling) && !signed
                      ? Colors.grey
                      : teal,
                  onPressed: (flagged > 0 || filling) && !signed
                      ? null
                      : () => _sign(enc),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
