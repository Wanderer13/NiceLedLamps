import 'package:material_ui/material_ui.dart';

import '../ir/ir_controller.dart';
import '../ir/ir_store.dart';
import 'ir_remote_page.dart';
import 'ir_setup_page.dart';

/// Saved infrared garlands on the Garlands tab. Takes no space without any.
class IrGarlandList extends StatelessWidget {
  const IrGarlandList({super.key, required this.infrared});

  final IrController infrared;

  Future<void> _remove(BuildContext context, IrGarland garland) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${garland.name}?'),
        content: const Text('Its buttons are deleted from this phone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) await infrared.remove(garland.id);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: infrared,
      builder: (context, _) {
        final garlands = infrared.garlands;
        if (garlands.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),
            Text('IR garlands', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final garland in garlands)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: ListTile(
                  leading: const Icon(Icons.settings_remote),
                  title: Text(garland.name),
                  subtitle: Text(
                    infrared.hasEmitter == false
                        ? 'This phone has no IR blaster'
                        : 'Infrared · tap to open the remote',
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove ${garland.name}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _remove(context, garland),
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          IrRemotePage(infrared: infrared, garlandId: garland.id),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class IrAddTile extends StatelessWidget {
  const IrAddTile({super.key, required this.infrared});

  final IrController infrared;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Add an IR garland'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => IrSetupPage(infrared: infrared)),
      ),
    );
  }
}
