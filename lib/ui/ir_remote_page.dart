import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ir/ir_controller.dart';
import '../ir/ir_protocol.dart';
import '../ir/ir_remote.dart';
import 'ir_discover_page.dart';
import 'page_padding.dart';

const String irNoEmitterText =
    'This phone has no infrared (IR) blaster, so it cannot send remote codes. '
    'Bluetooth and Wi-Fi garlands still work as usual.';

/// Says why infrared cannot be used. Empty when everything is fine.
class IrNotice extends StatelessWidget {
  const IrNotice({super.key, required this.infrared});

  final IrController infrared;

  @override
  Widget build(BuildContext context) {
    final text = infrared.hasEmitter == false ? irNoEmitterText : infrared.lastError;
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    );
  }
}

Future<String?> askIrName(
  BuildContext context, {
  required String title,
  required String initial,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(title: title, initial: initial),
  );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _name,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Name'),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('OK')),
      ],
    );
  }
}

/// The buttons of a remote, grouped by what they do.
class IrButtonPanel extends StatelessWidget {
  const IrButtonPanel({
    super.key,
    required this.buttons,
    required this.onPress,
    this.enabled = true,
  });

  final List<IrButton> buttons;
  final Future<bool> Function(IrButton button) onPress;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final group in IrGroup.values)
          if (buttons.any((button) => button.group == group)) ...[
            Text(group.label, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final button in buttons)
                  if (button.group == group)
                    _RemoteKey(button: button, onPress: enabled ? onPress : null),
              ],
            ),
            const SizedBox(height: 16),
          ],
      ],
    );
  }
}

class _RemoteKey extends StatefulWidget {
  const _RemoteKey({required this.button, required this.onPress});

  final IrButton button;
  final Future<bool> Function(IrButton button)? onPress;

  @override
  State<_RemoteKey> createState() => _RemoteKeyState();
}

class _RemoteKeyState extends State<_RemoteKey> {
  bool _held = false;

  Future<void> _repeat() async {
    _held = true;
    while (_held && mounted) {
      final press = widget.onPress;
      if (press == null || !await press(widget.button)) break;
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    _held = false;
  }

  @override
  void dispose() {
    _held = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final press = widget.onPress;
    final swatch = widget.button.swatch;
    final color = swatch == null ? null : Color(0xFF000000 | swatch);
    final key = FilledButton.tonal(
      style: color == null
          ? null
          : FilledButton.styleFrom(
              backgroundColor: color,
              foregroundColor: color.computeLuminance() > 0.35 ? Colors.black : Colors.white,
            ),
      onPressed: press == null ? null : () => unawaited(press(widget.button)),
      child: Text(widget.button.name),
    );
    if (press == null || !widget.button.repeats) return key;
    return GestureDetector(
      onLongPressStart: (_) => unawaited(_repeat()),
      onLongPressEnd: (_) => _held = false,
      onLongPressCancel: () => _held = false,
      child: key,
    );
  }
}

/// Lets the user test a remote before saving it.
class IrTryPage extends StatelessWidget {
  const IrTryPage({
    super.key,
    required this.infrared,
    required this.name,
    required this.remoteId,
    required this.buttons,
    this.note,
  });

  final IrController infrared;
  final String name;
  final String remoteId;
  final List<IrButton> buttons;
  final String? note;

  Future<void> _save(BuildContext context) async {
    final chosen = await askIrName(context, title: 'Save garland', initial: name);
    if (chosen == null) return;
    await infrared.add(name: chosen, remoteId: remoteId, buttons: buttons);
    if (context.mounted) Navigator.popUntil(context, (route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: infrared,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text(name)),
        body: ListView(
          padding: pagePadding(context, const EdgeInsets.all(16)),
          children: [
            IrNotice(infrared: infrared),
            const Text(
              'Point the top edge of the phone at the garland and try a few buttons. '
              'Save it if they work.',
            ),
            if (note != null) ...[const SizedBox(height: 8), Text(note!)],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: infrared.canSend ? () => _save(context) : null,
              child: const Text('Save this remote'),
            ),
            const SizedBox(height: 20),
            IrButtonPanel(
              buttons: buttons,
              enabled: infrared.canSend,
              onPress: (button) => infrared.send(button.code),
            ),
          ],
        ),
      ),
    );
  }
}

