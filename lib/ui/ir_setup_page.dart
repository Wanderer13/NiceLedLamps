import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ir/ir_controller.dart';
import '../ir/ir_finder.dart';
import '../ir/ir_library.dart';
import '../ir/ir_remote.dart';
import 'ir_discover_page.dart';
import 'ir_remote_page.dart';
import 'page_padding.dart';

/// Ways to add an infrared garland.
class IrSetupPage extends StatefulWidget {
  const IrSetupPage({super.key, required this.infrared, this.remotes});

  final IrController infrared;

  /// Replaces the bundled library in tests.
  final List<IrRemote>? remotes;

  @override
  State<IrSetupPage> createState() => _IrSetupPageState();
}

class _IrSetupPageState extends State<IrSetupPage> {
  final TextEditingController _search = TextEditingController();
  final TextEditingController _file = TextEditingController();
  List<IrRemote>? _remotes;
  String? _libraryError;
  String? _fileError;

  @override
  void initState() {
    super.initState();
    unawaited(widget.infrared.load());
    _remotes = widget.remotes;
    if (_remotes == null) unawaited(_loadLibrary());
  }

  Future<void> _loadLibrary() async {
    try {
      final remotes = await IrLibrary.load();
      if (mounted) setState(() => _remotes = remotes);
    } catch (error) {
      if (mounted) setState(() => _libraryError = 'Could not read the remote list: $error');
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _file.dispose();
    super.dispose();
  }

  void _open(Widget page) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
  }

  void _openRemote(IrRemote remote) {
    _open(
      IrTryPage(
        infrared: widget.infrared,
        name: remote.name,
        remoteId: remote.id,
        buttons: remote.buttons,
      ),
    );
  }

