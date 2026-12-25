import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ir/ir_controller.dart';
import '../ir/ir_protocol.dart';
import '../ir/ir_remote.dart';
import 'ir_remote_page.dart';
import 'page_padding.dart';

/// Reads `00` or `00 EF` as a NEC address and adds the command to it.
IrCode? irCodeForAddress(String text, int command) {
  final parts = text.trim().split(RegExp(r'[\s,]+'));
  if (parts.length > 2) return null;
  final bytes = [for (final part in parts) int.tryParse(part, radix: 16)];
  if (bytes.any((byte) => byte == null || byte < 0 || byte > 0xFF)) return null;
  if (bytes.length == 1) return IrCode.nec(bytes[0]!, command);
  return IrCode.necExt(bytes[0]! | bytes[1]! << 8, command | (command ^ 0xFF) << 8);
}

/// Steps through every command of an address, for remotes nobody has listed.
class IrDiscoverPage extends StatefulWidget {
  const IrDiscoverPage({
    super.key,
    required this.infrared,
    this.start,
    this.addToGarland = false,
  });

  final IrController infrared;

  /// A code the garland is known to accept. Its address is tried first.
  final IrCode? start;

  /// Returns the found buttons instead of saving a new garland.
  final bool addToGarland;

  @override
  State<IrDiscoverPage> createState() => _IrDiscoverPageState();
}

class _IrDiscoverPageState extends State<IrDiscoverPage> {
  static const _addresses = ['00', '00 EF', '02', '80', '01', '04'];
  static const _autoGap = Duration(milliseconds: 900);

  late final TextEditingController _address = TextEditingController(
    text: irAddressText(widget.start),
  );
  final List<IrButton> _found = [];
  int _command = 0;
  bool _sent = false;
  bool _running = false;

  IrCode? get _code => irCodeForAddress(_address.text, _command);

  @override
  void dispose() {
    _running = false;
    _address.dispose();
    super.dispose();
  }

  void _setAddress(String value) {
    setState(() {
      if (_address.text != value) _address.text = value;
      _command = 0;
      _sent = false;
      _running = false;
    });
  }

  Future<bool> _send(int command) async {
    setState(() => _command = command.clamp(0, 255));
    final code = _code;
    if (code == null) return false;
    final sent = await widget.infrared.send(code);
    if (mounted) setState(() => _sent = sent);
    return sent;
  }

  Future<void> _run() async {
    setState(() => _running = true);
    var next = _sent ? _command + 1 : _command;
    while (mounted && _running && next <= 255) {
      if (!await _send(next)) break;
      await Future<void>.delayed(_autoGap);
      next++;
    }
    if (mounted) setState(() => _running = false);
  }

  Future<void> _keep() async {
    setState(() => _running = false);
    final code = _code;
    if (code == null) return;
    final name = await askIrName(
      context,
      title: 'What did it do?',
      initial: 'Button ${_found.length + 1}',
    );
    if (name != null && mounted) setState(() => _found.add(IrButton(name, code)));
  }

  void _finish() {
    setState(() => _running = false);
    if (widget.addToGarland) {
      Navigator.pop(context, _found);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => IrTryPage(
          infrared: widget.infrared,
          name: 'My garland',
          remoteId: 'custom',
          buttons: List.of(_found),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.infrared,
      builder: (context, _) {
        final code = _code;
        final ready = widget.infrared.canSend && code != null;
        final idle = ready && !_running;
        return Scaffold(
          appBar: AppBar(title: const Text('Discover buttons')),
          body: ListView(
            padding: pagePadding(context, const EdgeInsets.all(16)),
            children: [
              IrNotice(infrared: widget.infrared),
              const Text(
                'Turn the garland on and point the phone at it. The app sends one code '
                'at a time. When the garland reacts, stop, step back if needed, and save '
                'that button. Other devices in the room may react too.',
              ),
              const SizedBox(height: 16),
              Text('Remote address', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final address in _addresses)
                    ChoiceChip(
                      label: Text(address),
                      selected: _address.text == address,
                      onSelected: (_) => _setAddress(address),
                    ),
                ],
              ),
              TextField(
                controller: _address,
                decoration: InputDecoration(
                  labelText: 'Address in hex',
                  helperText: 'Try 00 first, then 00 EF',
                  errorText: code == null ? 'Enter one or two bytes, such as 00 EF' : null,
                ),
                onChanged: _setAddress,
              ),
              const SizedBox(height: 16),
              Text(
                'Code ${_command + 1} of 256${code == null ? '' : ' · ${code.label}'}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: (_command + 1) / 256),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_running)
                    FilledButton(
                      onPressed: () => setState(() => _running = false),
                      child: const Text('Stop'),
                    )
                  else
                    FilledButton(
                      onPressed: idle && _command < 255 ? () => unawaited(_run()) : null,
                      child: const Text('Send one by one'),
                    ),
                  OutlinedButton(
                    onPressed: idle && _command > 0
                        ? () => unawaited(_send(_command - 1))
                        : null,
                    child: const Text('Previous'),
                  ),
                  OutlinedButton(
                    onPressed: idle ? () => unawaited(_send(_command)) : null,
                    child: const Text('Send again'),
                  ),
                  OutlinedButton(
                    onPressed: idle && _command < 255
                        ? () => unawaited(_send(_command + 1))
                        : null,
                    child: const Text('Next'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: ready && _sent ? () => unawaited(_keep()) : null,
                child: const Text('Save this button'),
              ),
              if (_found.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text('Saved buttons', style: Theme.of(context).textTheme.titleMedium),
                for (final button in _found)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(button.name),
                    subtitle: Text(button.code.label),
                    trailing: IconButton(
                      tooltip: 'Delete ${button.name}',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => setState(() => _found.remove(button)),
                    ),
                  ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _finish,
                  child: Text(widget.addToGarland ? 'Add to garland' : 'Try and save'),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
