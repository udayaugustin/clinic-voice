import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'widgets.dart';

typedef FieldValue = ({String text, Json details});

/// Opens the right quick-pick input for a form field; null when cancelled.
Future<FieldValue?> pickFieldValue(
  BuildContext context, {
  required String field,
  required String label,
  Json? item,
  String? visitDate,
}) {
  return showModalBottomSheet<FieldValue>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: _PickerSheet(
        field: field,
        label: label,
        item: item,
        visitDate: visitDate,
      ),
    ),
  );
}

class _PickerSheet extends StatefulWidget {
  final String field;
  final String label;
  final Json? item;
  final String? visitDate;
  const _PickerSheet({
    required this.field,
    required this.label,
    this.item,
    this.visitDate,
  });

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  final _text = TextEditingController();
  final _a = TextEditingController();
  final _b = TextEditingController();
  final _c = TextEditingController();
  final _d = TextEditingController();
  final _e = TextEditingController();
  String? _choice;
  String? _dose;
  String? _freq;
  String? _dur;
  String _food = 'After food';
  final Set<String> _reactions = {};
  DateTime? _date;

  Json get _details => Map<String, dynamic>.from(widget.item?['details'] ?? {});
  String get _current =>
      (widget.item?['edited_text'] ?? widget.item?['text'] ?? '') as String;

  @override
  void initState() {
    super.initState();
    final d = _details;
    switch (widget.field) {
      case 'age':
        _text.text =
            '${d['years'] ?? RegExp(r'\d+').stringMatch(_current) ?? ''}';
      case 'phone':
        _text.text = _current.replaceAll(RegExp(r'[^\d]'), '');
      case 'allergy':
        _choice = switch (d['allergy_status']) {
          'denied' => 'No known allergies',
          'unknown' => 'Not sure',
          'present' => 'Has allergy',
          _ => null,
        };
        _text.text = '${d['allergen'] ?? ''}';
      case 'vitals':
        final bp = '${d['bp'] ?? ''}'.split('/');
        _a.text = bp.isNotEmpty ? bp.first : '';
        _b.text = bp.length > 1 ? bp[1] : '';
        _c.text = '${d['temperature'] ?? ''}'.replaceAll(RegExp(r'[^\d.]'), '');
        _d.text = '${d['weight'] ?? ''}'.replaceAll(RegExp(r'[^\d.]'), '');
        _e.text = '${d['pulse'] ?? ''}'.replaceAll(RegExp(r'[^\d]'), '');
      case 'medication' || 'current_medication':
        _text.text = '${d['name'] ?? ''}';
        _dose = d['dose'] as String?;
        _freq = d['frequency'] as String?;
        _dur = d['duration'] as String?;
        if ('${d['instructions'] ?? ''}'.toLowerCase().contains('before')) {
          _food = 'Before food';
        }
        if (_text.text.isEmpty) _text.text = _current;
      default:
        _text.text = _current;
    }
  }

  void _done(String text, [Json details = const {}]) {
    if (text.trim().isEmpty) return;
    Navigator.pop<FieldValue>(context, (text: text.trim(), details: details));
  }

