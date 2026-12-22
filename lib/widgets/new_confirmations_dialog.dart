import 'package:material_ui/material_ui.dart';

import '../services/confirmation_service.dart';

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
                  if (c.newCall)
                    _badge(Icons.person_add, 'New call', Colors.blue),
                  if (c.newGrid) _badge(Icons.grid_on, 'New grid', Colors.teal),
                  if (c.newDxcc)
                    _badge(Icons.public, 'New DXCC', Colors.deepOrange),
                  if (c.newDxccOnBand && !c.newDxcc)
                    _badge(
                      Icons.cell_tower,
                      'New DXCC on ${e.band}',
                      Colors.purple,
                    ),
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
        if (entries.any(
          (c) => c.newCall || c.newGrid || c.newDxcc || c.newDxccOnBand,
        ))
          const Padding(
            padding: EdgeInsets.only(right: 8),
            child: Wrap(
              spacing: 8,
              children: [
                _Legend(Icons.person_add, 'Call', Colors.blue),
                _Legend(Icons.grid_on, 'Grid', Colors.teal),
                _Legend(Icons.public, 'DXCC', Colors.deepOrange),
                _Legend(Icons.cell_tower, 'DXCC on band', Colors.purple),
              ],
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  static Widget _badge(IconData icon, String label, Color color) => Padding(
    padding: const EdgeInsets.only(right: 4),
    child: Tooltip(
      message: label,
      child: Icon(icon, size: 16, color: color, semanticLabel: label),
    ),
  );
}

/// Key for the badge icons (each means "new …").
class _Legend extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _Legend(this.icon, this.label, this.color);

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 2),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}