  void _readFile() {
    final file = parseIrFile(_file.text);
    setState(() {
      _fileError = file.buttons.isEmpty ? 'No buttons this app can send were found.' : null;
    });
    if (file.buttons.isEmpty) return;
    _open(
      IrTryPage(
        infrared: widget.infrared,
        name: 'My garland',
        remoteId: 'custom',
        buttons: file.buttons,
        note: file.skipped.isEmpty
            ? null
            : 'Not supported and left out: ${file.skipped.join(', ')}.',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.infrared,
      builder: (context, _) {
        final remotes = _remotes;
        final canSend = widget.infrared.canSend;
        final matches = [
          for (final remote in remotes ?? const <IrRemote>[])
            if (remote.matches(_search.text.trim())) remote,
        ];
        return Scaffold(
          appBar: AppBar(title: const Text('Add an IR garland')),
          body: ListView(
            padding: pagePadding(context, const EdgeInsets.all(16)),
            children: [
              IrNotice(infrared: widget.infrared),
              const Text(
                'For garlands that come with an infrared remote and have no Bluetooth or '
                'Wi-Fi. Radio remotes, which work without aiming, are not supported.',
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: canSend && remotes != null
                    ? () => _open(IrFinderPage(infrared: widget.infrared, remotes: remotes))
                    : null,
                icon: const Icon(Icons.search),
                label: const Text('Find my remote'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: canSend
                    ? () => _open(IrDiscoverPage(infrared: widget.infrared))
                    : null,
                icon: const Icon(Icons.settings_remote),
                label: const Text('Discover buttons'),
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                title: const Text('Paste an .ir file'),
                children: [
                  TextField(
                    controller: _file,
                    minLines: 3,
                    maxLines: 8,
                    decoration: InputDecoration(
                      labelText: 'Flipper .ir file text',
                      errorText: _fileError,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonal(onPressed: _readFile, child: const Text('Read buttons')),
                ],
              ),
              const SizedBox(height: 12),
              Text('Choose a remote', style: Theme.of(context).textTheme.titleMedium),
              TextField(
                controller: _search,
                decoration: const InputDecoration(
                  labelText: 'Brand or number of keys',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              if (_libraryError != null)
                Text(_libraryError!)
              else if (remotes == null)
                const Center(child: CircularProgressIndicator())
              else if (matches.isEmpty)
                const Text('Nothing found. Try Find my remote: many brands share one remote.')
              else
                for (final remote in matches)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(remote.names.join(', ')),
                    subtitle: Text('${remote.buttons.length} buttons'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openRemote(remote),
                  ),
            ],
          ),
        );
      },
    );
  }
}

/// Sends likely codes and asks whether the garland reacted.
class IrFinderPage extends StatefulWidget {
  const IrFinderPage({super.key, required this.infrared, required this.remotes});

  final IrController infrared;
  final List<IrRemote> remotes;

  @override
  State<IrFinderPage> createState() => _IrFinderPageState();
}

class _IrFinderPageState extends State<IrFinderPage> {
  late final IrFinder _finder = IrFinder(widget.remotes);

  /// Answers count only after the current code has been sent.
  bool _sent = false;

  Future<void> _send() async {
    final button = _finder.button;
    if (button == null) return;
    final sent = await widget.infrared.send(button.code);
    if (mounted && _finder.button == button) setState(() => _sent = sent);
  }

  void _answer(bool reacted) {
    setState(() {
      _finder.answer(reacted: reacted);
      _sent = false;
    });
    // After a reaction the garland may be off, so the next code waits for a tap.
    if (_finder.phase == IrFinderPhase.searching) unawaited(_send());
  }

  void _move(VoidCallback change) {
    setState(() {
      change();
      _sent = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.infrared,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Find my remote')),
        body: ListView(
          padding: pagePadding(context, const EdgeInsets.all(16)),
          children: [
            IrNotice(infrared: widget.infrared),
            ...switch (_finder.phase) {
              IrFinderPhase.searching => _question(
                context,
                title: 'Code ${_finder.position} of ${_finder.total}',
                text:
                    'Turn the garland on with its own remote. Point the top edge of the '
                    'phone at its receiver from about 1 m, then send. Most of these codes '
                    'turn the garland off.',
                no: 'Next code',
              ),
              IrFinderPhase.narrowing => _question(
                context,
                title: '${_finder.candidates.length} remotes use that code',
                text:
                    'Make sure the garland is on again, then send one more code to tell '
                    'them apart. Any change counts.',
                no: 'Nothing happened',
              ),
              IrFinderPhase.found => [
                Text(
                  _finder.candidates.length == 1 ? 'Remote found' : 'Possible remotes',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                const Text('Open one and try its buttons before you save it.'),
                for (final remote in _finder.candidates)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(remote.names.join(', ')),
                    subtitle: Text('${remote.buttons.length} buttons'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => IrTryPage(
                          infrared: widget.infrared,
                          name: remote.name,
                          remoteId: remote.id,
                          buttons: remote.buttons,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => _move(_finder.keepSearching),
                  child: const Text('None of these, keep searching'),
                ),
              ],
              IrFinderPhase.exhausted => [
                Text('No remote matched', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'Check that the original remote is infrared: its LED flashes when you '
                  'look at it through a phone camera. If it does, Discover buttons can '
                  'try every code.',
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.pushReplacement(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => IrDiscoverPage(infrared: widget.infrared),
                    ),
                  ),
                  child: const Text('Discover buttons'),
                ),
              ],
            },
            if (_finder.canGoBack)
              TextButton(
                onPressed: () => _move(_finder.back),
                child: const Text('Back one step'),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _question(
    BuildContext context, {
    required String title,
    required String text,
    required String no,
  }) {
    final canAnswer = _sent && widget.infrared.canSend;
    return [
      Text(title, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      Text(text),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: widget.infrared.canSend ? () => unawaited(_send()) : null,
        icon: const Icon(Icons.settings_remote),
        label: Text(_sent ? 'Send again' : 'Send code'),
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: canAnswer ? () => _answer(false) : null,
              child: Text(no),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.tonal(
              onPressed: canAnswer ? () => _answer(true) : null,
              child: const Text('It reacted'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
    ];
  }
}
