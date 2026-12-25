import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ble/lamp_connection.dart';
import '../ble/lamp_registry.dart';
import '../patterns/own_mode.dart';
import '../patterns/software_patterns.dart';
import '../protocol/lamp_models.dart';
import 'mode_controls.dart';
import 'own_mode_page.dart';
import 'page_padding.dart';

class ControlPage extends StatefulWidget {
  const ControlPage({super.key, required this.registry});

  final LampRegistry registry;

  @override
  State<ControlPage> createState() => _ControlPageState();
}

class _ControlPageState extends State<ControlPage> {
  @override
  void initState() {
    super.initState();
    widget.registry.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.registry.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Modes')),
      body: ListView(
        padding: pagePadding(context, const EdgeInsets.all(16)),
        children: [ControlPanel(registry: widget.registry)],
      ),
    );
  }
}

class ControlPanel extends StatelessWidget {
  const ControlPanel({super.key, required this.registry});

  final LampRegistry registry;

  @override
  Widget build(BuildContext context) {
    final showWhite = registry.targets.isNotEmpty;
    final steady = registry.activePattern == null && registry.colorNeeded;
    final mode = registry.activePattern;
    final own = registry.activeOwnMode;
    final palette = registry.editsModeColors;
    final showColor =
        registry.connected.isNotEmpty && (registry.colorNeeded || palette);
    final small = Theme.of(context).textTheme.bodySmall;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                registry.activeLamp == null
                    ? 'Control'
                    : 'Control ${registry.activeLamp!.name}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const Text('Power'),
            Switch(
              value: registry.powerOn,
              onChanged: registry.targets.isEmpty ? null : registry.applyPower,
            ),
          ],
        ),
        if (registry.targets.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('No garland is selected'),
          ),
        Text('Brightness ${registry.brightness}%'),
        Slider(
          value: registry.brightness.toDouble(),
          max: 100,
          onChanged: registry.targets.isEmpty
              ? null
              : (value) => registry.previewBrightness(value.round()),
          onChangeEnd: registry.targets.isEmpty
              ? null
              : (value) => registry.applyBrightness(value.round()),
        ),
        Text('Speed ${registry.speed}%'),
        Slider(
          value: registry.speed.toDouble(),
          max: 100,
          onChanged: registry.targets.isEmpty
              ? null
              : (value) => registry.previewSpeed(value.round()),
          onChangeEnd: registry.targets.isEmpty
              ? null
              : (value) => registry.applySpeed(value.round()),
        ),
        Text(
          registry.modeDims
              ? 'Each mode keeps its own brightness and speed.'
              : 'Each mode keeps its own speed. This lamp cannot dim its modes.',
          style: small,
        ),
        const SizedBox(height: 12),
        Text('Mode', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        ChipGroup(
          title: 'Solid',
          children: [
            FilterChip(
              label: const Text('Steady'),
              selected: steady,
              onSelected: registry.targets.isEmpty
                  ? null
                  : (_) => registry.applySolidColor(),
            ),
          ],
        ),
        for (final category in phoneRhythmCategories)
          ChipGroup(
            title: category.name,
            children: [
              for (final pattern in category.patterns)
                FilterChip(
                  label: Text(pattern.label),
                  selected: registry.activePattern == pattern,
                  onSelected: registry.targets.isEmpty
                      ? null
                      : (selected) {
                          if (selected) {
                            unawaited(registry.startPattern(pattern));
                          } else {
                            unawaited(registry.stopPattern());
                          }
                        },
                ),
            ],
          ),
        if (registry.activeLamp case final lamp?) ...[
          ChipGroup(
            title: 'My modes',
            children: [
              for (final item in registry.ownModes)
                FilterChip(
                  label: Text(item.name),
                  selected: own?.id == item.id,
                  onSelected: (selected) => unawaited(
                    selected ? registry.startOwnMode(item) : registry.stopPattern(),
                  ),
                ),
              ActionChip(
                avatar: const Icon(Icons.add),
                label: const Text('New mode'),
                onPressed: () => _edit(context, lamp),
              ),
            ],
          ),
          if (own != null)
            Row(
              children: [
                Expanded(
                  child: Text(own.name, style: Theme.of(context).textTheme.titleMedium),
                ),
                TextButton(
                  onPressed: () => _edit(context, lamp, own),
                  child: const Text('Edit'),
                ),
                TextButton(
                  onPressed: () => _delete(context, own),
                  child: const Text('Delete'),
                ),
              ],
            ),
        ],
        if (mode != null) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  '${mode.label} settings',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TextButton(
                onPressed: registry.modeChanged ? registry.resetMode : null,
                child: const Text('Reset'),
              ),
            ],
          ),
          if (_hint(mode) case final hint?) ...[
            Text(hint, style: small),
            const SizedBox(height: 8),
          ],
          ModeOptionControls(
            options: registry.modeOptions,
            pattern: mode,
            settings: registry.modeSettings,
            onReverse: registry.applyModeReverse,
            onStyle: registry.applyModeStyle,
            onStep: registry.applyModeStep,
            onDensity: registry.applyModeDensity,
          ),
        ],
        if (showColor) ...[
          const SizedBox(height: 8),
          Text(
            palette && registry.maxColors > 1 ? '${mode!.label} colors' : 'Color',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (palette && registry.maxColors > 1) ...[
            PaletteChips(
              colors: registry.modeColors,
              slot: registry.colorSlot,
              minColors: registry.minColors,
              maxColors: registry.maxColors,
              onSelect: registry.selectColorSlot,
              onAdd: registry.addModeColor,
              onRemove: registry.removeModeColor,
            ),
            const SizedBox(height: 8),
          ],
          ColorPicker(
            color: registry.color,
            enabled: registry.targets.isNotEmpty,
            onChanged: registry.applyColor,
          ),
        ],
        if (showWhite) ...[
          const SizedBox(height: 8),
          Text('White ${registry.white}'),
          Slider(
            value: registry.white.toDouble(),
            max: 255,
            onChanged: registry.targets.isEmpty
                ? null
                : (value) => registry.applyWhite(value.round(), immediate: false),
            onChangeEnd: registry.targets.isEmpty
                ? null
                : (value) => registry.applyWhite(value.round()),
          ),
        ],
        if (registry.paintPreview.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Paint preview', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _PaintPreview(colors: registry.paintPreview),
        ],
        if (registry.activeLamp != null) ...[
          const SizedBox(height: 12),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            title: const Text('Lamp settings'),
            subtitle: Text(
              registry.showLedCount ? 'Color order and LED count' : 'Color order',
            ),
            children: [
              Text('Color order', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                'Tap Red, Green, then Blue. Pick the order that matches the strip.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: registry.targets.isEmpty
                        ? null
                        : () => registry.testColorChannel(const RgbColor(255, 0, 0)),
                    child: const Text('Red'),
                  ),
                  OutlinedButton(
                    onPressed: registry.targets.isEmpty
                        ? null
                        : () => registry.testColorChannel(const RgbColor(0, 255, 0)),
                    child: const Text('Green'),
                  ),
                  OutlinedButton(
                    onPressed: registry.targets.isEmpty
                        ? null
                        : () => registry.testColorChannel(const RgbColor(0, 0, 255)),
                    child: const Text('Blue'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final order in ColorOrder.values)
                    ChoiceChip(
                      label: Text(order.label),
                      selected: registry.colorOrder == order,
                      onSelected: registry.targets.isEmpty
                          ? null
                          : (_) => registry.applyColorOrder(order),
                    ),
                ],
              ),
              if (registry.showLedCount) ...[
                const SizedBox(height: 12),
                _LedCountCard(registry: registry),
              ],
            ],
          ),
        ],
        if (registry.lastError != null) ...[
          const SizedBox(height: 12),
          Text(
            registry.lastError!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
    );
  }

  void _edit(BuildContext context, ConnectedLamp lamp, [OwnMode? mode]) {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => OwnModePage(registry: registry, lamp: lamp, mode: mode),
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, OwnMode mode) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${mode.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure == true) await registry.deleteOwnMode(mode.id);
  }

  String? _hint(SoftwarePattern mode) {
    if (mode == SoftwarePattern.pace) return registry.paceLineHint;
    if (!registry.editsModeColors) {
      return registry.colorNeeded
          ? 'This lamp plays ${mode.label} in its own colors. Picking a color switches to Steady.'
          : 'This lamp plays ${mode.label} in its own colors.';
    }
    if (registry.modeColorsChanged) return null;
    return switch (mode) {
      SoftwarePattern.tree =>
        'Tree twinkles green, red, gold, and warm white. Speed sets how fast the lights blink.',
      SoftwarePattern.snow =>
        'Snow sparkles white and ice blue. Speed sets the sparkle rate.',
      SoftwarePattern.holly =>
        'Holly runs red and green along the strip. Speed sets how fast the colors move.',
      _ => null,
    };
  }
}

