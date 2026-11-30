import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api.dart';
import '../../widgets.dart';
import 'review_screen.dart';
import 'sign_screen.dart';

class DoctorHomeScreen extends StatefulWidget {
  const DoctorHomeScreen({super.key});
  @override
  State<DoctorHomeScreen> createState() => _DoctorHomeScreenState();
}

class _DoctorHomeScreenState extends State<DoctorHomeScreen> {
  List<Json> _review = [];
  List<Json> _signed = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = context.read<Api>();
    try {
      final all = await api.encounters();
      final r = all.where((e) => e['status'] == 'review').toList();
      final s = all.where((e) => e['status'] == 'signed').toList();
      if (mounted) {
        setState(() {
          _review = r;
          _signed = s;
        });
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(Json e) async {
    final nav = Navigator.of(context);
    if (e['status'] == 'signed') {
      try {
        final full = await context.read<Api>().encounter(e['id']);
        await nav.push(
          MaterialPageRoute(builder: (_) => SignScreen(encounter: full)),
        );
      } catch (err) {
        if (mounted) showError(context, err);
      }
    } else {
      await nav.push(
        MaterialPageRoute(builder: (_) => ReviewScreen(encounterId: e['id'])),
      );
    }
    _load();
  }

  Widget _tile(Json e, {required bool signed}) {
    final flagged = (e['flagged_count'] ?? 0) as int;
    final patient = Json.from(e['patient'] ?? {});
    return AppCard(
      onTap: () => _open(e),
      child: Row(
        children: [
          Initials(patient['name'] ?? ''),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  patient['name'] ?? '',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Visit ${fmtDate(e['visit_date'])} · ${e['item_count'] ?? 0} items',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
              ],
            ),
          ),
          signed
              ? Pill(
                  'SIGNED',
                  color: Colors.green.shade700,
                  icon: Icons.verified_rounded,
                )
              : flagged > 0
              ? Pill(
                  '$flagged to resolve',
                  color: amber,
                  icon: Icons.flag_rounded,
                )
              : const Pill('READY', icon: Icons.check_rounded),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final api = context.watch<Api>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Visits to review'),
        actions: [ModeBadge(api)],
      ),
      body: _loading
          ? const SkeletonList()
          : RefreshIndicator(
              onRefresh: _load,
              child: _review.isEmpty && _signed.isEmpty
                  ? const EmptyState(
                      Icons.inbox,
                      'No visits waiting for review',
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
                        SectionHeader(
                          'Awaiting signature',
                          icon: Icons.pending_actions_rounded,
                          trailing: Pill('${_review.length}', color: accent),
                        ),
                        if (_review.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Text(
                              'All caught up.',
                              style: TextStyle(color: Colors.grey.shade600),
                            ),
                          ),
                        for (final e in _review) _tile(e, signed: false),
                        SectionHeader(
                          'Signed',
                          icon: Icons.verified_rounded,
                          trailing: Pill(
                            '${_signed.length}',
                            color: Colors.green.shade700,
                          ),
                        ),
                        if (_signed.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Text(
                              'No signed visits yet.',
                              style: TextStyle(color: Colors.grey.shade600),
                            ),
                          ),
                        for (final e in _signed) _tile(e, signed: true),
                      ],
                    ),
            ),
    );
  }
}