/// The remote of a saved garland.
class IrRemotePage extends StatefulWidget {
  const IrRemotePage({super.key, required this.infrared, required this.garlandId});

  final IrController infrared;
  final String garlandId;

  @override
  State<IrRemotePage> createState() => _IrRemotePageState();
}

class _IrRemotePageState extends State<IrRemotePage> {
  bool _editing = false;

  IrController get _infrared => widget.infrared;

  Future<void> _rename(String current) async {
    final name = await askIrName(context, title: 'Rename garland', initial: current);
    if (name != null) await _infrared.update(widget.garlandId, name: name);
  }

  Future<void> _addButtons(List<IrButton> current) async {
    final found = await Navigator.push<List<IrButton>>(
      context,
      MaterialPageRoute(
        builder: (_) => IrDiscoverPage(
          infrared: _infrared,
          start: current.isEmpty ? null : current.first.code,
          addToGarland: true,
        ),
      ),
    );
    if (found == null || found.isEmpty) return;
    await _infrared.update(widget.garlandId, buttons: [...current, ...found]);
  }

  Future<void> _editButton(List<IrButton> buttons, IrButton button) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(button.name), subtitle: Text(button.code.label)),
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Rename button'),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete button'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'delete') {
      await _infrared.update(
        widget.garlandId,
        buttons: [
          for (final item in buttons)
            if (!identical(item, button)) item,
        ],
      );
      return;
    }
    final name = await askIrName(context, title: 'Rename button', initial: button.name);
    if (name == null) return;
    await _infrared.update(
      widget.garlandId,
      buttons: [
        for (final item in buttons)
          identical(item, button) ? IrButton(name, button.code) : item,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _infrared,
      builder: (context, _) {
        final garland = _infrared.garland(widget.garlandId);
        if (garland == null) return const Scaffold();
        final last = _infrared.lastSent(garland.id);
        return Scaffold(
          appBar: AppBar(
            title: Text(garland.name),
            actions: [
              if (_editing)
                TextButton(
                  onPressed: () => setState(() => _editing = false),
                  child: const Text('Done'),
                )
              else
                PopupMenuButton<VoidCallback>(
                  onSelected: (action) => action(),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: () => unawaited(_rename(garland.name)),
                      child: const Text('Rename garland'),
                    ),
                    PopupMenuItem(
                      value: () => setState(() => _editing = true),
                      child: const Text('Edit buttons'),
                    ),
                    PopupMenuItem(
                      value: () => unawaited(_addButtons(garland.buttons)),
                      child: const Text('Add buttons'),
                    ),
                  ],
                ),
            ],
          ),
          body: ListView(
            padding: pagePadding(context, const EdgeInsets.all(16)),
            children: [
              IrNotice(infrared: _infrared),
              Text(
                _editing
                    ? 'Tap a button to rename or delete it.'
                    : last == null
                    ? 'Point the top edge of the phone at the garland. '
                          'Hold a brightness or speed button to repeat it.'
                    : 'Last sent: $last',
              ),
              const SizedBox(height: 16),
              if (garland.buttons.isEmpty) const Text('This remote has no buttons yet.'),
              IrButtonPanel(
                buttons: garland.buttons,
                enabled: _editing || _infrared.canSend,
                onPress: (button) async {
                  if (!_editing) return _infrared.press(garland.id, button);
                  await _editButton(garland.buttons, button);
                  return false; // Holding a button must not open this twice.
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Used by the discover page to continue from a known code.
String irAddressText(IrCode? code) {
  String hex(int value) => value.toRadixString(16).padLeft(2, '0').toUpperCase();
  return switch (code?.protocol) {
    IrProtocol.nec => hex(code!.address),
    IrProtocol.necExt => '${hex(code!.address & 0xFF)} ${hex(code.address >> 8)}',
    _ => '00',
  };
}
