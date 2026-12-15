import 'package:material_ui/material_ui.dart';
import '../models/log_entry.dart';

/// Lists QSOs that were confirmed since the app was last opened.
class NewConfirmationsDialog extends StatelessWidget {
  final List<LogEntry> entries;

  const NewConfirmationsDialog({super.key, required this.entries});

  @override
  Widget build(BuildContext context) {
    final n = entries.length;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.verified, color: Colors.green),
          const SizedBox(width: 8),
          Expanded(child: Text(n == 1 ? '1 new confirmation' : '$n new confirmations')),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: n,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final e = entries[i];
            return ListTile(
              dense: true,
              title: Text(e.callsign, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('${e.timeLabel} · ${e.band} ${e.mode}'),
            );
          },
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK')),
      ],
    );
  }
}
