import 'package:material_ui/material_ui.dart';

import '../services/confirmation_service.dart';
import 'confirmation_badges.dart';

/// Lists QSOs that were confirmed since the app was last opened.
///
/// It can appear while the operator is tapping elsewhere, so only its Close
/// button closes it: not a tap outside, nor the back button.
class NewConfirmationsDialog extends StatelessWidget {
  final List<NewConfirmation> entries;

  const NewConfirmationsDialog({super.key, required this.entries});

  static Future<void> show(BuildContext context, List<NewConfirmation> entries) => showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: NewConfirmationsDialog(entries: entries),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final n = entries.length;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.verified, color: Colors.green),
          const SizedBox(width: 8),
          Expanded(
            child: Text(n == 1 ? '1 new confirmation' : '$n new confirmations'),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: n,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final c = entries[i];
            final e = c.entry;
            final place = [e.country, e.grid].whereType<String>().join(' · ');
            return ListTile(
              dense: true,
              title: Row(
                children: [
                  Text(
                    e.callsign,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(width: 6),
                  ConfirmationBadges(c),
                ],
              ),
              subtitle: Text(
                [
                  if (place.isNotEmpty) place,
                  '${e.timeLabel} · ${e.band} ${e.mode}',
                ].join('\n'),
              ),
            );
          },
        ),
      ),
      actions: [
        if (entries.any((c) => c.isNew))
          const Padding(
            padding: EdgeInsets.only(right: 8),
            child: ConfirmationLegend(),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
