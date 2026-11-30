import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api.dart';
import '../../widgets.dart';

class StaffQueueScreen extends StatefulWidget {
  const StaffQueueScreen({super.key});
  @override
  State<StaffQueueScreen> createState() => _StaffQueueScreenState();
}

class _StaffQueueScreenState extends State<StaffQueueScreen> {
  Json? _queue;

  List<Json> get _followups =>
      List<Json>.from(_queue?['followups'] ?? const []);
  List<Json> get _invoices => List<Json>.from(_queue?['invoices'] ?? const []);
  List<Json> get _pending =>
      List<Json>.from(_queue?['pending_actions'] ?? const []);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final q = await context.read<Api>().queue();
      if (mounted) setState(() => _queue = q);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _retry(Json a) async {
    try {
      final r = await context.read<Api>().retryAction(a['id']);
      HapticFeedback.mediumImpact();
      await _load();
      if (mounted && r['status'] == 'done') {
        await showSuccess(
          context,
          'Retry succeeded',
          a['kind'] == 'billing'
              ? 'Invoice draft is now in Billing'
              : 'Exactly one copy created',
        );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = context.watch<Api>();
    final openFollowups = _followups
        .where((f) => f['status'] != 'booked')
        .length;
    final draftInvoices = _invoices
        .where((i) => i['status'] != 'unpaid')
        .length;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Front desk queue'),
          actions: [ModeBadge(api)],
          bottom: TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: accent,
            indicatorWeight: 3,
            tabs: [
              Tab(
                text:
                    'Follow-ups${openFollowups > 0 ? ' ($openFollowups)' : ''}',
              ),
              Tab(
                text: 'Billing${draftInvoices > 0 ? ' ($draftInvoices)' : ''}',
              ),
            ],
          ),
        ),
        body: _queue == null
            ? const SkeletonList()
            : Column(
                children: [
                  if (_pending.isNotEmpty)
                    Card(
                      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      color: Colors.red.shade50,
                      child: Column(
                        children: [
                          ListTile(
                            leading: Icon(
                              Icons.sync_problem,
                              color: Colors.red.shade700,
                            ),
                            title: const Text(
                              'Actions waiting to retry',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          for (final a in _pending)
                            ActionStatusTile(a, onRetry: () => _retry(a)),
                        ],
                      ),
                    ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        RefreshIndicator(
                          onRefresh: _load,
                          child: _followups.isEmpty
                              ? const EmptyState(
                                  Icons.event_available,
                                  'No follow-ups to book',
                                )
                              : ListView(
                                  padding: const EdgeInsets.only(
                                    top: 8,
                                    bottom: 24,
                                  ),
                                  children: [
                                    for (final f in _followups)
                                      _FollowupCard(
                                        key: ValueKey(f['id']),
                                        followup: f,
                                        onChanged: _load,
                                      ),
                                  ],
                                ),
                        ),
                        RefreshIndicator(
                          onRefresh: _load,
                          child: _invoices.isEmpty
                              ? const EmptyState(
                                  Icons.receipt_long,
                                  'No bills to prepare',
                                )
                              : ListView(
                                  padding: const EdgeInsets.only(
                                    top: 8,
                                    bottom: 24,
                                  ),
                                  children: [
                                    for (final inv in _invoices)
                                      _InvoiceCard(
                                        key: ValueKey(inv['id']),
                                        invoice: inv,
                                        onChanged: _load,
                                      ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _FollowupCard extends StatefulWidget {
  final Json followup;
  final Future<void> Function() onChanged;
  const _FollowupCard({
    super.key,
    required this.followup,
    required this.onChanged,
  });
  @override
  State<_FollowupCard> createState() => _FollowupCardState();
}

class _FollowupCardState extends State<_FollowupCard> {
  List<Json>? _slots;
  String? _selected;
  List<String> _alternatives = [];
  bool _busy = false;

  Json get f => widget.followup;
  bool get _booked => f['status'] == 'booked';

  @override
  void initState() {
    super.initState();
    if (!_booked) _loadSlots();
  }

  Future<void> _loadSlots() async {
    final date = f['proposed_date'] as String?;
    if (date == null) return;
    try {
      final s = await context.read<Api>().slots(date);
      if (mounted) setState(() => _slots = s);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _book() async {
    if (_selected == null) return;
    setState(() {
      _busy = true;
      _alternatives = [];
    });
    try {
      await context.read<Api>().book(f['id'], _selected!);
      HapticFeedback.mediumImpact();
      if (mounted) {
        await showSuccess(context, 'Follow-up booked', fmtSlot(_selected));
      }
      await widget.onChanged();
    } on ApiException catch (e) {
      if (e.status == 409) {
        setState(() {
          _alternatives = List<String>.from(e.body['alternatives'] ?? const []);
          _selected = null;
        });
        if (mounted) {
          showError(context, 'Slot taken. Pick an alternative below.');
        }
        _loadSlots();
      } else if (mounted) {
        showError(context, e);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final patient = Json.from(f['patient'] ?? {});
    if (_booked) {
      return AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.event_available_rounded, color: Colors.green.shade700),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    patient['name'] ?? '',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    fmtSlot(f['slot']),
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  ),
                ],
              ),
            ),
            Pill(
              'Booked',
              color: Colors.green.shade700,
              icon: Icons.check_rounded,
            ),
          ],
        ),
      );
    }
    return AppCard(
      borderColor: accent.withValues(alpha: 0.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Initials(patient['name'] ?? '', color: accent),
              const SizedBox(width: 12),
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
                    Text(
                      'Doctor said “${f['interval_text'] ?? '—'}”',
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
                  ],
                ),
              ),
              const Pill(
                'Choose slot',
                color: accent,
                filled: true,
                icon: Icons.touch_app_rounded,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: teal.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.calendar_month_rounded, color: teal),
                const SizedBox(width: 8),
                Text(
                  'Proposed ${fmtDate(f['proposed_date'])}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: teal,
                  ),
                ),
              ],
            ),
          ),
          if (!_booked) ...[
            const SizedBox(height: 12),
            if (_slots == null)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < 6; i++)
                    const Skeleton(height: 40, width: 72, radius: 14),
                ],
              )
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in _slots!)
                    ChoiceChip(
                      label: Text(fmtSlot(s['start']).split(' · ').last),
                      selected: _selected == s['start'],
                      onSelected: s['available'] == true
                          ? (_) => setState(() => _selected = s['start'])
                          : null,
                    ),
                ],
              ),
              if (_alternatives.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'Alternatives',
                  style: TextStyle(
                    color: Colors.grey.shade700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final a in _alternatives)
                      ActionChip(
                        avatar: const Icon(Icons.swap_horiz, size: 16),
                        label: Text(fmtSlot(a)),
                        onPressed: () => setState(() => _selected = a),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              PrimaryButton(
                label: _selected == null
                    ? 'Pick a slot'
                    : 'Confirm ${fmtSlot(_selected)}',
                icon: Icons.check_circle,
                busy: _busy,
                onPressed: _selected == null ? null : _book,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _InvoiceCard extends StatefulWidget {
  final Json invoice;
  final Future<void> Function() onChanged;
  const _InvoiceCard({
    super.key,
    required this.invoice,
    required this.onChanged,
  });
  @override
  State<_InvoiceCard> createState() => _InvoiceCardState();
}

class _InvoiceCardState extends State<_InvoiceCard> {
  final Map<String, TextEditingController> _amounts = {};
  bool _busy = false;

  Json get inv => widget.invoice;
  bool get _issued => inv['status'] == 'unpaid';

  TextEditingController _ctrl(Json line) => _amounts.putIfAbsent(
    line['id'],
    () => TextEditingController(text: line['amount']?.toString() ?? ''),
  );

  Future<void> _confirm(Json line) async {
    final amount = num.tryParse(_ctrl(line).text.trim());
    if (amount == null) {
      showError(context, 'Enter an amount first');
      return;
    }
    try {
      await context.read<Api>().patchLine(line['id'], {
        'amount': amount,
        'confirmed': true,
      });
      HapticFeedback.selectionClick();
      await widget.onChanged();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _issue() async {
    setState(() => _busy = true);
    try {
      await context.read<Api>().issueInvoice(inv['id']);
      HapticFeedback.mediumImpact();
      if (mounted) {
        await showSuccess(context, 'Invoice issued', 'Marked UNPAID (demo)');
      }
      await widget.onChanged();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final patient = Json.from(inv['patient'] ?? {});
    final lines = List<Json>.from(inv['lines'] ?? const []);
    final allConfirmed =
        lines.isNotEmpty && lines.every((l) => l['confirmed'] == true);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: accent.withValues(alpha: 0.12),
                child: const Icon(Icons.receipt_long, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  patient['name'] ?? '',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              _issued
                  ? Pill('UNPAID', color: Colors.red.shade700, filled: true)
                  : const Pill('DRAFT', color: Colors.blueGrey),
            ],
          ),
          const SizedBox(height: 8),
          if (lines.isEmpty)
            Text(
              'No billable services.',
              style: TextStyle(color: Colors.grey.shade600),
            ),
          for (final l in lines)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: l['flag'] != null && l['confirmed'] != true
                    ? amberBg
                    : const Color(0xFFF8FAFA),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l['description'] ?? '',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (l['fee_code'] != null)
                        Pill(l['fee_code'], color: Colors.blueGrey),
                    ],
                  ),
                  if (l['flag'] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          const Icon(Icons.flag, size: 14, color: amber),
                          const SizedBox(width: 4),
                          Text(
                            l['flag'],
                            style: const TextStyle(color: amber, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: _ctrl(l),
                          enabled: !_issued && l['confirmed'] != true,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            prefixText: '₹ ',
                            isDense: true,
                          ),
                        ),
                      ),
                      const Spacer(),
                      l['confirmed'] == true
                          ? Row(
                              children: [
                                Icon(
                                  Icons.check_circle,
                                  color: Colors.green.shade700,
                                  size: 20,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Confirmed',
                                  style: TextStyle(
                                    color: Colors.green.shade700,
                                  ),
                                ),
                              ],
                            )
                          : FilledButton.tonal(
                              onPressed: () => _confirm(l),
                              child: const Text('Confirm'),
                            ),
                    ],
                  ),
                ],
              ),
            ),
          const Divider(height: 24),
          Row(
            children: [
              const Text(
                'Total',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Text(
                '₹ ${inv['total'] ?? 0}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          if (!_issued) ...[
            const SizedBox(height: 12),
            PrimaryButton(
              label: allConfirmed
                  ? 'Issue demo invoice'
                  : 'Confirm every line to issue',
              icon: Icons.send,
              busy: _busy,
              onPressed: allConfirmed ? _issue : null,
            ),
          ],
        ],
      ),
    );
  }
}