  Widget _chips(
    List<String> options,
    String? selected,
    ValueChanged<String> onTap, {
    bool big = false,
  }) => Wrap(
    spacing: 10,
    runSpacing: 10,
    children: [
      for (final o in options)
        Material(
          color: selected == o ? teal : const Color(0xFFF1F5F4),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onTap(o),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: big ? 26 : 14,
                vertical: big ? 16 : 10,
              ),
              child: Text(
                o,
                style: TextStyle(
                  fontSize: big ? 17 : 14,
                  fontWeight: FontWeight.w700,
                  color: selected == o ? Colors.white : Colors.black87,
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _label(String t) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 8),
    child: Text(
      t.toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        letterSpacing: 0.8,
        fontWeight: FontWeight.w700,
        color: Colors.grey.shade600,
      ),
    ),
  );

  Widget _num(
    TextEditingController c,
    String hint, {
    String? suffix,
    bool decimal = false,
    int? max,
  }) => TextField(
    controller: c,
    keyboardType: TextInputType.numberWithOptions(decimal: decimal),
    inputFormatters: [
      FilteringTextInputFormatter.allow(RegExp(decimal ? r'[\d.]' : r'\d')),
      if (max != null) LengthLimitingTextInputFormatter(max),
    ],
    decoration: InputDecoration(
      hintText: hint,
      suffixText: suffix,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      isDense: true,
    ),
  );

  Widget _save(VoidCallback? onPressed) => Padding(
    padding: const EdgeInsets.only(top: 18),
    child: PrimaryButton(
      label: 'Save',
      icon: Icons.check_rounded,
      onPressed: onPressed,
    ),
  );

  List<Widget> _body() {
    switch (widget.field) {
      case 'gender':
        return [
          _chips(
            ['Male', 'Female', 'Other'],
            _current,
            (g) => _done(g),
            big: true,
          ),
        ];
      case 'age':
        return [
          _num(_text, 'Age', suffix: 'years', max: 3),
          _save(() {
            final n = int.tryParse(_text.text);
            if (n != null && n > 0 && n < 130) _done('$n years', {'years': n});
          }),
        ];
      case 'phone':
        return [
          TextField(
            controller: _text,
            keyboardType: TextInputType.phone,
            autofocus: true,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            decoration: InputDecoration(
              hintText: '10-digit mobile number',
              prefixIcon: const Icon(Icons.call_rounded),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          _save(() {
            final p = _text.text;
            if (p.length == 10) _done('${p.substring(0, 5)} ${p.substring(5)}');
          }),
        ];
      case 'allergy':
        return [
          _chips(['No known allergies', 'Not sure', 'Has allergy'], _choice, (
            c,
          ) {
            if (c == 'No known allergies') {
              _done('No known allergies', {'allergy_status': 'denied'});
            } else if (c == 'Not sure') {
              _done('Allergy status not known', {'allergy_status': 'unknown'});
            } else {
              setState(() => _choice = c);
            }
          }, big: true),
          if (_choice == 'Has allergy') ...[
            _label('Allergic to'),
            TextField(
              controller: _text,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'e.g. Penicillin',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            _label('Reaction'),
            Wrap(
              spacing: 8,
              children: [
                for (final r in ['Rash', 'Swelling', 'Breathing difficulty'])
                  FilterChip(
                    label: Text(r),
                    selected: _reactions.contains(r),
                    onSelected: (on) => setState(
                      () => on ? _reactions.add(r) : _reactions.remove(r),
                    ),
                  ),
              ],
            ),
            _save(() {
              final allergen = _text.text.trim();
              if (allergen.isEmpty) return;
              final reaction = _reactions.join(', ');
              _done(reaction.isEmpty ? allergen : '$allergen — $reaction', {
                'allergy_status': 'present',
                'allergen': allergen,
                if (reaction.isNotEmpty) 'reaction': reaction,
              });
            }),
          ],
        ];
      case 'vitals':
        return [
          _label('Blood pressure'),
          Row(
            children: [
              Expanded(child: _num(_a, 'Systolic', max: 3)),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text('/', style: TextStyle(fontSize: 22)),
              ),
              Expanded(child: _num(_b, 'Diastolic', suffix: 'mmHg', max: 3)),
            ],
          ),
          _label('Temperature · Weight · Pulse'),
          Row(
            children: [
              Expanded(child: _num(_c, 'Temp', suffix: '°F', decimal: true)),
              const SizedBox(width: 8),
              Expanded(child: _num(_d, 'Weight', suffix: 'kg', decimal: true)),
              const SizedBox(width: 8),
              Expanded(child: _num(_e, 'Pulse', suffix: 'bpm', max: 3)),
            ],
          ),
          _save(() {
            final d = <String, dynamic>{
              if (_a.text.isNotEmpty && _b.text.isNotEmpty)
                'bp': '${_a.text}/${_b.text}',
              if (_c.text.isNotEmpty) 'temperature': '${_c.text} F',
              if (_d.text.isNotEmpty) 'weight': '${_d.text} kg',
              if (_e.text.isNotEmpty) 'pulse': _e.text,
            };
            if (d.isEmpty) return;
            final parts = [
              if (d['bp'] != null) 'BP ${d['bp']}',
              if (d['temperature'] != null) 'Temp ${d['temperature']}',
              if (d['weight'] != null) 'Weight ${d['weight']}',
              if (d['pulse'] != null) 'Pulse ${d['pulse']}',
            ];
            _done(parts.join(' · '), d);
          }),
        ];
      case 'medication' || 'current_medication':
        return [
          TextField(
            controller: _text,
            autofocus: _text.text.isEmpty,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: 'Medicine name',
              prefixIcon: const Icon(Icons.medication_rounded),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          _label('Dose'),
          _chips(
            ['5 mg', '10 mg', '250 mg', '500 mg', '650 mg', '1 tablet'],
            _dose,
            (v) => setState(() => _dose = v),
          ),
          _label('How often'),
          _chips(
            ['Once daily', 'Twice daily', 'Thrice daily', 'At night', 'SOS'],
            _freq,
            (v) => setState(() => _freq = v),
          ),
          if (widget.field == 'medication') ...[
            _label('For how long'),
            _chips(
              ['3 days', '5 days', '7 days', '2 weeks', '1 month'],
              _dur,
              (v) => setState(() => _dur = v),
            ),
            _label('With food'),
            _chips(
              ['After food', 'Before food'],
              _food,
              (v) => setState(() => _food = v),
            ),
          ],
          _save(() {
            final name = _text.text.trim();
            if (name.isEmpty) return;
            final instr = widget.field == 'medication' ? _food : null;
            final text = [
              name,
              ?_dose,
              ?_freq,
              if (_dur != null) 'for $_dur',
              ?instr?.toLowerCase(),
            ].join(', ');
            _done(text, {
              'name': name,
              'dose': ?_dose,
              'frequency': ?_freq,
              'duration': ?_dur,
              'instructions': ?instr,
            });
          }),
        ];
      case 'follow_up':
        String? proposed(String interval) {
          final base = DateTime.tryParse(widget.visitDate ?? '');
          if (base == null) return null;
          final m = RegExp(r'(\d+)\s+(day|week|month)').firstMatch(interval);
          if (m == null) return null;
          final n = int.parse(m.group(1)!);
          final d = switch (m.group(2)) {
            'week' => base.add(Duration(days: 7 * n)),
            'month' => DateTime(base.year, base.month + n, base.day),
            _ => base.add(Duration(days: n)),
          };
          return d.toIso8601String().substring(0, 10);
        }
        return [
          _chips(['3 days', '1 week', '2 weeks', '1 month'], null, (v) {
            _done('Review in $v', {
              'interval_text': v,
              'proposed_date': ?proposed(v),
            });
          }, big: true),
          _label('Or pick a date'),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_month_rounded),
            label: Text(_date == null ? 'Choose date' : fmtDate(_iso(_date!))),
            onPressed: () async {
              final base =
                  DateTime.tryParse(widget.visitDate ?? '') ?? DateTime.now();
              final d = await showDatePicker(
                context: context,
                initialDate: base.add(const Duration(days: 7)),
                firstDate: base,
                lastDate: base.add(const Duration(days: 365)),
              );
              if (d != null && mounted) {
                _done('Review on ${fmtDate(_iso(d))}', {
                  'proposed_date': _iso(d),
                });
              }
            },
          ),
        ];
      case 'test':
        return [
          _chips(
            ['CBC', 'Blood sugar', 'Urine routine', 'X-ray', 'ECG'],
            null,
            (v) => _done(v),
            big: true,
          ),
          _label('Or type a test'),
          TextField(
            controller: _text,
            decoration: InputDecoration(
              hintText: 'e.g. Thyroid profile',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          _save(() => _done(_text.text)),
        ];
      default:
        return [
          TextField(
            controller: _text,
            autofocus: true,
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Type ${widget.label.toLowerCase()}',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          _save(() => _done(_text.text)),
        ];
    }
  }

  String _iso(DateTime d) => d.toIso8601String().substring(0, 10);

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.item == null
                ? 'Add ${widget.label}'
                : 'Edit ${widget.label}',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          ..._body(),
        ],
      ),
    ),
  );
}
