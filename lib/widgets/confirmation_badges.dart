import 'package:material_ui/material_ui.dart';

import '../services/confirmation_service.dart';

const _callBadge = (icon: Icons.person_add, color: Colors.blue);
const _gridBadge = (icon: Icons.grid_on, color: Colors.teal);
const _dxccBadge = (icon: Icons.public, color: Colors.deepOrange);
const _bandBadge = (icon: Icons.cell_tower, color: Colors.purple);

/// Icons for what a confirmation is the first of; nothing when it is none.
class ConfirmationBadges extends StatelessWidget {
  final NewConfirmation confirmation;
  const ConfirmationBadges(this.confirmation, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = confirmation;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (c.newCall) _badge(_callBadge, 'New call'),
        if (c.newGrid) _badge(_gridBadge, 'New grid'),
        if (c.newDxcc) _badge(_dxccBadge, 'New DXCC'),
        // A new DXCC is always new on the band too.
        if (c.newDxccOnBand && !c.newDxcc) _badge(_bandBadge, 'New DXCC on ${c.entry.band}'),
      ],
    );
  }

  static Widget _badge(({IconData icon, Color color}) b, String label) => Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Tooltip(
          message: label,
          child: Icon(b.icon, size: 16, color: b.color, semanticLabel: label),
        ),
      );
}

/// Key for the badge icons (each means "new …").
class ConfirmationLegend extends StatelessWidget {
  const ConfirmationLegend({super.key});

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        children: [
          _item(context, _callBadge, 'Call'),
          _item(context, _gridBadge, 'Grid'),
          _item(context, _dxccBadge, 'DXCC'),
          _item(context, _bandBadge, 'DXCC on band'),
        ],
      );

  static Widget _item(BuildContext context, ({IconData icon, Color color}) b, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(b.icon, size: 14, color: b.color),
          const SizedBox(width: 2),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
}
