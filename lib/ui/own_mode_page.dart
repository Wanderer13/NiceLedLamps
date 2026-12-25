import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../ble/lamp_connection.dart';
import '../ble/lamp_registry.dart';
import '../patterns/lamp_modes.dart';
import '../patterns/mode_settings.dart';
import '../patterns/own_mode.dart';
import '../patterns/software_patterns.dart';
import '../protocol/lamp_models.dart';
import 'mode_controls.dart';
import 'page_padding.dart';

enum _Lights {
  whole('Whole garland'),
  groups('LED groups'),
  single('Each LED');

  const _Lights(this.label);

  final String label;
}

/// Makes or edits an own mode. Every change shows on the garland at once, and
/// leaving without saving brings the earlier light back.
class OwnModePage extends StatefulWidget {
  const OwnModePage({
    super.key,
    required this.registry,
    required this.lamp,
    this.mode,
  });

  final LampRegistry registry;
  final ConnectedLamp lamp;
  final OwnMode? mode;

  @override
  State<OwnModePage> createState() => _OwnModePageState();
}

class _OwnModePageState extends State<OwnModePage> {
  late final TextEditingController _name;
  late final String _id;
  late _Lights _lights;
  late SoftwarePattern _base;
  late ModeSettings _settings;
  late List<RgbColor> _colors;
  late List<int> _cells;
  late int _groupSize;
  late LedMotion _motion;
  late int _brightness;
  late int _speed;

  /// The color in use, or [OwnMode.dark].
  int _slot = 0;
  bool _saved = false;

  ConnectedLamp get _lamp => widget.lamp;
  bool get _picture => _lights != _Lights.whole;

  int get _maxColors => _picture
      ? maxPaletteColors
      : maxOwnColors(_lamp.family, _base, melk: _lamp.isMelk);

  int get _minColors => _picture ? 1 : minModeColors(_base);

