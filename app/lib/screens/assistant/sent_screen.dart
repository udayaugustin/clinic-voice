import 'package:flutter/material.dart';

import '../../widgets.dart';

class SentScreen extends StatelessWidget {
  final bool manual;
  final int itemCount;
  final int flaggedCount;
  const SentScreen({
    super.key,
    this.manual = false,
    this.itemCount = 0,
    this.flaggedCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Visit sent'),
        automaticallyImplyLeading: false,
      ),
      body: Column(
        children: [
          const VisitStepper(current: 4),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SuccessCheck(size: 110),
                    const SizedBox(height: 24),
                    const Text(
                      'Sent to Dr. Meena for review',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (manual)
                      Text(
                        'Manual note saved. No audio was recorded.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey.shade600),
                      )
                    else
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        children: [
                          Pill(
                            '$itemCount draft items',
                            icon: Icons.list_alt_rounded,
                          ),
                          if (flaggedCount > 0)
                            Pill(
                              '$flaggedCount need a decision',
                              color: amber,
                              icon: Icons.flag_rounded,
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: PrimaryButton(
                label: 'Next patient',
                icon: Icons.person_add_alt_1_rounded,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