class _PaintPreview extends StatelessWidget {
  const _PaintPreview({required this.colors});

  final List<RgbColor> colors;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 2,
      runSpacing: 2,
      children: [
        for (final color in colors)
          Container(
            width: colors.length > 40 ? 6 : 12,
            height: 16,
            color: Color.fromARGB(255, color.r, color.g, color.b),
          ),
      ],
    );
  }
}

class _LedCountCard extends StatefulWidget {
  const _LedCountCard({required this.registry});

  final LampRegistry registry;

  @override
  State<_LedCountCard> createState() => _LedCountCardState();
}

class _LedCountCardState extends State<_LedCountCard> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.registry.ledCount}');
  }

  @override
  void didUpdateWidget(covariant _LedCountCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = '${widget.registry.ledCount}';
    if (_controller.text != next) {
      _controller.text = next;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final source = switch (widget.registry.ledCountSource) {
      'manual' => 'manual override',
      'lamp' => 'from the lamp',
      _ => 'fallback',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('LED count', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Using ${widget.registry.ledCount} LEDs ($source).',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            SizedBox(
              width: 96,
              child: TextField(
                controller: _controller,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Count',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: widget.registry.targets.isEmpty
                  ? null
                  : () {
                      final parsed = int.tryParse(_controller.text.trim());
                      if (parsed == null) return;
                      widget.registry.applyLedCountOverride(parsed);
                    },
              child: const Text('Set count'),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: widget.registry.targets.isEmpty
                  ? null
                  : widget.registry.useLampLedCount,
              child: const Text('Use lamp count'),
            ),
          ],
        ),
      ],
    );
  }
}