  @override
  void initState() {
    super.initState();
    final mode = widget.mode;
    _id = mode?.id ?? DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    _name = TextEditingController(text: mode?.name ?? widget.registry.nextOwnModeName);
    _base = mode?.base ?? SoftwarePattern.fade;
    _settings = mode?.settings ?? const ModeSettings();
    _brightness = _settings.brightness ?? _lamp.brightness;
    _speed = _settings.speed ?? _lamp.speed;
    _motion = mode?.motion ?? LedMotion.still;
    _groupSize = mode?.groupSize ?? 1;
    _colors = [
      ...mode?.settings.colors ??
          const [RgbColor(255, 0, 0), RgbColor(0, 200, 40), RgbColor(40, 60, 255)],
    ];
    _cells = mode?.cells ?? [for (var i = 0; i < _colors.length; i++) i];
    _lights = mode?.cells == null
        ? _Lights.whole
        : _groupSize == 1
        ? _Lights.single
        : _Lights.groups;
    if (_picture) _resize(_groupSize);
    _fitColors();
    widget.registry.addListener(_onChange);
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  @override
  void dispose() {
    widget.registry.removeListener(_onChange);
    _name.dispose();
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  OwnMode _draft() {
    final name = _name.text.trim();
    return OwnMode(
      id: _id,
      name: name.isEmpty ? widget.mode?.name ?? widget.registry.nextOwnModeName : name,
      base: _base,
      settings: ModeSettings(
        brightness: _brightness,
        speed: _speed,
        colors: _maxColors == 0 ? null : List.of(_colors),
        reverse: _settings.reverse,
        density: _settings.density,
        style: _settings.style,
        step: _settings.step,
      ),
      cells: _picture ? List.of(_cells) : null,
      groupSize: _groupSize,
      motion: _motion,
    );
  }

  void _show() {
    if (!mounted || _saved) return;
    unawaited(widget.registry.previewOwnMode(_lamp.id, _draft()));
  }

  void _change(VoidCallback change) {
    setState(change);
    _show();
  }

  /// Lays the picture out again for groups of [size] LEDs, keeping its look.
  void _resize(int size) {
    final old = _cells;
    final oldSize = _groupSize;
    final count = (_lamp.ledCount / size).ceil();
    _cells = [
      for (var i = 0; i < count; i++) old[(i * size ~/ oldSize) % old.length],
    ];
    _groupSize = size;
  }

  /// Keeps the number of colors within what the chosen mode takes.
  void _fitColors() {
    final most = _maxColors;
    if (most == 0) return;
    if (_colors.length > most) _colors = _colors.sublist(0, most);
    while (_colors.length < _minColors) {
      _colors.add(nextPaletteColor(_colors));
    }
    _slot = _slot.clamp(_picture ? OwnMode.dark : 0, _colors.length - 1);
  }

  void _setLights(_Lights next) {
    if (next == _lights) return;
    _change(() {
      final wasPicture = _picture;
      _lights = next;
      _fitColors();
      if (!_picture) return;
      if (!wasPicture) {
        _groupSize = 1;
        _cells = [for (var i = 0; i < _colors.length; i++) i];
        if (next == _Lights.groups) _groupSize = min(5, _maxGroup);
        _resize(_groupSize);
        return;
      }
      _resize(next == _Lights.single ? 1 : min(5, _maxGroup));
    });
  }

  int get _maxGroup => max(2, min(OwnMode.maxGroupSize, _lamp.ledCount));

  void _removeColor() {
    if (_slot < 0) return;
    _change(() {
      final gone = _slot;
      _colors.removeAt(gone);
      _cells = [
        for (final cell in _cells)
          if (cell == gone) OwnMode.dark else if (cell > gone) cell - 1 else cell,
      ];
      _fitColors();
    });
  }

  Future<void> _save() async {
    _saved = true;
    final navigator = Navigator.of(context);
    unawaited(widget.registry.saveOwnMode(_lamp.id, _draft()));
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final error = widget.registry.lastError;
    final options = modeOptionsFor(_lamp.family, _base);
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped && !_saved) unawaited(widget.registry.cancelOwnPreview());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.mode == null ? 'New mode' : 'Edit mode'),
          actions: [TextButton(onPressed: _save, child: const Text('Save'))],
        ),
        body: ListView(
          padding: pagePadding(context, const EdgeInsets.fromLTRB(16, 8, 16, 32)),
          children: [
            Text(
              'Changes show on ${_lamp.name} right away. Go back without saving to undo them.',
              style: theme.bodySmall,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              maxLength: 30,
              decoration: const InputDecoration(labelText: 'Name', counterText: ''),
            ),
            const SizedBox(height: 16),
            if (lampPaintsLeds(_lamp.family))
              ChipGroup(
                title: 'Lights',
                children: [
                  for (final value in _Lights.values)
                    ChoiceChip(
                      label: Text(value.label),
                      selected: _lights == value,
                      onSelected: (_) => _setLights(value),
                    ),
                ],
              ),
            if (_picture)
              ChipGroup(
                title: 'Motion',
                children: [
                  for (final value in LedMotion.values)
                    ChoiceChip(
                      label: Text(value.label),
                      selected: _motion == value,
                      onSelected: (_) => _change(() => _motion = value),
                    ),
                ],
              )
            else
              ChipGroup(
                title: 'Animation',
                children: [
                  for (final value in visiblePatterns)
                    ChoiceChip(
                      label: Text(value.label),
                      selected: _base == value,
                      onSelected: (_) => _change(() {
                        _base = value;
                        // The other options belong to the earlier animation.
                        _settings = const ModeSettings();
                        _fitColors();
                      }),
                    ),
                ],
              ),
            if (_picture && _motion == LedMotion.run)
              DirectionChips(
                reverse: _settings.reverse ?? false,
                onChanged: _setReverse,
              ),
            if (!_picture)
              ModeOptionControls(
                options: options,
                pattern: _base,
                settings: _settings,
                onReverse: _setReverse,
                onStyle: (value) =>
                    _change(() => _settings = _settings.copyWith(style: value)),
                onStep: (value) =>
                    _change(() => _settings = _settings.copyWith(step: value)),
                onDensity: (value, {bool immediate = true}) =>
                    _change(() => _settings = _settings.copyWith(density: value)),
              ),
            if (lampDimsModes(_lamp.family)) ...[
              Text('Brightness $_brightness%'),
              Slider(
                value: _brightness.toDouble(),
                max: 100,
                onChanged: (value) => _change(() => _brightness = value.round()),
              ),
            ],
            if (!_picture || _motion != LedMotion.still) ...[
              Text('Speed $_speed%'),
              Slider(
                value: _speed.toDouble(),
                max: 100,
                onChanged: (value) => _change(() => _speed = value.round()),
              ),
            ],
            if (_picture) ..._pictureEditor(theme),
            const SizedBox(height: 8),
            if (_maxColors == 0)
              Text(
                'This lamp plays ${_base.label} in its own colors.',
                style: theme.bodySmall,
              )
            else ...[
              Text('Colors', style: theme.titleMedium),
              const SizedBox(height: 8),
              PaletteChips(
                colors: _colors,
                slot: _slot,
                minColors: _slot < 0 ? _colors.length : _minColors,
                maxColors: _maxColors,
                onSelect: (slot) => setState(() => _slot = slot),
                onAdd: () => _change(() {
                  _colors.add(nextPaletteColor(_colors));
                  _slot = _colors.length - 1;
                }),
                onRemove: _removeColor,
                extra: _picture
                    ? ChoiceChip(
                        label: const Text('Dark'),
                        selected: _slot == OwnMode.dark,
                        avatar: const CircleAvatar(backgroundColor: Colors.black),
                        onSelected: (_) => setState(() => _slot = OwnMode.dark),
                      )
                    : null,
              ),
              const SizedBox(height: 12),
              if (_slot >= 0)
                ColorPicker(
                  color: _colors[_slot],
                  onChanged: (color, {bool immediate = true}) =>
                      _change(() => _colors[_slot] = color),
                ),
            ],
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
    );
  }

  void _setReverse(bool value) =>
      _change(() => _settings = _settings.copyWith(reverse: value));

  List<Widget> _pictureEditor(TextTheme theme) {
    final count = _lamp.ledCount;
    final group = _lights == _Lights.groups;
    return [
      if (group) ...[
        Text('LEDs in a group: $_groupSize'),
        Slider(
          value: _groupSize.toDouble().clamp(2, _maxGroup.toDouble()),
          min: 2,
          max: _maxGroup.toDouble() + (_maxGroup == 2 ? 1 : 0),
          onChanged: (value) => _change(() => _resize(min(value.round(), _maxGroup))),
        ),
      ],
      Text(group ? 'Groups' : 'LEDs', style: theme.titleMedium),
      const SizedBox(height: 4),
      Text(
        'Pick a color below, then tap ${group ? 'the groups' : 'the LEDs'} to paint. '
        '${_lamp.ledCountIsFallback ? 'The lamp did not report its length, so $count LEDs are assumed.' : 'This garland has $count LEDs.'}'
        ' You can change the count in Lamp settings.',
        style: theme.bodySmall,
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (var i = 0; i < _cells.length; i++)
            _Cell(
              key: ValueKey('cell-$i'),
              label: '${group ? 'Group' : 'LED'} ${i + 1}',
              color: _cells[i] >= 0 && _cells[i] < _colors.length
                  ? _colors[_cells[i]]
                  : null,
              onTap: () => _change(() => _cells = [..._cells]..[i] = _slot),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          ActionChip(
            label: const Text('Fill all'),
            onPressed: () => _change(
              () => _cells = List.filled(_cells.length, _slot),
            ),
          ),
          ActionChip(
            label: const Text('Repeat colors'),
            onPressed: () => _change(
              () => _cells = [
                for (var i = 0; i < _cells.length; i++) i % _colors.length,
              ],
            ),
          ),
        ],
      ),
    ];
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    super.key,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;

  /// Null for a dark cell.
  final RgbColor? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = this.color;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: color == null ? Colors.black : flutterColor(color),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Theme.of(context).colorScheme.outline),
          ),
        ),
      ),
    );
  }
}
